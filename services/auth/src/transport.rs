use std::{net::SocketAddr, path::Path, sync::Arc, time::Duration};

use anyhow::ensure;
use axum::{extract::ConnectInfo, Extension, Router};
use hyper::server::conn::http1;
use hyper_util::{
    rt::{TokioIo, TokioTimer},
    service::TowerToHyperService,
};
use ipnet::IpNet;
use tokio::{net::TcpListener, sync::watch, task::JoinSet, time::timeout};
use tokio_rustls::{
    rustls::{
        self,
        pki_types::{pem::PemObject, CertificateDer, PrivateKeyDer},
        ServerConfig,
    },
    TlsAcceptor,
};

pub struct TlsServer {
    listener: TcpListener,
    acceptor: TlsAcceptor,
    router: Router,
    pub allowed_peers: Vec<IpNet>,
    pub local_limit: usize,
    pub header_timeout: Duration,
    pub request_timeout: Duration,
    pub handshake_timeout: Duration,
}

impl TlsServer {
    pub fn new(listener: TcpListener, acceptor: TlsAcceptor, router: Router) -> Self {
        Self {
            listener,
            acceptor,
            router,
            allowed_peers: Vec::new(),
            local_limit: 256,
            header_timeout: Duration::from_secs(5),
            request_timeout: Duration::from_secs(30),
            handshake_timeout: Duration::from_secs(2),
        }
    }

    pub async fn run(self, mut shutdown: watch::Receiver<bool>) -> anyhow::Result<()> {
        let mut connections = JoinSet::new();
        loop {
            tokio::select! {
                biased;
                _ = shutdown.wait_for(|stopping| *stopping) => break,
                completed = connections.join_next(), if !connections.is_empty() => {
                    if let Some(Err(error)) = completed {
                        tracing::warn!(panicked = error.is_panic(), "TLS connection task stopped");
                    }
                }
                accepted = self.listener.accept() => {
                    let (stream, peer) = accepted
                        .map_err(|_| anyhow::anyhow!("TLS listener failed"))?;
                    if connections.len() >= self.local_limit
                        || !self.allowed_peers.iter().any(|net| net.contains(&peer.ip()))
                    {
                        continue;
                    }

                    let acceptor = self.acceptor.clone();
                    let router = self.router.clone().layer(Extension(ConnectInfo(peer)));
                    let handshake_timeout = self.handshake_timeout;
                    let header_timeout = self.header_timeout;
                    let request_timeout = self.request_timeout;
                    connections.spawn(async move {
                        let Ok(Ok(stream)) = timeout(handshake_timeout, acceptor.accept(stream)).await
                        else { return };
                        let mut http = http1::Builder::new();
                        http.timer(TokioTimer::new())
                            .header_read_timeout(header_timeout)
                            .max_headers(32)
                            .max_buf_size(16_384)
                            .keep_alive(false);
                        let _ = timeout(
                            header_timeout + request_timeout,
                            http.serve_connection(TokioIo::new(stream), TowerToHyperService::new(router)),
                        ).await;
                    });
                }
            }
        }
        drop(self.listener);
        while connections.join_next().await.is_some() {}
        Ok(())
    }
}

pub fn public_addr(value: &str) -> anyhow::Result<SocketAddr> {
    let addr: SocketAddr = value
        .parse()
        .map_err(|_| anyhow::anyhow!("Invalid public listen address"))?;
    ensure!(
        !addr.ip().is_unspecified() && addr.port() != 0,
        "Public listen address must specify an interface and port"
    );
    Ok(addr)
}

pub fn load_tls(cert: &Path, key: &Path) -> anyhow::Result<TlsAcceptor> {
    let cert = crate::internal::config::read_file(cert, false)?;
    let key = crate::internal::config::read_file(key, true)?;
    let certificates = CertificateDer::pem_slice_iter(&cert)
        .collect::<Result<Vec<_>, _>>()
        .map_err(|_| anyhow::anyhow!("Invalid TLS certificate"))?;
    let mut keys = PrivateKeyDer::pem_slice_iter(&key);
    let private_key = keys
        .next()
        .transpose()
        .map_err(|_| anyhow::anyhow!("Invalid TLS private key"))?
        .ok_or_else(|| anyhow::anyhow!("Missing TLS private key"))?;
    ensure!(keys.next().is_none(), "Ambiguous TLS private keys");
    let mut config =
        ServerConfig::builder_with_provider(Arc::new(rustls::crypto::ring::default_provider()))
            .with_safe_default_protocol_versions()
            .map_err(|_| anyhow::anyhow!("Invalid TLS versions"))?
            .with_no_client_auth()
            .with_single_cert(certificates, private_key)
            .map_err(|_| anyhow::anyhow!("Invalid or mismatched TLS key and certificate"))?;
    config.alpn_protocols = vec![b"http/1.1".to_vec()];
    Ok(TlsAcceptor::from(Arc::new(config)))
}
