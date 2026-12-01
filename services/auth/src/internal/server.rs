use std::sync::Arc;

use sqlx::{
    postgres::{PgConnectOptions, PgPoolOptions},
    ConnectOptions,
};
use tokio::net::TcpListener;
use tokio_rustls::TlsAcceptor;

use crate::transport::{load_tls, TlsServer};

use super::{config::InternalConfig, credentials::ServiceCredentials, InternalApi};

pub struct InternalServer;

impl InternalServer {
    pub async fn prepare(
        config: InternalConfig,
        redis_url: String,
        database_url: &str,
    ) -> anyhow::Result<TlsServer> {
        config.validate()?;
        let acceptor = load_tls(&config.certificate_path, &config.key_path)?;
        let credentials = ServiceCredentials::load(&config.credentials_path)?;
        // Isolate read-only session checks and their SQL timeout from the public pool.
        let database_options: PgConnectOptions = database_url
            .parse()
            .map_err(|_| anyhow::anyhow!("Invalid internal database configuration"))?;
        let sql_timeout_ms = config.sql_timeout.as_millis();
        let pool = PgPoolOptions::new()
            .max_connections(config.concurrent_per_service.min(10))
            .acquire_timeout(config.sql_timeout)
            .after_connect(move |connection, _| {
                Box::pin(async move {
                    sqlx::query(&format!("SET statement_timeout={sql_timeout_ms}"))
                        .execute(&mut *connection)
                        .await?;
                    sqlx::query("SET default_transaction_read_only=on")
                        .execute(connection)
                        .await?;
                    Ok(())
                })
            })
            .connect_with(database_options.disable_statement_logging())
            .await
            .map_err(|_| anyhow::anyhow!("Cannot connect internal session-check database"))?;
        let api = InternalApi::new(config.clone(), credentials, redis_url, pool)?;
        let listener = TcpListener::bind(config.addr)
            .await
            .map_err(|_| anyhow::anyhow!("Cannot bind internal HTTPS listener"))?;
        Ok(Self::configure(listener, acceptor, &api))
    }

    pub(crate) fn configure(
        listener: TcpListener,
        acceptor: TlsAcceptor,
        api: &Arc<InternalApi>,
    ) -> TlsServer {
        let mut server = TlsServer::new(listener, acceptor, api.router());
        server.allowed_peers = api.config.allowed_peers.clone();
        server.local_limit = api.config.local_limit;
        server.header_timeout = api.config.header_timeout;
        server.request_timeout = api.config.request_timeout;
        server.handshake_timeout = api.config.handshake_timeout;
        server
    }
}
