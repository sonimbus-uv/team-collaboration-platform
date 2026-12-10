FROM hexpm/elixir:1.20.4-erlang-29.1.2-debian-trixie-20261027-slim AS toolchain

WORKDIR /workspace/services/reports

RUN mix local.hex --force && mix local.rebar --force

FROM toolchain AS build

ENV MIX_ENV=prod

COPY services/shared/access_tokens /workspace/services/shared/access_tokens
COPY services/reports/mix.exs services/reports/mix.lock ./
COPY services/reports/config/config.exs config/config.exs
RUN mix deps.get --only prod --check-locked && mix deps.compile

COPY services/reports/config/runtime.exs config/runtime.exs
COPY services/reports/lib lib
COPY services/reports/priv priv
RUN mix compile --warnings-as-errors && mix release

FROM debian:trixie-20261123-slim AS runtime

RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl libncurses6 libsctp1 libssl3t64 libstdc++6 \
    && rm -rf /var/lib/apt/lists/* \
    && install -d -o 65534 -g 65534 /app

WORKDIR /app
COPY --from=build --chown=65534:65534 /workspace/services/reports/_build/prod/rel/sonimbus_reports ./

ENV REPORTS_HTTP_IP=0.0.0.0
ENV REPORTS_SERVER=true
ENV LANG=C.UTF-8

USER 65534:65534
EXPOSE 3004
CMD ["bin/sonimbus_reports", "start"]
