FROM elixir:1.20.3-otp-29-slim AS build

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
ENV MIX_ENV=prod

RUN mix local.hex --force && mix local.rebar --force
COPY mix.exs mix.lock ./
COPY config/config.exs config/config.exs
RUN mix deps.get --only prod && mix deps.compile
COPY config/runtime.exs config/runtime.exs
COPY lib lib
COPY priv priv
RUN mix release

FROM debian:trixie-slim

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl libncurses6 libstdc++6 openssl \
    && rm -rf /var/lib/apt/lists/* \
    && useradd --system --create-home --uid 10001 files

WORKDIR /app
ENV LANG=C.UTF-8
COPY --from=build --chown=files:files /app/_build/prod/rel/sonimbus_files ./
USER files
EXPOSE 3003
CMD ["sh", "-c", "bin/sonimbus_files eval 'SonimbusFiles.Release.migrate()' && exec bin/sonimbus_files start"]
