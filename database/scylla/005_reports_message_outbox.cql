CREATE TABLE IF NOT EXISTS sonimbus_core.reports_message_outbox (
    shard int,
    event_id timeuuid,
    payload text,
    PRIMARY KEY ((shard), event_id)
);
