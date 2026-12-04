pub(crate) use super::response::protection;
use super::response::{database_error, problem, protected, rate_limited};
use crate::{
    dto::sessions::{LoginRequest, RefreshRequest},
    error::ApiError,
    protection::rate_limit::RateLimitDecision,
    services::session_service::SessionError,
    state::AppState,
};
use axum::{
    extract::{rejection::JsonRejection, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};

const MAX_REFRESH_TOKEN_CHARACTERS: usize = 512;

pub async fn login(
    State(state): State<AppState>,
    request: Result<Json<LoginRequest>, JsonRejection>,
) -> Response {
    if !state.login_enabled {
        return problem(StatusCode::SERVICE_UNAVAILABLE, "auth-unavailable");
    }

    let Ok(Json(request)) = request else {
        return from_error(SessionError::Malformed);
    };

    match state
        .auth_rate_limiter
        .check_login_account(&request.email)
        .await
    {
        Ok(RateLimitDecision::Allowed) => {}
        Ok(RateLimitDecision::Limited { retry_after_secs }) => {
            return rate_limited(retry_after_secs)
        }
        Err(_) => return problem(StatusCode::SERVICE_UNAVAILABLE, "auth-unavailable"),
    }

    match state.sessions().login(request).await {
        Ok(tokens) => protected(Json(tokens).into_response()),
        Err(error) => from_error(error),
    }
}

pub async fn refresh(
    State(state): State<AppState>,
    request: Result<Json<RefreshRequest>, JsonRejection>,
) -> Response {
    let request = match parse_refresh_request(request) {
        Ok(request) => request,
        Err(error) => return from_error(error),
    };

    match state.sessions().refresh(&request.refresh_token).await {
        Ok(tokens) => protected(Json(tokens).into_response()),
        Err(error) => refresh_failure(from_error(error)),
    }
}

pub(crate) fn refresh_failure(response: Response) -> Response {
    if response.status() == StatusCode::SERVICE_UNAVAILABLE {
        // A failed SQL COMMIT is reported separately as 500. Only Auth can
        // attest that the refresh token remains safe to retry after a 503.
        problem(StatusCode::SERVICE_UNAVAILABLE, "refresh-not-committed")
    } else {
        response
    }
}

pub async fn logout(
    State(state): State<AppState>,
    request: Result<Json<RefreshRequest>, JsonRejection>,
) -> Response {
    let request = match parse_refresh_request(request) {
        Ok(request) => request,
        Err(error) => return from_error(error),
    };

    match state.sessions().logout(&request.refresh_token).await {
        Ok(()) => protected(StatusCode::NO_CONTENT.into_response()),
        Err(error) => from_error(error),
    }
}

fn parse_refresh_request(
    request: Result<Json<RefreshRequest>, JsonRejection>,
) -> Result<RefreshRequest, SessionError> {
    match request {
        Ok(Json(request))
            if !request.refresh_token.is_empty()
                && request.refresh_token.chars().count() <= MAX_REFRESH_TOKEN_CHARACTERS =>
        {
            Ok(request)
        }
        _ => Err(SessionError::Malformed),
    }
}

pub fn from_error(error: SessionError) -> Response {
    let (status, kind) = match error {
        SessionError::Malformed => (StatusCode::BAD_REQUEST, "malformed-request"),
        SessionError::InvalidAccess => (StatusCode::UNAUTHORIZED, "invalid-access-token"),
        SessionError::InvalidCredentials => (StatusCode::UNAUTHORIZED, "invalid-credentials"),
        SessionError::InvalidRefresh => (StatusCode::UNAUTHORIZED, "invalid-refresh-token"),
        SessionError::Busy(error) => {
            tracing::debug!(%error, "Session password processing at capacity");
            return protection(ApiError::Busy);
        }
        SessionError::CommitUncertain(error) => return super::response::uncertain_commit(&error),
        SessionError::Signing(error) => {
            tracing::warn!(%error, "Session token signing unavailable");
            (StatusCode::SERVICE_UNAVAILABLE, "auth-unavailable")
        }
        SessionError::PasswordProcessing(error) => {
            tracing::warn!(?error, "Session password processing unavailable");
            (StatusCode::SERVICE_UNAVAILABLE, "auth-unavailable")
        }
        SessionError::Database(error) => return database_error(error),
    };
    problem(status, kind)
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::http::header;
    #[tokio::test]
    async fn protection_errors_keep_contract_types_and_retry_without_echoing_credentials() {
        for (error, status, kind) in [
            (
                ApiError::RateLimited {
                    retry_after_secs: 7,
                },
                StatusCode::TOO_MANY_REQUESTS,
                "too-many-requests",
            ),
            (
                ApiError::RateLimitUnavailable,
                StatusCode::SERVICE_UNAVAILABLE,
                "auth-unavailable",
            ),
        ] {
            let response = protection(error);

            assert_eq!(response.status(), status);
            assert_eq!(response.headers()[header::CACHE_CONTROL], "no-store");

            if status == StatusCode::TOO_MANY_REQUESTS {
                assert_eq!(response.headers()[header::RETRY_AFTER], "7");
            }

            let body = axum::body::to_bytes(response.into_body(), 4096)
                .await
                .unwrap();
            let value: serde_json::Value = serde_json::from_slice(&body).unwrap();

            assert_eq!(value["type"], format!("/problems/{kind}"));
        }
    }

    #[test]
    fn ambiguous_commit_is_never_a_safe_503() {
        assert_eq!(
            from_error(SessionError::CommitUncertain(sqlx::Error::PoolClosed)).status(),
            StatusCode::INTERNAL_SERVER_ERROR
        );
    }
}
