#!/bin/bash

set -e

# renovate: datasource=github-releases depName=containerbase/erlang-prebuild
install-tool erlang 29.2.0.0
# renovate: datasource=github-releases depName=elixir-lang/elixir extractVersion=^v(?<version>.*)$
install-tool elixir 1.20.5
# renovate: datasource=node-version depName=node
install-tool node 26.14.0
# renovate: datasource=npm depName=pnpm
install-tool pnpm 12.28.0

runuser -u ubuntu renovate
