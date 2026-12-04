use std::sync::Arc;

use crate::{
    config::service_policy::{
        EMAIL_DELIVERY_TIMEOUT, EMAIL_LOCALE, SECURITY_NOTIFICATION_BATCH_SIZE,
        SECURITY_NOTIFICATION_POLL_INTERVAL,
    },
    ports::email_verification::VerificationEmailSender,
    repositories::security_notifications_repository::{
        NotificationDeliveryFailure, SecurityNotification, SecurityNotificationsRepository,
        MAX_NOTIFICATION_DELIVERY_ATTEMPTS,
    },
};

pub enum NotificationOutcome {
    Idle,
    Delivered,
    Retried,
    Exhausted,
    Superseded,
}

#[derive(Clone)]
pub struct SecurityNotificationService {
    repository: SecurityNotificationsRepository,
    sender: Arc<dyn VerificationEmailSender>,
}

impl SecurityNotificationService {
    pub fn new(
        repository: SecurityNotificationsRepository,
        sender: Arc<dyn VerificationEmailSender>,
    ) -> Self {
        Self { repository, sender }
    }

    pub async fn deliver_one(&self) -> Result<NotificationOutcome, sqlx::Error> {
        let Some(notification) = self.repository.claim().await? else {
            return Ok(NotificationOutcome::Idle);
        };

        let delivery_result = tokio::time::timeout(
            EMAIL_DELIVERY_TIMEOUT,
            self.sender
                .send_security_notice(&notification.recipient_email, EMAIL_LOCALE),
        )
        .await;
        match delivery_result {
            Ok(Ok(())) => Ok(if self.repository.delivered(&notification).await? {
                NotificationOutcome::Delivered
            } else {
                NotificationOutcome::Superseded
            }),
            Ok(Err(error)) => {
                tracing::warn!(%error, "Security notification delivery failed");
                self.schedule_notification_retry(
                    &notification,
                    NotificationDeliveryFailure::ProviderFailed,
                )
                .await
            }
            Err(error) => {
                tracing::warn!(%error, "Security notification delivery timed out");
                self.schedule_notification_retry(
                    &notification,
                    NotificationDeliveryFailure::TimedOut,
                )
                .await
            }
        }
    }

    async fn schedule_notification_retry(
        &self,
        notification: &SecurityNotification,
        failure: NotificationDeliveryFailure,
    ) -> Result<NotificationOutcome, sqlx::Error> {
        if !self.repository.retry(notification, failure).await? {
            return Ok(NotificationOutcome::Superseded);
        }
        if notification.attempt_count >= MAX_NOTIFICATION_DELIVERY_ATTEMPTS {
            Ok(NotificationOutcome::Exhausted)
        } else {
            Ok(NotificationOutcome::Retried)
        }
    }

    async fn process_batch(&self, shutdown: &tokio::sync::watch::Receiver<bool>) {
        for _ in 0..SECURITY_NOTIFICATION_BATCH_SIZE {
            if *shutdown.borrow() {
                break;
            }
            match self.deliver_one().await {
                Ok(NotificationOutcome::Idle) => break,
                Ok(NotificationOutcome::Exhausted) => {
                    tracing::warn!("Security notification retry budget exhausted")
                }
                Ok(_) => {}
                Err(error) => {
                    crate::db::log_database_error("Process security notification", &error);
                    break;
                }
            }
        }
    }

    pub async fn run(self, mut shutdown: tokio::sync::watch::Receiver<bool>) -> anyhow::Result<()> {
        let mut interval = tokio::time::interval(SECURITY_NOTIFICATION_POLL_INTERVAL);
        interval.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
        loop {
            tokio::select! {
                biased;
                _ = shutdown.wait_for(|stopping| *stopping) => return Ok(()),
                _ = interval.tick() => {}
            }
            self.process_batch(&shutdown).await;
        }
    }
}
