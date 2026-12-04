use axum::{
    extract::{rejection::JsonRejection, State},
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    Json,
};
use serde::{Deserialize, Serialize};

use super::{
    authentication::{access_error, authenticated_actor, AccessError},
    response::{database_error, json_error, problem, protected},
};
use crate::{
    repositories::session_authentication_repository::SessionAuthenticationRepository,
    state::AppState,
};

const AVATARS: &[&str] = &["sun", "mountain", "wave", "leaf", "moon", "star"];

#[derive(Default, Serialize, sqlx::FromRow)]
struct Profile {
    user_id: uuid::Uuid,
    display_name: Option<String>,
    avatar_id: Option<String>,
    version: i64,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct UpdateProfile {
    display_name: String,
    avatar_id: Option<String>,
}

pub async fn read(State(state): State<AppState>, headers: HeaderMap) -> Response {
    let actor = match authenticated_actor(&state, &headers).await {
        Ok(actor) => actor,
        Err(error) => return access_error(error),
    };

    match sqlx::query_as::<_, Profile>(
        "SELECT account_id AS user_id, display_name, avatar_id, version FROM auth.profiles WHERE account_id = $1",
    )
    .bind(actor.account_id)
    .fetch_optional(&state.pool)
    .await
    {
        Ok(profile) => protected(
            Json(profile.unwrap_or(Profile {
                user_id: actor.account_id,
                ..Profile::default()
            }))
            .into_response(),
        ),
        Err(error) => database_error(error),
    }
}

pub async fn update(
    State(state): State<AppState>,
    headers: HeaderMap,
    request: Result<Json<UpdateProfile>, JsonRejection>,
) -> Response {
    let actor = match authenticated_actor(&state, &headers).await {
        Ok(actor) => actor,
        Err(error) => return access_error(error),
    };
    let request = match request {
        Ok(Json(request)) => request,
        Err(error) => return json_error(error),
    };
    let display_name = request.display_name.trim();
    if !(1..=100).contains(&display_name.chars().count())
        || display_name.chars().any(char::is_control)
        || request
            .avatar_id
            .as_deref()
            .is_some_and(|avatar| !AVATARS.contains(&avatar))
    {
        return problem(StatusCode::BAD_REQUEST, "invalid-profile");
    }

    let mut tx = match state.pool.begin().await {
        Ok(tx) => tx,
        Err(error) => return database_error(error),
    };
    match SessionAuthenticationRepository::lock(&mut tx, actor).await {
        Ok(Some(_)) => (),
        Ok(None) => return access_error(AccessError::Invalid),
        Err(error) => return database_error(error),
    }

    let updated = sqlx::query_as::<_, Profile>(
        r#"
        INSERT INTO auth.profiles AS existing (account_id, display_name, avatar_id)
        VALUES ($1, $2, $3)
        ON CONFLICT (account_id) DO UPDATE SET display_name = EXCLUDED.display_name,
            avatar_id = EXCLUDED.avatar_id, version = existing.version + 1
        WHERE (existing.display_name, existing.avatar_id)
            IS DISTINCT FROM (EXCLUDED.display_name, EXCLUDED.avatar_id)
        RETURNING account_id AS user_id, display_name, avatar_id, version
        "#,
    )
    .bind(actor.account_id)
    .bind(display_name)
    .bind(request.avatar_id)
    .fetch_optional(&mut *tx)
    .await;
    let profile = match updated {
        Ok(Some(profile)) => profile,
        Ok(None) => match sqlx::query_as::<_, Profile>(
            "SELECT account_id AS user_id, display_name, avatar_id, version FROM auth.profiles WHERE account_id = $1",
        )
        .bind(actor.account_id)
        .fetch_one(&mut *tx)
        .await
        {
            Ok(profile) => profile,
            Err(error) => return database_error(error),
        },
        Err(error) => return database_error(error),
    };

    match tx.commit().await {
        Ok(()) => protected(Json(profile).into_response()),
        Err(_) => problem(StatusCode::INTERNAL_SERVER_ERROR, "internal-error"),
    }
}
