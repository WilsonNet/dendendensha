// How high the town stands around every spot: the sine of the horizon in eight directions, from terrain, houses and
// trees. One small map gives the shaders three things: how much sky lights a surface from the side it faces, what light
// comes back from the houses instead, and where in a reflection the sky ends and the street begins.
package enoden

import "core:fmt"
import "core:math"
import "core:sync"
import "core:thread"

HORIZON_CELL :: f32(3)
@(private = "file") LEVELS :: 6
@(private = "file") Job :: struct { n, m: int, top: [LEVELS][]f32, w, h: [LEVELS]int, floor: []f32, px: []u8, next: int }

// Four directions side by side: the left half holds +x, +x+z, +z, -x+z, the right half their opposites.
horizon_map :: proc() -> (px: []u8, n, m: int) {
	w := &world
	W, H := f32(w.w) * w.cell, f32(w.h) * w.cell
	x0, z0 := w.x0 - w.cell / 2, w.z0 - w.cell / 2
	n, m = int(W / HORIZON_CELL), int(H / HORIZON_CELL)
	cx, cz := W / f32(n), H / f32(m)
	j := Job{n = n, m = m}
	j.top[0], j.floor = make([]f32, n * m), make([]f32, n * m)
	j.w[0], j.h[0] = n, m
	defer { delete(j.floor); for t in j.top do delete(t) }
	for y in 0 ..< m do for x in 0 ..< n { v := dem(x0 + (f32(x) + .5) * cx, z0 + (f32(y) + .5) * cz); j.floor[y * n + x] = v; j.top[0][y * n + x] = v }
	_, _ = near_building(w.bld[0].pts[0], 0)
	for &b, i in w.bld {
		lo, hi := bld_box[i][0], bld_box[i][1]
		for y in max(int((lo.y - z0) / cz), 0) ..= min(int((hi.y - z0) / cz), m - 1) do for x in max(int((lo.x - x0) / cx), 0) ..= min(int((hi.x - x0) / cx), n - 1) {
			if t := &j.top[0][y * n + x]; polygon_has(b.pts, {x0 + (f32(x) + .5) * cx, z0 + (f32(y) + .5) * cz}) do t^ = max(t^, (b.y0 + b.y1) / 2 + b.h + .8)
		}
	}
	for t in w.trees { // crowns let some light through, so they count for a little less than their height
		x, y := int((t.x - x0) / cx), int((t.y - z0) / cz)
		if x < 0 || y < 0 || x >= n || y >= m do continue
		q := &j.top[0][y * n + x]
		q^ = max(q^, j.floor[y * n + x] + t.z * .8)
	}
	for l in 1 ..< LEVELS { // the highest point of ever larger squares
		a, b := j.w[l - 1], j.h[l - 1]
		j.w[l], j.h[l] = (a + 1) / 2, (b + 1) / 2
		j.top[l] = make([]f32, j.w[l] * j.h[l])
		for &t in j.top[l] do t = -1e9
		for y in 0 ..< b do for x in 0 ..< a { t := &j.top[l][y / 2 * j.w[l] + x / 2]; t^ = max(t^, j.top[l - 1][y * a + x]) }
	}
	j.px = make([]u8, n * 2 * m * 4)
	work :: proc(raw: rawptr) {
		j := (^Job)(raw)
		// distance in cells and the level of the pyramid that is read there
		STEP := [?]struct { d: f32, l: uint }{{1, 0}, {2, 0}, {3.2, 0}, {4.8, 1}, {7, 1}, {10.5, 2}, {16, 2}, {25, 3}, {40, 3}, {66, 4}, {110, 4}, {190, 5}, {320, 5}}
		for {
			y := sync.atomic_add(&j.next, 1)
			if y >= j.m do return
			for x in 0 ..< j.n {
				eye := j.floor[y * j.n + x] + 1.2
				for k in 0 ..< 8 {
					a := f32(k) * math.TAU / 8
					d := vec2{math.cos(a), math.sin(a)}
					best: f32 = 0
					for s in STEP {
						X, Y := int(f32(x) + .5 + d.x * s.d), int(f32(y) + .5 + d.y * s.d)
						if X < 0 || Y < 0 || X >= j.n || Y >= j.m do break
						best = max(best, (j.top[s.l][(Y >> s.l) * j.w[s.l] + (X >> s.l)] - eye) / (s.d * HORIZON_CELL))
					}
					j.px[(y * j.n * 2 + x + (k > 3 ? j.n : 0)) * 4 + k & 3] = u8(best / math.sqrt(1 + best * best) * 255)
				}
			}
		}
	}
	th: [8]^thread.Thread
	for &t in th do t = thread.create_and_start_with_data(&j, work)
	for t in th { thread.join(t); thread.destroy(t) }
	return j.px, n, m
}

horizon_upload :: proc() {
	px, n, m := horizon_map()
	defer delete(px)
	gpu.horizon = tex_make(u32(n * 2), u32(m), .R8G8B8A8_UNORM, {.SAMPLER})
	tex_upload(gpu.horizon, px, u32(n * 2), u32(m))
	fmt.printfln("horizon map: %d x %d", n, m)
}
