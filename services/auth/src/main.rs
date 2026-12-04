mod config;
mod db;
mod dto;
mod email;
mod error;
mod handlers;
mod infrastructure;
mod internal;
mod ports;
mod protection;
mod providers;
mod repositories;
mod routes;
mod security;
mod services;
mod state;
#[cfg(test)]
mod tests;
mod transport;
mod validators;

use std::{sync::Arc, time::Duration};

use tokio::{sync::watch, task::JoinSet};

use repositories::{
    accounts_repository::AccountsRepository, sessions_repository::SessionsRepository,
};
use security::password_hasher::Argon2PasswordHasher;
use services::account_service::AuthService;
use state::AppState;

fn main() -> anyhow::Result<()> {
    let runtime = tokio::runtime::Builder::new_multi_thread()
        .enable_all()
        .build()?;
    let result = runtime.block_on(run());
    runtime.shutdown_timeout(Duration::from_secs(1));
    result
}

async fn run() -> anyhow::Result<()> {
    #[cfg(unix)]
    let signal = {
        use tokio::signal::unix::{signal, SignalKind};

        let mut terminate = signal(SignalKind::terminate())?;
        let mut interrupt = signal(SignalKind::interrupt())?;
        async move {
            tokio::select! {
                _ = terminate.recv() => (),
                _ = interrupt.recv() => (),
            }
            Ok::<(), std::io::Error>(())
        }
    };
    #[cfg(not(unix))]
    let signal = tokio::signal::ctrl_c();

    tokio::pin!(signal);
    let started = tokio::select! {
        result = &mut signal => return Ok(result?),
        result = start() => result?,
    };
    drain_on_shutdown(started.0, started.1, signal).await
}

async fn start() -> anyhow::Result<(watch::Sender<bool>, JoinSet<anyhow::Result<()>>)> {
    match dotenvy::dotenv() {
        Ok(_) => {}
        Err(dotenvy::Error::Io(error)) if error.kind() == std::io::ErrorKind::NotFound => {}
        Err(_) => {
            return Err(anyhow::anyhow!(
                "Failed to load .env; check its syntax and permissions"
            ))
        }
    }

    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| "auth_service=info".into()),
        )
        .init();

    let config = config::Config::from_env()?;
    let event_publisher_config = config::EventPublisherConfig::from_env()?;
    anyhow::ensure!(
        !config.trusted_proxy_ips.is_empty(),
        "Configure the authorized Nginx peer"
    );
    let public_addr = transport::public_addr(&config.server_addr)?;
    let public_cert = std::env::var_os("AUTH_PUBLIC_CERT_PATH")
        .ok_or_else(|| anyhow::anyhow!("AUTH_PUBLIC_CERT_PATH is required"))?;
    let public_key = std::env::var_os("AUTH_PUBLIC_KEY_PATH")
        .ok_or_else(|| anyhow::anyhow!("AUTH_PUBLIC_KEY_PATH is required"))?;
    let public_tls = transport::load_tls(
        std::path::Path::new(&public_cert),
        std::path::Path::new(&public_key),
    )?;
    let public_peers = config
        .trusted_proxy_ips
        .iter()
        .copied()
        .map(ipnet::IpNet::from)
        .collect();
    // Validate credentials and bind the private socket before starting either listener.
    let internal = match config.internal.clone() {
        Some(internal) => Some(
            internal::server::InternalServer::prepare(
                internal,
                config.redis_url.clone(),
                &config.database_url,
            )
            .await?,
        ),
        None => None,
    };
    let token_issuer = Arc::new(auth_service::tokens::issuer::AccessTokenIssuer::load(
        config.tokens.clone(),
    )?);
    let auth_rate_limiter = Arc::new(
        protection::auth_rate_limiter::AuthRateLimiter::from_config(&config)
            .map_err(|_| anyhow::anyhow!("Invalid Auth rate limiter configuration"))?,
    );

    let pool = db::connect(&config.database_url, config.database_max_connections)
        .await
        .map_err(|_| {
            anyhow::anyhow!("Database connection failed; check configuration and availability")
        })?;
    db::run_migrations(&pool)
        .await
        .map_err(|_| anyhow::anyhow!("Database migrations failed; check schema and permissions"))?;

    let state = build_state(config, pool.clone(), token_issuer, auth_rate_limiter)?;
    let cleanup_services = services::maintenance::CleanupServices {
        passwords: state.password_service.clone(),
        google: state.google_service.clone(),
        contact_email: state.contact_email_service.clone(),
    };
    let notification_service = state.security_notifications.clone();
    let app = routes::router(state);
    let listener = tokio::net::TcpListener::bind(public_addr).await?;
    let mut public = transport::TlsServer::new(listener, public_tls, app);
    public.allowed_peers = public_peers;
    let (shutdown, public_shutdown) = watch::channel(false);
    let mut tasks = JoinSet::new();
    tasks.spawn(public.run(public_shutdown));
    if let Some(publisher_config) = event_publisher_config {
        tasks.spawn(services::event_publisher::run_event_publisher(
            repositories::event_outbox_repository::EventOutboxRepository::new(pool),
            publisher_config,
            shutdown.subscribe(),
        ));
    }
    if let Some(internal) = internal {
        let stop = shutdown.subscribe();
        tasks.spawn(internal.run(stop));
    }
    tasks.spawn(services::maintenance::run_cleanup(
        cleanup_services,
        shutdown.subscribe(),
    ));
    if let Some(service) = notification_service {
        let stop = shutdown.subscribe();
        tasks.spawn(service.run(stop));
    }
    Ok((shutdown, tasks))
}

async fn drain_on_shutdown(
    shutdown: watch::Sender<bool>,
    mut tasks: JoinSet<anyhow::Result<()>>,
    signal: impl std::future::Future<Output = std::io::Result<()>>,
) -> anyhow::Result<()> {
    let mut result = tokio::select! {
        received = signal => received.map_err(anyhow::Error::from),
        exited = tasks.join_next() => match exited.expect("public listener is running") {
            Ok(result) => result,
            Err(error) => Err(error.into()),
        },
    };
    shutdown.send_replace(true);
    if tokio::time::timeout(Duration::from_secs(20), async {
        while let Some(exited) = tasks.join_next().await {
            if result.is_ok() {
                result = exited
                    .map_err(anyhow::Error::from)
                    .and_then(|result| result);
            }
        }
    })
    .await
    .is_err()
    {
        tracing::warn!("Auth shutdown grace period elapsed");
    }
    result
}

#[tokio::test]
async fn shutdown_waits_for_both_listeners() {
    use std::sync::atomic::{AtomicUsize, Ordering};

    let (shutdown, _) = watch::channel(false);
    let mut tasks = JoinSet::new();
    let drained = Arc::new(AtomicUsize::new(0));
    for _ in 0..2 {
        let mut stop = shutdown.subscribe();
        let drained = drained.clone();
        tasks.spawn(async move {
            stop.wait_for(|stopping| *stopping).await?;
            drained.fetch_add(1, Ordering::Relaxed);
            Ok(())
        });
    }
    tokio::time::timeout(
        Duration::from_secs(1),
        drain_on_shutdown(shutdown, tasks, async { Ok(()) }),
    )
    .await
    .unwrap()
    .unwrap();
    assert_eq!(drained.load(Ordering::Relaxed), 2);
}

fn build_state(
    config: config::Config,
    pool: sqlx::PgPool,
    token_issuer: Arc<auth_service::tokens::issuer::AccessTokenIssuer>,
    auth_rate_limiter: Arc<protection::auth_rate_limiter::AuthRateLimiter>,
) -> anyhow::Result<AppState> {
    let accounts_repository = AccountsRepository::new(pool.clone());
    let password_hasher = Arc::new(Argon2PasswordHasher);
    let sender: Arc<dyn ports::email_verification::VerificationEmailSender> =
        match config.email_provider {
            config::EmailProvider::Resend { api_key } => Arc::new(
                providers::resend::ResendEmailSender::new(api_key, config.email_from)?,
            ),
            config::EmailProvider::Mailpit { host, port } => Arc::new(
                providers::mailpit::MailpitEmailSender::new(host, port, config.email_from)?,
            ),
        };

    let email_verification_service =
        services::email_verification_service::EmailVerificationService::new(
            repositories::registration_attempts_repository::RegistrationAttemptsRepository::new(
                pool.clone(),
            ),
            sender.clone(),
            config.registration_code_hmac_secret.as_bytes(),
        )?;
    let password_processor = services::password_processor::PasswordProcessor::new(
        password_hasher,
        config.max_concurrent_hashes,
    );
    let auth_service = AuthService::new(
        accounts_repository,
        password_processor.clone(),
        email_verification_service.clone(),
    );

    let password_service = config
        .password_recovery_secret
        .as_ref()
        .map(|secret| {
            services::password_service::PasswordService::new(
                crate::services::password_service::PasswordServiceDependencies {
                    repository: crate::repositories::passwords_repository::PasswordsRepository::new(
                        pool.clone(),
                    ),
                    passwords: password_processor.clone(),
                    sender: sender.clone(),
                    limiter: auth_rate_limiter.clone(),
                },
                secret.as_bytes(),
            )
        })
        .transpose()?;
    let google_service = config
        .google
        .map(|google| {
            services::google_auth_service::GoogleAuthService::new(
                repositories::federated_auth_repository::FederatedAuthRepository::new(pool.clone()),
                services::session_service::SessionService::new(
                    SessionsRepository::new(pool.clone()),
                    password_processor.clone(),
                    token_issuer.clone(),
                ),
                google,
            )
        })
        .transpose()?;
    let contact_email_service = config
        .contact_email_secret
        .as_ref()
        .map(|secret| {
            services::contact_email_service::ContactEmailService::new(
                repositories::contact_email_repository::ContactEmailRepository::new(pool.clone()),
                sender.clone(),
                auth_rate_limiter.clone(),
                secret.as_bytes(),
            )
        })
        .transpose()?;
    let security_notifications = config.security_notifications_enabled.then(|| {
        services::security_notification_service::SecurityNotificationService::new(
            repositories::security_notifications_repository::SecurityNotificationsRepository {
                pool: pool.clone(),
            },
            sender,
        )
    });
    Ok(AppState {
        contact_email_service,
        security_notifications,
        google_service,
        password_service,
        login_enabled: config.login_enabled,
        token_issuer,
        pool,
        auth_service,
        email_verification_service,
        auth_rate_limiter,
    })
}
