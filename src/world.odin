// Loads assets/world.bin: real track geometry, elevation, roads and buildings around the Enoden.
package enoden

import "core:compress/deflate"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:mem"
import "core:slice"

Kind :: enum u8 { Ground = 0, Bridge = 1, Tunnel = 2, Viaduct = 3, Street = 4 }

Path :: struct {
	p:    []vec3, // rail-top centre, one sample per metre
	t:    []vec3, // unit tangent
	kind: []Kind,
	curv: []f32,  // signed curvature 1/m, positive turns right
	lim:  []f32,  // speed limit m/s
	len:  f32,
}
Platform :: struct { s0, s1, off: f32 }
Station :: struct {
	ja, en: string,
	s:      f32, // chainage on the down path
	plats:  []Platform,
	km:     f32,
}
Crossing :: struct {
	s, w: f32,
	dir:  vec2,
	road: bool,
	open: f32, // barrier angle 0 closed .. 1 open
	ring: bool,
	pos:  vec3,
}
Building :: struct { kind: int, seed: u32, h, y0, y1: f32, pts: []vec2 }
Road :: struct { w: f32, class: int, bridge, oneway: bool, pts: []vec2 }
Loop :: struct { a, b, ua, ub: f32, name: string } // where the up path leaves the down path, in both chainages

World :: struct {
	x0, z0, cell: f32,
	w, h:         int,
	hgt:          []f32,
	land:         []u8,
	rcell:        f32,
	rw, rh:       int,
	road:         []u8,
	down, up:     Path,
	sidings:      []Path,
	stations:     []Station,
	cross:        []Crossing,
	bld:          []Building,
	trees:        []vec3,
	roads:        []Road,
	torii:        []vec2,
	loops:        [dynamic]Loop,
	d2u, u2d:     []f32,
	grid:         map[[2]i32][dynamic]Track_Ref,
}
Track_Ref :: struct { path: i16, i: i32 }
world: World

OFFICIAL_KM := [15]f32{0, .6, 1.2, 1.9, 2.7, 3.3, 3.9, 4.7, 5.6, 6.8, 7.6, 8.3, 8.9, 9.2, 10.0}

@(private = "file") Reader :: struct { d: []u8, o: int }
@(private = "file") u32r :: proc(r: ^Reader) -> int { v := (cast(^u32le)&r.d[r.o])^; r.o += 4; return int(v) }
@(private = "file") f32r :: proc(r: ^Reader) -> f32 { v := (cast(^f32le)&r.d[r.o])^; r.o += 4; return f32(v) }
@(private = "file") strr :: proc(r: ^Reader) -> string { n := u32r(r); s := string(r.d[r.o:][:n]); r.o += n; return s }
@(private = "file") arrr :: proc(r: ^Reader, $T: typeid) -> []T {
	n := u32r(r) * 4 / size_of(T)
	out := make([]T, n)
	mem.copy(raw_data(out), &r.d[r.o], n * size_of(T))
	r.o += n * size_of(T)
	return out
}
@(private = "file") blobr :: proc(r: ^Reader) -> []u8 {
	n, z := u32r(r), u32r(r)
	buf: [dynamic]u8
	err := deflate.inflate_zlib(&buf, r.d[r.o:][:z], n)
	if err != nil do fmt.panicf("world.bin: bad blob: %v", err)
	r.o += z
	return buf[:]
}
@(private = "file") pathr :: proc(r: ^Reader) -> (p: Path) {
	a := arrr(r, vec4)
	n := len(a)
	p.p, p.t, p.kind, p.curv, p.lim = make([]vec3, n), make([]vec3, n), make([]Kind, n), make([]f32, n), make([]f32, n)
	for v, i in a { p.p[i] = v.xyz; p.kind[i] = Kind(int(v.w)) }
	p.len = f32(n - 1)
	for i in 0 ..< n do p.t[i] = linalg.normalize(p.p[min(i + 1, n - 1)] - p.p[max(i - 1, 0)])
	for i in 0 ..< n {
		a0, a1 := p.t[max(i - 5, 0)], p.t[min(i + 5, n - 1)]
		p.curv[i] = (a0.x * a1.z - a0.z * a1.x) / f32(max(min(i + 5, n - 1) - max(i - 5, 0), 1))
	}
	// limits from curvature (0.62 m/s2 of side acceleration), 45 km/h line speed, 25 in the street
	raw := make([]f32, n, context.temp_allocator)
	for i in 0 ..< n {
		k := max(abs(p.curv[i]), 1e-5)
		v := math.floor(math.sqrt(0.62 / k) * 3.6 / 5 + 0.3) * 5
		if p.kind[i] == .Street do v = min(v, 25)
		raw[i] = clamp(v, 15, 45) / 3.6
	}
	for i in 0 ..< n { // a board holds for the whole train-length zone
		m: f32 = 99
		for j in max(i - 12, 0) ..= min(i + 12, n - 1) do m = min(m, raw[j])
		p.lim[i] = m
	}
	// drop limit islands shorter than 60 m
	for i := 0; i < n; {
		j := i
		for j < n && p.lim[j] == p.lim[i] do j += 1
		if j - i < 60 && i > 0 && j < n && p.lim[i] > p.lim[i - 1] do for k in i ..< j do p.lim[k] = max(p.lim[i - 1], min(p.lim[i - 1], p.lim[j]))
		i = j
	}
	return
}

world_load :: proc(data: []u8) {
	r := Reader{data, 8}
	w := &world
	if string(data[:8]) != "ENOD0002" do fmt.panicf("world.bin has the wrong version; run tools/bake_world.py")
	w.x0, w.z0, w.cell = f32r(&r), f32r(&r), f32r(&r)
	w.w, w.h = u32r(&r), u32r(&r)
	raw := slice.reinterpret([]u16le, blobr(&r))
	w.hgt = make([]f32, len(raw))
	for v, i in raw do w.hgt[i] = f32(v) / 100 - 50
	w.land = blobr(&r)
	w.rcell = f32r(&r)
	w.rw, w.rh = u32r(&r), u32r(&r)
	w.road = blobr(&r)
	w.down, w.up = pathr(&r), pathr(&r)
	w.sidings = make([]Path, u32r(&r))
	for &s in w.sidings do s = pathr(&r)
	w.stations = make([]Station, u32r(&r))
	for &s, i in w.stations {
		s.ja, s.en, s.s, s.km = strr(&r), strr(&r), f32r(&r), OFFICIAL_KM[i]
		s.plats = make([]Platform, u32r(&r))
		for &p in s.plats do p = {f32r(&r), f32r(&r), f32r(&r)}
	}
	w.cross = make([]Crossing, u32r(&r))
	for &c in w.cross {
		c.s, c.w, c.dir = f32r(&r), f32r(&r), {f32r(&r), f32r(&r)}
		c.road = f32r(&r) > 0.5
		c.open = 1
		c.pos = at(&w.down, c.s)
	}
	w.bld = make([]Building, u32r(&r))
	for &b in w.bld {
		b.kind, b.seed = u32r(&r), u32(u32r(&r))
		b.h, b.y0, b.y1 = f32r(&r), f32r(&r), f32r(&r)
		b.pts = arrr(&r, vec2)
	}
	w.trees = arrr(&r, vec3)
	w.roads = make([]Road, u32r(&r))
	for &o in w.roads {
		o.w = f32r(&r)
		o.class, o.bridge, o.oneway = u32r(&r), u32r(&r) != 0, u32r(&r) != 0
		o.pts = arrr(&r, vec2)
	}
	w.torii = arrr(&r, vec2)

	add :: proc(id: i16, p: ^Path) {
		for q, i in p.p {
			k := [2]i32{i32(math.floor(q.x / 16)), i32(math.floor(q.z / 16))}
			if k not_in world.grid do world.grid[k] = make([dynamic]Track_Ref)
			append(&world.grid[k], Track_Ref{id, i32(i)})
		}
	}
	add(0, &w.down); add(1, &w.up)
	for &s, i in w.sidings do add(i16(i + 2), &s)

	// chainage maps between both running paths, and the loops where they part
	link :: proc(a, b: ^Path) -> []f32 {
		out := make([]f32, len(a.p))
		j := 0
		for p, i in a.p {
			best := max(f32)
			bj := j
			for k in max(j - 4, 0) ..< min(j + 40, len(b.p)) {
				d := linalg.length2(b.p[k].xz - p.xz)
				if d < best { best = d; bj = k }
			}
			j = bj
			out[i] = f32(j)
		}
		return out
	}
	w.d2u, w.u2d = link(&w.down, &w.up), link(&w.up, &w.down)
	apart := false
	start := 0
	names := [5]string{"鵠沼", "江ノ島", "峰ヶ原信号場", "稲村ヶ崎", "長谷"}
	for i in 0 ..< len(w.down.p) {
		d := linalg.length(w.up.p[int(w.d2u[i])].xz - w.down.p[i].xz)
		if d > 0.8 && !apart { apart = true; start = i }
		if d <= 0.8 && apart {
			apart = false
			if i - start > 50 do append(&w.loops, Loop{f32(start), f32(i), w.d2u[start], w.d2u[i], names[min(len(w.loops), 4)]})
		}
	}
}

path_ref :: proc(id: i16) -> ^Path { return id == 0 ? &world.down : id == 1 ? &world.up : &world.sidings[id - 2] }

at :: proc(p: ^Path, s: f32) -> vec3 {
	if s <= 0 do return p.p[0] + p.t[0] * s
	if s >= p.len do return p.p[len(p.p) - 1] + p.t[len(p.t) - 1] * (s - p.len)
	i := int(s)
	return linalg.lerp(p.p[i], p.p[min(i + 1, len(p.p) - 1)], s - f32(i))
}
tan_at :: proc(p: ^Path, s: f32) -> vec3 {
	c := clamp(s, 0, p.len - 0.001)
	i := int(c)
	return linalg.normalize(linalg.lerp(p.t[i], p.t[min(i + 1, len(p.t) - 1)], c - f32(i)))
}
idx :: proc(p: ^Path, s: f32) -> int { return clamp(int(s), 0, len(p.p) - 1) }
// Horizontal vector to the right of the direction of increasing chainage.
right_of :: proc(t: vec3) -> vec3 { return linalg.normalize(vec3{-t.z, 0, t.x}) }
off_at :: proc(p: ^Path, s, off: f32, y: f32 = 0) -> vec3 { return at(p, s) + right_of(tan_at(p, s)) * off + {0, y, 0} }

// Nearest track sample within 24 m.
near_track :: proc(x, z: f32) -> (d: f32, ref: Track_Ref, ok: bool) {
	d = 24 * 24
	cx, cz := i32(math.floor(x / 16)), i32(math.floor(z / 16))
	for j in cz - 1 ..= cz + 1 do for i in cx - 1 ..= cx + 1 {
		l := world.grid[{i, j}] or_continue
		for r in l {
			p := path_ref(r.path).p[r.i]
			e := (p.x - x) * (p.x - x) + (p.z - z) * (p.z - z)
			if e < d { d = e; ref = r; ok = true }
		}
	}
	d = math.sqrt(d)
	return
}

dem :: proc(x, z: f32) -> f32 {
	w := &world
	fx, fz := clamp((x - w.x0) / w.cell, 0, f32(w.w) - 1.001), clamp((z - w.z0) / w.cell, 0, f32(w.h) - 1.001)
	i, j := int(fx), int(fz)
	a, b := fx - f32(i), fz - f32(j)
	h := w.hgt[j * w.w + i:]
	return math.lerp(math.lerp(h[0], h[1], a), math.lerp(h[w.w], h[w.w + 1], a), b)
}

FORMATION :: 0.58 // rail top above the earthwork

// Ground height with the railway carved into it.
ground :: proc(x, z: f32) -> f32 {
	y := dem(x, z)
	d, r, ok := near_track(x, z)
	if !ok do return y
	p := path_ref(r.path)
	q := p.p[r.i]
	switch p.kind[r.i] {
	case .Ground:
		base := math.lerp(q.y - FORMATION, y, smooth(2.7, 8, d))
		if r.path < 2 do for &c in world.cross {
			if !c.road || abs(c.s - (r.path == 0 ? f32(r.i) : world.u2d[r.i])) > 14 do continue
			v := vec2{x, z} - c.pos.xz
			across := abs(v.x * c.dir.y - v.y * c.dir.x)
			k := smooth(c.w / 2 + 2.5, c.w / 2 + 0.6, across) * smooth(1.2, 1.9, d)
			base = math.lerp(base, math.lerp(q.y - 0.05, y, smooth(3, 15, d)), k)
		}
		return base
	case .Street:
		return math.lerp(q.y - 0.02, y, smooth(5, 16, d))
	case .Bridge:
		return min(y, q.y - 1.7)
	case .Tunnel:
		if d < 5 do return max(y, q.y + 6.4)
		return math.lerp(max(y, q.y + 6.4), y, smooth(5, 14, d))
	case .Viaduct:
		return min(y, q.y - 1.5)
	}
	return y
}
