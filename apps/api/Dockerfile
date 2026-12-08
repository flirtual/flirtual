# Debian rather than Alpine, to avoid DNS resolution issues in production.
#
# The release bundles ERTS compiled against the builder's glibc, so the runner
# must be the same Debian release or newer. `stable-slim` tracks the current
# stable, which the official Elixir images match or lag behind.
#
#   - https://hub.docker.com/_/elixir?tab=tags - for the build image
#   - https://hub.docker.com/_/debian?tab=tags - for the release image
#   - https://pkgs.org/ - resource for finding needed packages

FROM elixir:1.20.5-otp-29-slim@sha256:85b39770dd49e943ce86f2a8dcf7fc64c909c8df902d7dc8e69f405ecaab3769 AS builder

# install build dependencies
RUN apt-get update -y && apt-get install -y build-essential cmake git \
    && apt-get clean && rm -f /var/lib/apt/lists/*_*

# prepare build dir
WORKDIR /build/apps/api

# install hex + rebar
RUN mix local.hex --force && \
    mix local.rebar --force

# set build ENV
ENV MIX_ENV="prod"

# install mix dependencies
COPY apps/api/mix.exs apps/api/mix.lock ./
COPY packages/data/mix.exs /build/packages/data/
COPY packages/ash_rest/mix.exs /build/packages/ash_rest/
COPY packages/ash_manticore/mix.exs /build/packages/ash_manticore/
COPY packages/ash_shortuuid/mix.exs /build/packages/ash_shortuuid/
RUN mix deps.get --only $MIX_ENV
RUN mkdir config

# copy compile-time config files before we compile dependencies
# to ensure any relevant config change will trigger the dependencies
# to be re-compiled.
COPY apps/api/config/config.exs apps/api/config/${MIX_ENV}.exs config/
RUN mix deps.compile --skip-local-deps

COPY apps/api/priv priv

COPY packages/data/lib /build/packages/data/lib
COPY packages/data/content /build/packages/data/content
COPY packages/ash_rest/lib /build/packages/ash_rest/lib
COPY packages/ash_manticore/lib /build/packages/ash_manticore/lib
COPY packages/ash_shortuuid/lib /build/packages/ash_shortuuid/lib
COPY apps/api/lib lib

# Compile the release
RUN mix compile
RUN mix sentry.package_source_code

# Changes to config/runtime.exs don't require recompiling the code
COPY apps/api/config/runtime.exs config/

COPY apps/api/rel rel
RUN mix release

# start a new build stage so that the final image will only contain
# the compiled release and other runtime necessities
FROM debian:stable-slim@sha256:a64d9dbf633e2a2503afac76be521dc25d9b5765150b30d31a3914d4ae969cab

RUN apt-get update -y && apt-get install -y libstdc++6 openssl libncurses6 locales ca-certificates \
    && apt-get clean && rm -f /var/lib/apt/lists/*_*

# Set the locale
RUN sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen && locale-gen

ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

WORKDIR "/app"
RUN chown nobody /app

# set runner ENV
ENV MIX_ENV="prod"

COPY --from=cloudflare/cloudflared:2026.12.0@sha256:cfe98613e211b393c5dd7dfd7adc4d302a16d87d7601b5f193edf343cc1e0254 /usr/local/bin/cloudflared /usr/local/bin/cloudflared

# Only copy the final release from the build stage
COPY --from=builder --chown=nobody:root /build/apps/api/_build/${MIX_ENV}/rel/flirtual ./

USER nobody

CMD ["/app/bin/server"]
# Appended by flyctl
ENV ECTO_IPV6=true
ENV ERL_AFLAGS="-proto_dist inet6_tcp"
