#!/usr/bin/env bash
# Simulation tests, no window or GPU: whole line both ways dry and wet, by hand, every start, the lesson, the crowd, the doors, the scenery's budget, and the modelling kit.
# One binary per test (state is global), built and run side by side.
set -uo pipefail
cd "$(dirname "$0")"
mkdir -p build
pids=() fail=0
for t in full_line hand_driven every_start lesson_works crowd_flows doors_wait scenery_budget; do
  odin test src -collection:vinland="${VINLAND:-../vinland-ui}" -o:speed -out:build/test-$t -define:ODIN_TEST_TRACK_MEMORY=false \
    -define:ODIN_TEST_THREADS=1 -define:ODIN_TEST_NAMES=enoden.$t >build/test-$t.log 2>&1 & pids+=($!)
done
odin test forge -out:build/test-forge >build/test-forge.log 2>&1 & pids+=($!)
for p in "${pids[@]}"; do wait "$p" || fail=1; done
grep -hvE 'Warning|Suggestion|may keep a reference|^\s*\^|^\s*(models_build|ui.init|if headless|if frame)|^$|INFO' build/test-*.log
exit $fail
