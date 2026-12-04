use std::time::Duration;

use anyhow::Context;
use lapin::{
    options::{BasicPublishOptions, ConfirmSelectOptions},
    BasicProperties, Channel, Confirmation, Connection, ConnectionProperties,
};
use tokio::time;

use crate::repositories::event_outbox_repository::{ClaimedEvent, OutboxKind};

const EVENT_EXCHANGE: &str = "sonimbus.events";
const JSON_CONTENT_TYPE: &str = "application/json";
const PERSISTENT_DELIVERY_MODE: u8 = 2;

pub(crate) struct RabbitMqEventChannel {
    connection: Connection,
    channel: Channel,
    operation_timeout: Duration,
}

impl RabbitMqEventChannel {
    pub(crate) async fn connect(
        broker_url: &str,
        operation_timeout: Duration,
    ) -> anyhow::Result<Self> {
        let connection = time::timeout(
            operation_timeout,
            Connection::connect(broker_url, ConnectionProperties::default()),
        )
        .await
        .context("RabbitMQ connection timed out")?
        .context("Connect to RabbitMQ")?;

        let channel = time::timeout(operation_timeout, connection.create_channel())
            .await
            .context("RabbitMQ channel creation timed out")?
            .context("Create RabbitMQ channel")?;

        time::timeout(
            operation_timeout,
            channel.confirm_select(ConfirmSelectOptions::default()),
        )
        .await
        .context("RabbitMQ confirm mode setup timed out")?
        .context("Enable RabbitMQ publisher confirms")?;

        Ok(Self {
            connection,
            channel,
            operation_timeout,
        })
    }

    pub(crate) fn is_connected(&self) -> bool {
        self.connection.status().connected() && self.channel.status().connected()
    }

    pub(crate) async fn publish_and_confirm(&self, event: &ClaimedEvent) -> anyhow::Result<()> {
        let routing_key = match event.outbox_kind() {
            OutboxKind::SessionRevocation => "session.revoked",
            OutboxKind::Profile => "user.updated",
        };
        let message_body =
            serde_json::to_vec(&event.payload).context("Encode outbox event as JSON")?;
        let message_properties = BasicProperties::default()
            .with_content_type(JSON_CONTENT_TYPE.into())
            .with_delivery_mode(PERSISTENT_DELIVERY_MODE)
            .with_message_id(event.event_id.to_string().into());

        let confirmation = time::timeout(self.operation_timeout, async {
            let pending_confirmation = self
                .channel
                .basic_publish(
                    EVENT_EXCHANGE.into(),
                    routing_key.into(),
                    BasicPublishOptions {
                        mandatory: true,
                        ..Default::default()
                    },
                    &message_body,
                    message_properties,
                )
                .await
                .context("Publish outbox event to RabbitMQ")?;

            pending_confirmation
                .await
                .context("Receive RabbitMQ publisher confirmation")
        })
        .await
        .context("RabbitMQ publish and confirmation timed out")??;

        match confirmation {
            Confirmation::Ack(None) => Ok(()),
            Confirmation::Ack(Some(returned)) | Confirmation::Nack(Some(returned)) => {
                anyhow::bail!(
                    "RabbitMQ returned an event on {routing_key}: {} ({})",
                    returned.reply_text,
                    returned.reply_code
                );
            }
            Confirmation::Nack(None) => {
                anyhow::bail!("RabbitMQ negatively acknowledged an event on {routing_key}");
            }
            Confirmation::NotRequested => {
                anyhow::bail!("Publisher confirmation was unavailable on {routing_key}");
            }
        }
    }
}
