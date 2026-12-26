#!/usr/bin/env bash
# GLSL -> SPIR-V, all shaders at once; only stale ones are rebuilt.
cd "$(dirname "$0")"; mkdir -p spv; fail=0; pids=()
for f in *.vert *.frag; do o=spv/$f.spv
  if [ ! -f $o ] || [ $f -nt $o ] || [ common.glsl -nt $o ] || [ lib.frag.glsl -nt $o ] || [ crowd.glsl -nt $o ] || [ kit.glsl -nt $o ] || [ leaf.glsl -nt $o ]; then glslc -O $f -o $o & pids+=($!); fi
done
for v in 1:leaf 2:train 3:crowd; do o=spv/world_${v#*:}.frag.spv   # the parts of world.frag; part 0, the town, is world.frag.spv
  if [ ! -f $o ] || [ world.frag -nt $o ] || [ leaf.glsl -nt $o ] || [ common.glsl -nt $o ] || [ lib.frag.glsl -nt $o ]; then glslc -O -DPART=${v%:*} world.frag -o $o & pids+=($!); fi
done
for p in "${pids[@]}"; do wait $p || fail=1; done; exit $fail
