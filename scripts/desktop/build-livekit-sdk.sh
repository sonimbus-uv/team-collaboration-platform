#!/usr/bin/env bash
set -Eeuo pipefail

readonly SDK_VERSION="0.1.0-sonimbus.1"

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
sdk="${root}/clients/desktop/livekit-sdk"

[ -x "${sdk}/gradlew" ] || { echo "error: ${sdk}/gradlew not found or not executable" >&2; exit 1; }

cd "${sdk}"
./gradlew publishToMavenLocal \
  -Pversion="${SDK_VERSION}" \
  -x test -x spotlessCheck -x javadoc \
  --console=plain
echo "published com.github.Trirrin.livekit-java-sdk:*:${SDK_VERSION} to ~/.m2"
