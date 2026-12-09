#!/usr/bin/env bash
#
# End-to-end proof of the fix: a dev container with the code-server Feature stops within seconds,
# with exit code 0, rather than after the runtime's 10 seconds, with exit code 137 after SIGKILL.
#
# Usage: test/e2e/code-server-stop.sh [<the Feature's folder>]
#
# DOCKER names the runtime, `docker` by default, such as `podman`.

set -euo pipefail

feature="$(cd "${1:-src/code-server}" && pwd)"

docker="${DOCKER:-docker}"

workspace="$(mktemp -d)"

container="code-server-stop-e2e"

trap '"${docker}" rm --force "${container}" >/dev/null 2>&1 || true; kill "${up:-}" 2>/dev/null || true; rm -rf "${workspace}"' EXIT

"${docker}" rm --force "${container}" >/dev/null 2>&1 || true

mkdir -p "${workspace}/.devcontainer"

cp -r "${feature}" "${workspace}/.devcontainer/code-server"

cat >"${workspace}/.devcontainer/devcontainer.json" <<JSON
{
  "image": "mcr.microsoft.com/devcontainers/base:ubuntu",
  "runArgs": ["--name=${container}"],
  "features": {
    "./code-server": { "auth": "none" }
  }
}
JSON

# In the background, since with Podman `up` may never end after the container started, as
# devcontainers/cli's issue 1236 says: the script waits for code-server instead.
devcontainer up --workspace-folder "${workspace}" --docker-path "${docker}" >"${workspace}/up.log" 2>&1 &

up=$!

deadline=$((SECONDS + 900))

until "${docker}" exec "${container}" grep -q 'HTTP server listening' /tmp/code-server.log 2>/dev/null; do
    if ((SECONDS > deadline)); then
        cat "${workspace}/up.log"

        exit 1
    fi

    sleep 2
done

started=${SECONDS}

"${docker}" stop "${container}" >/dev/null

seconds=$((SECONDS - started))

exit_code="$("${docker}" inspect --format '{{.State.ExitCode}}' "${container}")"

echo "The container stopped after ${seconds} s, with exit code ${exit_code}."

if ((seconds >= 5)) || [ "${exit_code}" != 0 ]; then
    exit 1
fi
