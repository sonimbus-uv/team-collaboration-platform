FROM rust:1.95.0-bookworm AS build
WORKDIR /build
COPY Cargo.toml Cargo.lock ./
COPY src ./src
COPY migrations ./migrations
RUN cargo build --locked --release --bin auth-service

FROM debian:12.15-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/* \
    && groupadd --gid 10001 auth \
    && useradd --uid 10001 --gid auth --no-create-home auth
COPY --from=build /build/target/release/auth-service /usr/local/bin/auth-service
WORKDIR /opt/sonimbus/auth
USER 10001:10001
ENTRYPOINT ["/usr/local/bin/auth-service"]
