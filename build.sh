#!/usr/bin/env bash
# ./build.sh          optimised build -> build/enoden
# ./build.sh debug    fast compile with checks
set -euo pipefail
cd "$(dirname "$0")"
V=${VINLAND:-../vinland-ui}
mkdir -p build
shaders/build.sh
if [ "${1:-}" = debug ]; then odin build src -out:build/enoden-debug -collection:vinland="$V" -debug
else odin build src -out:build/enoden -collection:vinland="$V" -o:speed; fi
