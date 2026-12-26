#!/usr/bin/env bash
# Drives the whole line in simulation, both directions, dry and wet. No window or GPU needed.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
odin test src -collection:vinland="${VINLAND:-../vinland-ui}" -o:speed -out:build/simtest -define:ODIN_TEST_TRACK_MEMORY=false -define:ODIN_TEST_THREADS=1
