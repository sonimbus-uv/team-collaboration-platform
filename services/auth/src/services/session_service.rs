use auth_service::tokens::{claims::SessionContext, issuer::AccessTokenIssuer};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine};
use rand::{rngs::OsRng, RngCore};
use sha2::{Digest, Sha256};
use std::sync::Arc;

use crate::{
    config::service_policy::MAX_DEVICE_NAME_CHARACTERS,
    dto::sessions::{LoginRequest, TokenResponse},
    repositories::{
        refresh_tokens_repository::RefreshTokensRepository as Refresh,
        sessions_repository::{
            PasswordSessionContext, PasswordSnapshot, SessionRow, SessionsRepository, Tx,
        },
    },
    security::RANDOM_TOKEN_BYTES,
    services::password_processor::{PasswordProcessingError, PasswordProcessor},
    validators::auth_validator::{is_valid_email_format, MAX_PASSWORD_CHARACTERS},
};

#[derive(Debug)]
pub enum SessionError {
    Malformed,
    InvalidAccess,
    InvalidCredentials,
    InvalidRefresh,
    Busy(tokio::sync::TryAcquireError),
    Signing(anyhow::Error),
    PasswordProcessing(PasswordProcessingError),
    Database(sqlx::Error),
    CommitUncertain(sqlx::Error),
}

impl From<sqlx::Error> for SessionError {
    fn from(error: sqlx::Error) -> Self {
        Self::Database(error)
    }
}

pub trait AccessSigner: Send + Sync {
    fn sign(&self, context: &SessionContext) -> Result<(String, u64), SessionError>;
}

impl AccessSigner for AccessTokenIssuer {
    fn sign(&self, context: &SessionContext) -> Result<(String, u64), SessionError> {
        self.issue_with_lifetime(context)
            .map_err(SessionError::Signing)
    }
}

#[derive(Clone)]
pub struct SessionService {
    repository: SessionsRepository,
    passwords: PasswordProcessor,
    signer: Arc<dyn AccessSigner>,
}

impl SessionService {
    pub fn new(
        repository: SessionsRepository,
        passwords: PasswordProcessor,
        signer: Arc<dyn AccessSigner>,
    ) -> Self {
        Self {
            repository,
            passwords,
            signer,
        }
    }

    pub async fn login(&self, request: LoginRequest) -> Result<TokenResponse, SessionError> {
        let email = request.email.trim().to_lowercase();

        validate_login(&request, &email)?;
        let password_snapshot = self.authenticate(&email, request.password).await?;

        let authenticated_at = sqlx::types::chrono::Utc::now();
        let mut transaction = self.repository.begin_transaction().await?;

        if SessionsRepository::lock_password_account(&mut transaction, password_snapshot.account_id)
            .await?
            != Some(true)
            || !SessionsRepository::password_unchanged(&mut transaction, &password_snapshot).await?
        {
            return Err(SessionError::InvalidCredentials);
        }

        let session = SessionsRepository::open_password(
            &mut transaction,
            PasswordSessionContext {
                credentials: &password_snapshot,
                client_type: request.client_type.as_str(),
                device_name: request.device_name.as_deref(),
                authenticated_at,
            },
        )
        .await?;

        let response = self.issue_tokens(&mut transaction, &session).await?;

        transaction
            .commit()
            .await
            .map_err(SessionError::CommitUncertain)?;
        Ok(response)
    }

    pub async fn reauthenticate(
        &self,
        actor: crate::repositories::session_authentication_repository::SessionActor,
        password: String,
    ) -> Result<(), SessionError> {
        use crate::repositories::session_authentication_repository::SessionAuthenticationRepository;
        if password.chars().count() > MAX_PASSWORD_CHARACTERS {
            return Err(SessionError::Malformed);
        }
        let snapshot = self
            .repository
            .find_reauthentication_password(actor)
            .await?;
        let matches = self
            .passwords
            .verify(
                password,
                snapshot.as_ref().map(|proof| proof.password_hash.clone()),
            )
            .await
            .map_err(classify_password_processing_error)?;
        if !matches {
            return Err(SessionError::InvalidCredentials);
        }
        let proof = snapshot.ok_or(SessionError::InvalidCredentials)?;
        let authenticated_at = sqlx::types::chrono::Utc::now();
        let mut transaction = self.repository.begin_transaction().await?;
        if SessionsRepository::lock_password_account(&mut transaction, actor.account_id).await?
            != Some(true)
            || SessionAuthenticationRepository::lock(&mut transaction, actor)
                .await?
                .is_none()
        {
            return Err(SessionError::InvalidAccess);
        }
        if !SessionsRepository::password_unchanged(&mut transaction, &proof).await? {
            return Err(SessionError::InvalidCredentials);
        }
        SessionAuthenticationRepository::record_password_proof(
            &mut transaction,
            actor,
            &proof,
            authenticated_at,
        )
        .await?;
        transaction
            .commit()
            .await
            .map_err(SessionError::CommitUncertain)?;
        Ok(())
    }

    pub async fn refresh(&self, refresh_secret: &str) -> Result<TokenResponse, SessionError> {
        let refresh_token_hash =
            refresh_hash(refresh_secret).ok_or(SessionError::InvalidRefresh)?;
        let (account_id, session_id) = self
            .repository
            .find_refresh_session(&refresh_token_hash)
            .await?
            .ok_or(SessionError::InvalidRefresh)?;

        let mut transaction = self.repository.begin_transaction().await?;

        if SessionsRepository::lock_active_account(&mut transaction, account_id).await?
            != Some(true)
        {
            return Err(SessionError::InvalidRefresh);
        }

        let session = SessionsRepository::lock(&mut transaction, session_id).await?;

        if !session.usable {
            return Err(SessionError::InvalidRefresh);
        }

        let refresh_token =
            Refresh::lock(&mut transaction, &refresh_token_hash, session_id).await?;

        if refresh_token.consumed {
            SessionsRepository::revoke(&mut transaction, session_id, "refresh_reuse").await?;
            // Deliberately commit the revocation before returning the HTTP-domain error.
            transaction
                .commit()
                .await
                .map_err(SessionError::CommitUncertain)?;

            return Err(SessionError::InvalidRefresh);
        }

        if !refresh_token.usable {
            return Err(SessionError::InvalidRefresh);
        }

        let response = self
            .rotate_refresh(&mut transaction, &session, refresh_token.id)
            .await?;

        transaction
            .commit()
            .await
            .map_err(SessionError::CommitUncertain)?;
        Ok(response)
    }

    pub async fn logout(&self, refresh_secret: &str) -> Result<(), SessionError> {
        let Some(refresh_token_hash) = refresh_hash(refresh_secret) else {
            return Ok(());
        };
        let Some((account_id, session_id)) = self
            .repository
            .find_refresh_session(&refresh_token_hash)
            .await?
        else {
            return Ok(());
        };

        let mut transaction = self.repository.begin_transaction().await?;

        if SessionsRepository::lock_active_account(&mut transaction, account_id)
            .await?
            .is_some()
        {
            SessionsRepository::lock(&mut transaction, session_id).await?;
            SessionsRepository::revoke(&mut transaction, session_id, "logout").await?;
        }

        transaction
            .commit()
            .await
            .map_err(SessionError::CommitUncertain)?;
        Ok(())
    }

    async fn authenticate(
        &self,
        email: &str,
        password: String,
    ) -> Result<PasswordSnapshot, SessionError> {
        // Login must also accept passwords created under earlier complexity policies.
        let password_snapshot = self.repository.password(email).await?;
        let password_matches = self
            .passwords
            .verify(
                password,
                password_snapshot
                    .as_ref()
                    .map(|credentials| credentials.password_hash.clone()),
            )
            .await
            .map_err(classify_password_processing_error)?;

        password_snapshot
            .filter(|_| password_matches)
            .ok_or(SessionError::InvalidCredentials)
    }

    pub(crate) async fn issue_tokens(
        &self,
        transaction: &mut Tx<'_>,
        session: &SessionRow,
    ) -> Result<TokenResponse, SessionError> {
        let (secret, token_hash) = generate_refresh_token()?;
        Refresh::insert(transaction, session, &token_hash).await?;
        self.response(session, secret)
    }

    async fn rotate_refresh(
        &self,
        transaction: &mut Tx<'_>,
        session: &SessionRow,
        token_id: uuid::Uuid,
    ) -> Result<TokenResponse, SessionError> {
        let (refresh_secret, next_token_hash) = generate_refresh_token()?;
        let next_token_id = Refresh::insert(transaction, session, &next_token_hash).await?;
        Refresh::consume(transaction, token_id, next_token_id).await?;

        self.response(session, refresh_secret)
    }

    fn response(
        &self,
        session: &SessionRow,
        refresh_token: String,
    ) -> Result<TokenResponse, SessionError> {
        let (access_token, access_expires_in) = self.signer.sign(&SessionContext {
            account_id: session.account_id,
            session_id: session.id,
            login_at: u64::try_from(session.login_at)
                .map_err(|error| SessionError::Signing(error.into()))?,
            expires_at: u64::try_from(session.expires_at)
                .map_err(|error| SessionError::Signing(error.into()))?,
        })?;

        Ok(TokenResponse {
            access_token,
            refresh_token,
            token_type: crate::dto::sessions::BEARER_TOKEN_TYPE,
            access_expires_in,
            session_expires_at: session.expires_text.clone(),
            sid: session.id,
            account_id: session.account_id,
        })
    }
}

fn classify_password_processing_error(error: PasswordProcessingError) -> SessionError {
    match error {
        PasswordProcessingError::Busy(error) => SessionError::Busy(error),
        error => SessionError::PasswordProcessing(error),
    }
}

fn validate_login(request: &LoginRequest, email: &str) -> Result<(), SessionError> {
    if !is_valid_email_format(email)
        || request.password.chars().count() > MAX_PASSWORD_CHARACTERS
        || request
            .device_name
            .as_ref()
            .is_some_and(|device_name| device_name.chars().count() > MAX_DEVICE_NAME_CHARACTERS)
    {
        return Err(SessionError::Malformed);
    }

    Ok(())
}

fn generate_refresh_token() -> Result<(String, [u8; 32]), SessionError> {
    let mut bytes = zeroize::Zeroizing::new([0u8; RANDOM_TOKEN_BYTES]);

    OsRng
        .try_fill_bytes(bytes.as_mut())
        .map_err(|error| SessionError::Signing(error.into()))?;

    Ok((
        URL_SAFE_NO_PAD.encode(*bytes),
        Sha256::digest(*bytes).into(),
    ))
}

pub(crate) fn refresh_hash(refresh_secret: &str) -> Option<[u8; 32]> {
    let bytes = zeroize::Zeroizing::new(URL_SAFE_NO_PAD.decode(refresh_secret).ok()?);

    if bytes.len() != RANDOM_TOKEN_BYTES || URL_SAFE_NO_PAD.encode(&bytes) != refresh_secret {
        return None;
    }

    Some(Sha256::digest(&*bytes).into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn refresh_secrets_are_random_and_digest_is_of_decoded_bytes() {
        let (first, hash) = generate_refresh_token().unwrap();
        let (second, _) = generate_refresh_token().unwrap();
        assert_ne!(first, second);
        assert_eq!(first.len(), 43);
        assert_eq!(refresh_hash(&first), Some(hash));
        assert!(refresh_hash("invalid").is_none());
    }
}
