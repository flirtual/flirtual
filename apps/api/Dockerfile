# Debian rather than Alpine, to avoid DNS resolution issues in production.
#
# The release bundles ERTS compiled against the builder's glibc, so the runner
# must be the same Debian release or newer. `stable-slim` tracks the current
# stable, which the official Elixir images match or lag behind.
#
#   - https://hub.docker.com/_/elixir?tab=tags - for the build image
#   - https://hub.docker.com/_/debian?tab=tags - for the release image
#   - https://pkgs.org/ - resource for finding needed packages

FROM elixir:1.20.5-otp-29-slim@sha256:26c1b699eeb46518c8782681d42d60464002f4f8edc103ae01c5321c1cf28831 AS builder

# install build dependencies
RUN apt-get update -y && apt-get install -y --no-install-recommends build-essential ca-certificates cmake git \
    && apt-get clean && rm -f /var/lib/apt/lists/*_*

# prepare build dir
WORKDIR /build/apps/api

# install hex + rebar
RUN mix local.hex --force && \
    mix local.rebar --force

# set build ENV
ENV MIX_ENV="prod"

# compile dependencies, and their C code, on four cores at once
ENV MIX_OS_DEPS_COMPILE_PARTITION_COUNT="4"
ENV MAKEFLAGS="-j4"

COPY packages /build/packages
COPY apps/api .

# The mounts keep what earlier builds compiled, so Mix only compiles what changed since.
RUN --mount=type=cache,target=/build/apps/api/deps,sharing=locked \
    --mount=type=cache,target=/build/apps/api/_build,sharing=locked \
    mix deps.get --only $MIX_ENV && \
    mix compile && \
    mix sentry.package_source_code && \
    mix release --path /release

# start a new build stage so that the final image will only contain
# the compiled release and other runtime necessities
FROM debian:stable-slim@sha256:09afc6087a444deec19abd798c3329eb75ced50e45e37455e4fe638ef4bc84db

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
COPY --from=builder --chown=nobody:root /release ./

USER nobody

CMD ["/app/bin/server"]
# Appended by flyctl
ENV ECTO_IPV6=true
ENV ERL_AFLAGS="-proto_dist inet6_tcp"
