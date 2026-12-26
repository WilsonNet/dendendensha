#!/usr/bin/env bash
# GLSL -> SPIR-V, all shaders at once; only stale ones are rebuilt.
cd "$(dirname "$0")"; mkdir -p spv; fail=0; pids=()
for f in *.vert *.frag; do o=spv/$f.spv
  if [ ! -f $o ] || [ $f -nt $o ] || [ common.glsl -nt $o ] || [ lib.frag.glsl -nt $o ] || [ crowd.glsl -nt $o ] || [ kit.glsl -nt $o ]; then glslc -O $f -o $o & pids+=($!); fi
done
for p in "${pids[@]}"; do wait $p || fail=1; done; exit $fail
