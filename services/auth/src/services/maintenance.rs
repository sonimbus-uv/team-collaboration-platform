use crate::{config::service_policy::CLEANUP_INTERVAL, db::log_database_error};

use super::{
    contact_email_service::ContactEmailService, google_auth_service::GoogleAuthService,
    password_service::PasswordService,
};

pub struct CleanupServices {
    pub passwords: Option<PasswordService>,
    pub google: Option<GoogleAuthService>,
    pub contact_email: Option<ContactEmailService>,
}

pub async fn run_cleanup(
    services: CleanupServices,
    mut shutdown_signal: tokio::sync::watch::Receiver<bool>,
) -> anyhow::Result<()> {
    let mut cleanup_interval = tokio::time::interval(CLEANUP_INTERVAL);
    cleanup_interval.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);

    loop {
        tokio::select! {
            biased;
            _ = shutdown_signal.wait_for(|stopping| *stopping) => return Ok(()),
            _ = cleanup_interval.tick() => {}
        }

        services.cleanup_expired_attempts().await;
    }
}

impl CleanupServices {
    async fn cleanup_expired_attempts(&self) {
        if let Some(service) = &self.passwords {
            if let Err(error) = service.cleanup_expired_attempts().await {
                log_database_error("Clean up password recovery attempts", &error);
            }
        }

        if let Some(service) = &self.google {
            if let Err(error) = service.cleanup_expired_attempts().await {
                log_database_error("Clean up Google attempts", &error);
            }
        }

        if let Some(service) = &self.contact_email {
            if let Err(error) = service.cleanup_expired_attempts().await {
                log_database_error("Clean up contact verification attempts", &error);
            }
        }
    }
}
