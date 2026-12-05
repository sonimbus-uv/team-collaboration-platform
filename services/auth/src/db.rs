use sqlx::{postgres::PgPoolOptions, PgPool};

pub async fn connect(database_url: &str, max_connections: u32) -> Result<PgPool, sqlx::Error> {
    PgPoolOptions::new()
        .max_connections(max_connections)
        .connect(database_url)
        .await
}

pub async fn run_migrations(pool: &PgPool) -> Result<(), sqlx::migrate::MigrateError> {
    sqlx::migrate!("./migrations").run(pool).await
}

pub(crate) fn log_database_error(operation: &str, error: &sqlx::Error) {
    if let Some(database_error) = error.as_database_error() {
        tracing::warn!(operation, sqlstate = ?database_error.code(), "Auth database operation failed");
        return;
    }

    let error_kind = match error {
        sqlx::Error::PoolTimedOut => "pool-timeout",
        sqlx::Error::PoolClosed => "pool-closed",
        sqlx::Error::Io(_) => "io",
        sqlx::Error::Tls(_) => "tls",
        sqlx::Error::RowNotFound => "row-not-found",
        _ => "driver-error",
    };
    tracing::warn!(operation, error_kind, "Auth database operation failed");
}
