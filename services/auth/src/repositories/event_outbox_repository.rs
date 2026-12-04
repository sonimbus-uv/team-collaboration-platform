use sqlx::PgPool;
use uuid::Uuid;

#[derive(Clone, Copy)]
pub enum OutboxKind {
    SessionRevocation,
    Profile,
}

impl OutboxKind {
    pub const ALL: [Self; 2] = [Self::SessionRevocation, Self::Profile];

    fn table(self) -> &'static str {
        match self {
            Self::SessionRevocation => "auth.session_revocation_outbox",
            Self::Profile => "auth.profile_outbox",
        }
    }
}

pub struct ClaimedEvent {
    pub event_id: Uuid,
    pub payload: serde_json::Value,
    kind: OutboxKind,
    attempt: Uuid,
}

impl ClaimedEvent {
    pub fn outbox_kind(&self) -> OutboxKind {
        self.kind
    }
}

pub struct EventOutboxRepository {
    pool: PgPool,
}

impl EventOutboxRepository {
    pub fn new(pool: PgPool) -> Self {
        Self { pool }
    }

    pub async fn reserve_pending_event(
        &self,
        kind: OutboxKind,
    ) -> Result<Option<ClaimedEvent>, sqlx::Error> {
        let table = kind.table();
        let attempt = Uuid::new_v4();
        let query = format!(
            r#"
            WITH candidate AS (
                SELECT event_id FROM {table}
                WHERE published_at IS NULL AND next_attempt_at <= clock_timestamp()
                ORDER BY next_attempt_at, occurred_at
                LIMIT 1 FOR UPDATE SKIP LOCKED
            )
            UPDATE {table} AS pending SET delivery_attempt = $1,
                next_attempt_at = clock_timestamp() + interval '10 seconds'
            FROM candidate WHERE pending.event_id = candidate.event_id
            RETURNING pending.event_id, pending.event
            "#,
        );
        let row = sqlx::query_as::<_, (Uuid, serde_json::Value)>(&query)
            .bind(attempt)
            .fetch_optional(&self.pool)
            .await?;
        Ok(row.map(|(event_id, payload)| ClaimedEvent {
            event_id,
            payload,
            kind,
            attempt,
        }))
    }

    pub async fn mark_event_published(&self, event: &ClaimedEvent) -> Result<(), sqlx::Error> {
        let table = event.kind.table();
        let query = format!(
            "UPDATE {table} SET published_at = clock_timestamp(), delivery_attempt = NULL \
             WHERE event_id = $1 AND delivery_attempt = $2",
        );
        sqlx::query(&query)
            .bind(event.event_id)
            .bind(event.attempt)
            .execute(&self.pool)
            .await?;
        Ok(())
    }
}
