// What the town hides. Around the eye the skyline of solid things - ground and the walls of houses - is kept as a table:
// for every direction the steepest slope met so far, at growing distances. A box whose top stays below that line all
// across its width cannot be seen, so nothing in it is drawn. The solid heights are taken low on purpose: a cell counts
// only as high as the lowest thing in and beside it, so that gaps between houses never close.
package enoden

import "core:math"
import "core:math/linalg"

@(private = "file") CELL :: f32(1.5)
@(private = "file") DIRS :: 1024 // round the full circle, evenly along a diamond rather than a circle: no trigonometry to look one up
@(private = "file") REACH :: f32(520)
@(private = "file") RINGS :: 40
@(private = "file") ring_at :: proc(i: int) -> f32 { return 6 * math.pow(REACH / 6, f32(i) / (RINGS - 1)) }

skyline: struct {
	solid:  []i16, // decimetres
	n, m:   int,
	x0, z0: f32,
	on:     bool,
	eye:    vec3,
	ring:   [RINGS]f32,
	slope:  [DIRS][RINGS]f32, // steepest up to that ring
	ready:  [DIRS]u32,        // the frame in which a direction was last looked along
	dirs:   [DIRS]vec2,
	frame:  u32,
	tested, hidden: int,
	off:    bool,
}

conceal_build :: proc() {
	s, w := &skyline, &world
	s.x0, s.z0 = w.x0 - w.cell / 2, w.z0 - w.cell / 2
	s.n, s.m = int(f32(w.w) * w.cell / CELL), int(f32(w.h) * w.cell / CELL)
	s.solid = make([]i16, s.n * s.m)
	raw := make([]i16, s.n * s.m)
	defer delete(raw)
	for y in 0 ..< s.m do for x in 0 ..< s.n do raw[y * s.n + x] = i16(dem(s.x0 + (f32(x) + .5) * CELL, s.z0 + (f32(y) + .5) * CELL) * 10 - 2)
	for p in ([]^Path{&w.down, &w.up}) do for q, i in p.p { // cuttings and bridges beside the line are lower than the map says
		if i % 2 != 0 do continue
		cx, cy := int((q.x - s.x0) / CELL), int((q.z - s.z0) / CELL)
		tunnel := p.kind[i] == .Tunnel
		for y in max(cy - 7, 0) ..= min(cy + 7, s.m - 1) do for x in max(cx - 7, 0) ..= min(cx + 7, s.n - 1) { k := &raw[y * s.n + x]; k^ = min(k^, i16(tunnel ? -1000 : (q.y - 3) * 10)) }
	}
	_, _ = near_building(w.bld[0].pts[0], 0)
	for &b, i in w.bld {
		lo, hi := bld_box[i][0], bld_box[i][1]
		top := i16(((b.y0 + b.y1) / 2 + max(b.h, 2.8) - .4) * 10)
		for y in max(int((lo.y - s.z0) / CELL), 0) ..= min(int((hi.y - s.z0) / CELL), s.m - 1) do for x in max(int((lo.x - s.x0) / CELL), 0) ..= min(int((hi.x - s.x0) / CELL), s.n - 1) {
			if k := &raw[y * s.n + x]; k^ < top && polygon_has(b.pts, {s.x0 + (f32(x) + .5) * CELL, s.z0 + (f32(y) + .5) * CELL}) do k^ = top
		}
	}
	for y in 1 ..< s.m - 1 do for x in 1 ..< s.n - 1 { k := y * s.n + x; s.solid[k] = min(raw[k], raw[k - 1], raw[k + 1], raw[k - s.n], raw[k + s.n]) }
	for i in 0 ..< DIRS { // the inverse of `around`
		a := (f32(i) + .5) / DIRS * 4
		p := a < 1 ? vec2{1 - a, a} : a < 2 ? {1 - a, 2 - a} : a < 3 ? {a - 3, 2 - a} : {a - 3, a - 4}
		s.dirs[i] = linalg.normalize(p)
	}
	for i in 0 ..< RINGS do s.ring[i] = ring_at(i)
}

// Called once a frame before anything asks. Inside a hill or a house nothing is taken for hidden.
conceal_begin :: proc(eye: vec3) {
	s := &skyline
	s.frame += 1
	s.eye = eye
	s.tested, s.hidden = 0, 0
	x, y := int((eye.x - s.x0) / CELL), int((eye.z - s.z0) / CELL)
	s.on = len(s.solid) > 0 && !s.off && x > 2 && y > 2 && x < s.n - 3 && y < s.m - 3
	if !s.on do return
	for j in -1 ..= 1 do for i in -1 ..= 1 do if f32(s.solid[(y + j) * s.n + x + i]) * .1 > eye.y - .6 do s.on = false
	if near_tunnel(eye) do s.on = false
}
@(private = "file")
near_tunnel :: proc(e: vec3) -> bool { d, r, ok := near_track(e.x, e.z); if !ok || d > 12 do return false; p := path_ref(r.path); return p.kind[r.i] == .Tunnel && p.p[r.i].y + 7 > e.y }

@(private = "file")
look_along :: proc(k: int) {
	s := &skyline
	s.ready[k] = s.frame
	d := s.dirs[k]
	best, t := f32(-1e9), f32(4)
	for r in 0 ..< RINGS {
		for t < s.ring[r] {
			x, y := int((s.eye.x + d.x * t - s.x0) / CELL), int((s.eye.z + d.y * t - s.z0) / CELL)
			if x < 0 || y < 0 || x >= s.n || y >= s.m do break
			best = max(best, (f32(s.solid[y * s.n + x]) * .1 - s.eye.y) / t)
			t += t < 70 ? CELL : t < 180 ? CELL * 2 : CELL * 4 // what is stepped over only makes us draw more
		}
		s.slope[k][r] = best
	}
}

@(private = "file")
around :: proc(p: vec2) -> f32 { // 0..4, growing with the angle
	q := p.y / max(abs(p.x) + abs(p.y), 1e-6)
	return p.x >= 0 ? (q >= 0 ? q : 4 + q) : 2 - q
}
concealed :: proc(lo, hi: vec3) -> bool {
	s := &skyline
	if !s.on do return false
	s.tested += 1
	near := box_dist(s.eye, lo, hi)
	if near < 9 do return false
	// the slope to the highest line of the box that could show: its near edge from below, its far edge from above
	c := (lo + hi) / 2 - s.eye
	rad := linalg.length(vec2{hi.x - lo.x, hi.z - lo.z}) / 2
	far := linalg.length(c.xz) + rad
	h := hi.y - s.eye.y + .3
	want := h > 0 ? h / near : h / far
	r := 0
	for r + 1 < RINGS && s.ring[r + 1] <= near do r += 1
	if s.ring[r] > near do return false
	// directions covered by its four corners; the middle one is asked first, as it settles most
	U :: f32(DIRS) / 4
	a0 := around(c.xz)
	{ k := int(a0 * U) & (DIRS - 1); if s.ready[k] != s.frame do look_along(k); if s.slope[k][r] <= want do return false }
	w0, w1: f32
	for q in ([4]vec2{{lo.x, lo.z}, {hi.x, lo.z}, {lo.x, hi.z}, {hi.x, hi.z}}) {
		a := around(q - s.eye.xz) - a0
		if a > 2 do a -= 4
		if a < -2 do a += 4
		w0, w1 = min(w0, a), max(w1, a)
	}
	i0, i1 := int(math.floor((a0 + w0) * U)) - 1, int(math.floor((a0 + w1) * U)) + 1
	for i in i0 ..= i1 { k := i & (DIRS - 1); if s.ready[k] != s.frame do look_along(k); if s.slope[k][r] <= want do return false }
	s.hidden += 1
	return true
}
