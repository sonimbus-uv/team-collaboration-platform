use anyhow::Context;
use tokio::{sync::watch, time};

use crate::{
    config::EventPublisherConfig,
    infrastructure::rabbitmq_event_channel::RabbitMqEventChannel,
    repositories::event_outbox_repository::{EventOutboxRepository, OutboxKind},
};

pub(crate) async fn run_event_publisher(
    outbox_repository: EventOutboxRepository,
    publisher_config: EventPublisherConfig,
    mut shutdown_signal: watch::Receiver<bool>,
) -> anyhow::Result<()> {
    loop {
        tokio::select! {
            biased;

            _ = shutdown_signal.wait_for(|stopping| *stopping) => return Ok(()),

            publication_result = publish_events_until_disconnected(&outbox_repository, &publisher_config) => {
                if let Err(error) = publication_result {
                    tracing::warn!(
                        error = %format_args!("{error:#}"),
                        "Auth event publisher will retry"
                    );
                }
            }
        }

        tokio::select! {
            _ = shutdown_signal.wait_for(|stopping| *stopping) => return Ok(()),
            _ = time::sleep(publisher_config.reconnect_delay) => {}
        }
    }
}

async fn publish_events_until_disconnected(
    outbox_repository: &EventOutboxRepository,
    publisher_config: &EventPublisherConfig,
) -> anyhow::Result<()> {
    let event_channel = RabbitMqEventChannel::connect(
        &publisher_config.broker_url,
        publisher_config.operation_timeout,
    )
    .await?;

    loop {
        let mut published_any_event = false;

        for outbox_kind in OutboxKind::ALL {
            published_any_event |=
                publish_next_outbox_event(outbox_repository, &event_channel, outbox_kind).await?;
        }

        if !published_any_event {
            time::sleep(publisher_config.idle_poll_interval).await;

            anyhow::ensure!(
                event_channel.is_connected(),
                "RabbitMQ event channel disconnected"
            );
        }
    }
}

async fn publish_next_outbox_event(
    outbox_repository: &EventOutboxRepository,
    event_channel: &RabbitMqEventChannel,
    outbox_kind: OutboxKind,
) -> anyhow::Result<bool> {
    let pending_event = outbox_repository
        .reserve_pending_event(outbox_kind)
        .await
        .context("Reserve the next pending outbox event")?;

    let Some(event) = pending_event else {
        return Ok(false);
    };

    event_channel
        .publish_and_confirm(&event)
        .await
        .with_context(|| format!("Publish outbox event {}", event.event_id))?;

    outbox_repository
        .mark_event_published(&event)
        .await
        .with_context(|| format!("Record publication of outbox event {}", event.event_id))?;

    Ok(true)
}
