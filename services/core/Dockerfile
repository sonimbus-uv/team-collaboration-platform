FROM elixir:1.20.3-otp-29-slim AS build

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /workspace/services/core
ENV MIX_ENV=prod

RUN mix local.hex --force && mix local.rebar --force

COPY services/shared/access_tokens /workspace/services/shared/access_tokens
COPY services/core/mix.exs services/core/mix.lock ./
RUN mix deps.get --only prod
RUN mkdir config
COPY services/core/config/config.exs services/core/config/prod.exs config/
RUN mix deps.compile

COPY services/core/priv priv
COPY services/core/lib lib
COPY services/core/config/runtime.exs config/
RUN mix release

FROM debian:trixie-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends libstdc++6 openssl libncurses6 ca-certificates curl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --create-home --uid 10001 core

WORKDIR /app
ENV LANG=C.UTF-8 \
    PHX_SERVER=true \
    PORT=3002

COPY --from=build --chown=core:core /workspace/services/core/_build/prod/rel/core ./

USER core
EXPOSE 3002

CMD ["sh", "-c", "bin/core eval 'Core.Release.migrate()' && exec bin/core start"]
