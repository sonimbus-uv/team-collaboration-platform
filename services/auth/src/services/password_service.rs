use super::password_processor::{PasswordProcessingError, PasswordProcessor};
use crate::{
    config::service_policy::{
        EMAIL_LOCALE, RECOVERY_ADMISSION_DURATION, RECOVERY_EMAIL_CONCURRENCY,
        RECOVERY_EMAIL_TIMEOUT,
    },
    dto::passwords::{ChangePassword, RecoveryAccepted, ResetPassword, RECOVERY_ACCEPTED_MESSAGE},
    infrastructure::redis_connection::RedisConnectionError,
    ports::email_verification::VerificationEmailSender,
    protection::{auth_rate_limiter::AuthRateLimiter, rate_limit::RateLimitDecision},
    repositories::{
        passwords_repository::{self, PasswordsRepository},
        sessions_repository::{PasswordSnapshot, SessionsRepository},
    },
    security::{recovery_code::RecoveryCodeKey, verification_code::VerificationCodeKey},
    validators::auth_validator::{
        is_valid_email_format, validate_new_password, RegisterInputValidationError,
        MAX_PASSWORD_CHARACTERS,
    },
};
use std::sync::Arc;
use tokio::sync::{OwnedSemaphorePermit, Semaphore};
use uuid::Uuid;
use zeroize::Zeroizing;

#[derive(Debug)]
pub enum PasswordError {
    Malformed,
    InvalidPassword(RegisterInputValidationError),
    InvalidCurrent,
    InvalidAccess,
    InvalidCode,
    NotAllowed,
    Unchanged,
    Changed,
    Limited(u64),
    Unavailable,
    Database(sqlx::Error),
    CommitUncertain(sqlx::Error),
    RateLimiter(RedisConnectionError),
    PasswordProcessing(PasswordProcessingError),
    DeliveryCapacity(tokio::sync::TryAcquireError),
}

impl From<sqlx::Error> for PasswordError {
    fn from(error: sqlx::Error) -> Self {
        Self::Database(error)
    }
}

pub struct PasswordServiceDependencies {
    pub repository: PasswordsRepository,
    pub passwords: PasswordProcessor,
    pub sender: Arc<dyn VerificationEmailSender>,
    pub limiter: Arc<AuthRateLimiter>,
}

struct RecoveryCandidate<'a> {
    email: &'a str,
    code: &'a str,
    attempt_id: Uuid,
}

struct RecoveryEmailJob {
    email: String,
    code: Zeroizing<String>,
    attempt_id: Uuid,
    should_send: bool,
}

#[derive(Clone)]
pub struct PasswordService {
    repository: PasswordsRepository,
    passwords: PasswordProcessor,
    recovery_code_key: RecoveryCodeKey,
    sender: Arc<dyn VerificationEmailSender>,
    limiter: Arc<AuthRateLimiter>,
    mail_slots: Arc<Semaphore>,
}

impl PasswordService {
    pub fn new(dependencies: PasswordServiceDependencies, secret: &[u8]) -> anyhow::Result<Self> {
        Ok(Self {
            repository: dependencies.repository,
            passwords: dependencies.passwords,
            recovery_code_key: RecoveryCodeKey::new(secret)?,
            sender: dependencies.sender,
            limiter: dependencies.limiter,
            mail_slots: Arc::new(Semaphore::new(RECOVERY_EMAIL_CONCURRENCY)),
        })
    }

    pub async fn change(
        &self,
        account_id: Uuid,
        session_id: Uuid,
        request: ChangePassword,
    ) -> Result<(), PasswordError> {
        let ChangePassword {
            current_password,
            new_password,
        } = request;

        if current_password.chars().count() > MAX_PASSWORD_CHARACTERS {
            return Err(PasswordError::Malformed);
        }

        let mut transaction = self.repository.begin_transaction().await?;
        Self::validate_change_access(&mut transaction, account_id, session_id).await?;
        transaction.rollback().await?;

        match self
            .limiter
            .check_change_account(account_id)
            .await
            .map_err(PasswordError::RateLimiter)?
        {
            RateLimitDecision::Allowed => {}
            RateLimitDecision::Limited { retry_after_secs } => {
                return Err(PasswordError::Limited(retry_after_secs))
            }
        }

        let password_snapshot = self
            .repository
            .find_password(account_id)
            .await?
            .ok_or(PasswordError::NotAllowed)?;
        if !self
            .passwords
            .verify(
                current_password,
                Some(password_snapshot.password_hash.clone()),
            )
            .await
            .map_err(PasswordError::PasswordProcessing)?
        {
            return Err(PasswordError::InvalidCurrent);
        }

        let password_hash = self
            .prepare_new_password(new_password, &password_snapshot)
            .await?;

        let mut transaction = self.repository.begin_transaction().await?;
        Self::validate_change_access(&mut transaction, account_id, session_id).await?;
        if !SessionsRepository::password_unchanged(&mut transaction, &password_snapshot).await? {
            return Err(PasswordError::Changed);
        }

        passwords_repository::install(&mut transaction, &password_snapshot, &password_hash).await?;

        transaction
            .commit()
            .await
            .map_err(PasswordError::CommitUncertain)
    }

    pub async fn forgot(&self, raw_email: String) -> Result<RecoveryAccepted, PasswordError> {
        let email = raw_email.trim().to_lowercase();
        if !is_valid_email_format(&email) {
            return Err(PasswordError::Malformed);
        }
        // Reserve for every syntactically valid address, not just eligible accounts.
        let mail_permit = self
            .mail_slots
            .clone()
            .try_acquire_owned()
            .map_err(PasswordError::DeliveryCapacity)?;
        let recipient_allowed = matches!(
            self.limiter
                .check_recipient(&email)
                .await
                .map_err(PasswordError::RateLimiter)?,
            RateLimitDecision::Allowed
        );
        let recovery_attempt_id = Uuid::new_v4();
        let code = VerificationCodeKey::generate();

        let mut transaction = self.repository.begin_transaction().await?;
        let recovery_created = self
            .create_recovery_if_allowed(
                &mut transaction,
                RecoveryCandidate {
                    email: &email,
                    code: &code,
                    attempt_id: recovery_attempt_id,
                },
                recipient_allowed,
            )
            .await?;

        let expires_at: String = if recovery_created {
            passwords_repository::recovery_expiry(&mut transaction, recovery_attempt_id).await?
        } else {
            passwords_repository::synthetic_recovery_expiry(&mut transaction).await?
        };

        transaction
            .commit()
            .await
            .map_err(PasswordError::CommitUncertain)?;

        self.schedule_recovery_email(
            RecoveryEmailJob {
                email,
                code,
                attempt_id: recovery_attempt_id,
                should_send: recovery_created,
            },
            mail_permit,
        );

        Ok(RecoveryAccepted {
            recovery_attempt_id,
            expires_at,
            message: RECOVERY_ACCEPTED_MESSAGE,
        })
    }

    pub async fn reset(&self, request: ResetPassword) -> Result<(), PasswordError> {
        let initial_recovery_attempt = self
            .repository
            .find_recovery_attempt(request.recovery_attempt_id)
            .await?
            .ok_or(PasswordError::InvalidCode)?;

        let password_snapshot = self
            .repository
            .find_password(initial_recovery_attempt.account_id)
            .await?
            .ok_or(PasswordError::InvalidCode)?;

        let mut transaction = self.repository.begin_transaction().await?;
        let recovery_attempt = Self::validate_recovery(
            &mut transaction,
            initial_recovery_attempt.id,
            &password_snapshot,
        )
        .await?;
        if !self.recovery_code_key.verify(
            recovery_attempt.id,
            recovery_attempt.account_id,
            recovery_attempt.credential_version,
            &request.code,
            &recovery_attempt.code_mac,
        ) {
            passwords_repository::record_failed_recovery(&mut transaction, recovery_attempt.id)
                .await?;

            transaction
                .commit()
                .await
                .map_err(PasswordError::CommitUncertain)?;
            return Err(PasswordError::InvalidCode);
        }
        transaction.rollback().await?;

        let password_hash = self
            .prepare_new_password(request.new_password, &password_snapshot)
            .await?;

        let mut transaction = self.repository.begin_transaction().await?;
        let recovery_attempt =
            Self::validate_recovery(&mut transaction, recovery_attempt.id, &password_snapshot)
                .await?;
        passwords_repository::consume_recovery(&mut transaction, recovery_attempt.id).await?;

        passwords_repository::install(&mut transaction, &password_snapshot, &password_hash).await?;

        transaction
            .commit()
            .await
            .map_err(PasswordError::CommitUncertain)
    }

    pub(crate) async fn cleanup_expired_attempts(&self) -> Result<u64, sqlx::Error> {
        self.repository.cleanup_expired_attempts().await
    }

    async fn validate_change_access(
        transaction: &mut passwords_repository::Tx<'_>,
        account_id: Uuid,
        session_id: Uuid,
    ) -> Result<(), PasswordError> {
        if SessionsRepository::lock_password_account(transaction, account_id).await? != Some(true)
            || !passwords_repository::session_active(transaction, account_id, session_id).await?
        {
            return Err(PasswordError::InvalidAccess);
        }

        Ok(())
    }

    async fn prepare_new_password(
        &self,
        new_password: String,
        password_snapshot: &PasswordSnapshot,
    ) -> Result<String, PasswordError> {
        validate_new_password(&new_password).map_err(PasswordError::InvalidPassword)?;
        if self
            .passwords
            .verify(
                new_password.clone(),
                Some(password_snapshot.password_hash.clone()),
            )
            .await
            .map_err(PasswordError::PasswordProcessing)?
        {
            return Err(PasswordError::Unchanged);
        }

        self.passwords
            .hash(new_password)
            .await
            .map_err(PasswordError::PasswordProcessing)
    }

    // Recheck under locks after hashing: another request may have changed the credentials.
    async fn validate_recovery(
        transaction: &mut passwords_repository::Tx<'_>,
        attempt_id: Uuid,
        password_snapshot: &PasswordSnapshot,
    ) -> Result<passwords_repository::RecoveryRow, PasswordError> {
        if SessionsRepository::lock_password_account(transaction, password_snapshot.account_id)
            .await?
            != Some(true)
        {
            return Err(PasswordError::InvalidCode);
        }
        if !SessionsRepository::password_unchanged(transaction, password_snapshot).await? {
            return Err(PasswordError::Changed);
        }
        let recovery_attempt = passwords_repository::lock_recovery(transaction, attempt_id)
            .await?
            .ok_or(PasswordError::InvalidCode)?;
        if !recovery_attempt.usable
            || recovery_attempt.credential_version != password_snapshot.version
        {
            return Err(PasswordError::InvalidCode);
        }

        Ok(recovery_attempt)
    }

    async fn create_recovery_if_allowed(
        &self,
        transaction: &mut passwords_repository::Tx<'_>,
        candidate: RecoveryCandidate<'_>,
        recipient_allowed: bool,
    ) -> Result<bool, PasswordError> {
        let RecoveryCandidate {
            email,
            code,
            attempt_id,
        } = candidate;
        let Some(account_id) =
            passwords_repository::lock_account_by_email(transaction, email).await?
        else {
            return Ok(false);
        };

        let account_eligible =
            passwords_repository::recovery_eligible(transaction, account_id).await?;
        let cooldown_elapsed =
            passwords_repository::recovery_cooldown_elapsed(transaction, account_id).await?;
        if !account_eligible || !recipient_allowed || !cooldown_elapsed {
            return Ok(false);
        }

        let credential_version =
            passwords_repository::lock_credential_version(transaction, account_id).await?;
        passwords_repository::invalidate(transaction, account_id).await?;
        let code_mac =
            self.recovery_code_key
                .digest(attempt_id, account_id, credential_version, code);
        passwords_repository::create_recovery(
            transaction,
            attempt_id,
            account_id,
            credential_version,
            &code_mac,
        )
        .await?;

        Ok(true)
    }

    fn schedule_recovery_email(&self, job: RecoveryEmailJob, mail_permit: OwnedSemaphorePermit) {
        // Bounded, non-durable delivery keeps provider latency out of the HTTP response.
        // Both real and synthetic requests occupy their admission slot for the same period.
        let RecoveryEmailJob {
            email,
            code,
            attempt_id,
            should_send,
        } = job;
        let service = self.clone();
        tokio::spawn(async move {
            let _mail_permit = mail_permit;
            let admission_deadline = tokio::time::Instant::now() + RECOVERY_ADMISSION_DURATION;

            if should_send {
                let delivery = service.send_recovery_if_current(attempt_id, &email, &code);

                if let Err(error) = tokio::time::timeout(RECOVERY_EMAIL_TIMEOUT, delivery).await {
                    tracing::warn!(%error, "Password recovery email delivery timed out");
                }
            }

            tokio::time::sleep_until(admission_deadline).await;
        });
    }

    async fn send_recovery_if_current(&self, attempt_id: Uuid, email: &str, code: &str) {
        match self.repository.find_recovery_attempt(attempt_id).await {
            Ok(Some(attempt)) if attempt.usable => {
                if let Err(error) = self.sender.send_recovery(email, code, EMAIL_LOCALE).await {
                    tracing::warn!(%error, "Password recovery email delivery failed");
                }
            }
            Ok(_) => {}
            Err(error) => {
                crate::db::log_database_error("Read password recovery attempt for email", &error)
            }
        }
    }
}
