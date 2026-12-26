// Forge: model, texture, light-bake and animate in plain Odin. See README.md.
package forge

import "core:math"
import "core:math/linalg"

vec2 :: [2]f32
vec3 :: [3]f32
vec4 :: [4]f32
mat4 :: matrix[4, 4]f32

// Material ids, shared with shaders/world.frag
Mat :: enum u8 {
	Plain = 0, Terrain, House, Apartment, Tile, Sheet, Ballast, Sleeper, Rail, Concrete, Asphalt, Brick, Glass, Foliage,
	Tactile, Sign, Light, Enamel, Wood, Shop, Metal, Car_Paint, Interior, Grass, Paving,
	Panel, Brushed, Cloth, Planks, Under,
	Skin, Garment, Hair,
	Wall, Window, Block, Turf, Stone, Rolled, Fan,
	Car_Glass, Car_Lamp, Tyre,
}

Vertex :: struct {
	pos: vec3,
	nrm: [2]i16, // octahedral, fine enough for the reflections in polished paint
	col: [4]u8, // square-root encoded rgb, ambient occlusion
	uv:  vec2,
	mat: [4]u8, // material, parameter, sub-kind, 1 = tinted per object
}

Range :: struct { first, count: u32 }
Mesh :: struct { solid, glass: Range, r: f32 } // index ranges, bounding radius

Builder :: struct {
	v:   [dynamic]Vertex,
	i:   [dynamic]u32, // opaque
	g:   [dynamic]u32, // blended glass
	xf:  mat4,
	col: [4]u8,
	mat: [4]u8,
}

builder_make :: proc() -> (b: Builder) {
	b.xf = 1
	b.col = 255
	return
}
builder_free :: proc(b: ^Builder) {
	delete(b.v); delete(b.i); delete(b.g)
}

// Adds what another builder holds.
append_builder :: proc(b, o: ^Builder) {
	base := u32(len(b.v))
	append(&b.v, ..o.v[:])
	for i in o.i do append(&b.i, i + base)
	for i in o.g do append(&b.g, i + base)
}

pen_dim: f32 = 1 // ambient light reaching what is being modelled (low inside the tunnel)
// Sets the pen. Colours are display-referred 0..1.
pen :: proc(b: ^Builder, m: Mat, c: vec3, param: f32 = 0.6, sub: u8 = 0, tinted := false, ao: f32 = 1) {
	b.mat = {u8(m), u8(clamp(param, 0, 1) * 255), sub, tinted ? 1 : 0}
	b.col = {u8(clamp(c.x, 0, 1) * 255), u8(clamp(c.y, 0, 1) * 255), u8(clamp(c.z, 0, 1) * 255), u8(clamp(ao * pen_dim, 0, 1) * 255)}
}

// Unit vectors folded on to a square, and back.
oct :: proc(n: vec3) -> [2]i16 {
	s := abs(n.x) + abs(n.y) + abs(n.z)
	if s == 0 do return 0
	q := n.xy / s
	if n.z < 0 do q = {(1 - abs(q.y)) * (q.x < 0 ? -1 : 1), (1 - abs(q.x)) * (q.y < 0 ? -1 : 1)}
	return {i16(math.round(q.x * 32767)), i16(math.round(q.y * 32767))}
}
unoct :: proc(e: [2]i16) -> vec3 {
	q := vec2{f32(e.x), f32(e.y)} / 32767
	n := vec3{q.x, q.y, 1 - abs(q.x) - abs(q.y)}
	t := max(-n.z, 0)
	n.x += n.x < 0 ? t : -t; n.y += n.y < 0 ? t : -t
	return linalg.normalize(n)
}
vert :: proc(b: ^Builder, p, n: vec3, uv: vec2 = 0) -> u32 {
	q := b.xf * vec4{p.x, p.y, p.z, 1}
	m := b.xf * vec4{n.x, n.y, n.z, 0}
	append(&b.v, Vertex{q.xyz, oct(m.xyz), b.col, uv, b.mat})
	return u32(len(b.v) - 1)
}
tri :: proc(b: ^Builder, a, c, d: u32) {
	if b.mat.x == u8(Mat.Glass) do append(&b.g, a, c, d)
	else do append(&b.i, a, c, d)
}
quad_n :: proc(b: ^Builder, p: [4]vec3, n: [4]vec3, uv: [4]vec2) {
	i: [4]u32
	for k in 0 ..< 4 do i[k] = vert(b, p[k], n[k], uv[k])
	tri(b, i[0], i[1], i[2]); tri(b, i[0], i[2], i[3])
}
normal_of :: proc(a, b, c: vec3) -> vec3 { return linalg.normalize0(linalg.cross(b - a, c - a)) }
// Flat quad; uv defaults to metres along its two edges.
quad :: proc(b: ^Builder, p0, p1, p2, p3: vec3, uv0: vec2 = 0, uv1: vec2 = 0) {
	n := normal_of(p0, p1, p2)
	if n == 0 do n = normal_of(p0, p2, p3)
	u1 := uv1
	if uv0 == 0 && uv1 == 0 do u1 = {linalg.length(p1 - p0), linalg.length(p3 - p0)}
	quad_n(b, {p0, p1, p2, p3}, n, {{uv0.x, uv0.y}, {u1.x, uv0.y}, {u1.x, u1.y}, {uv0.x, u1.y}})
}
// Two-sided sign panel: `c` centre, `r` half width vector, `u` half height vector.
panel :: proc(b: ^Builder, c, r, u: vec3, uv: vec4) {
	quad(b, c - r - u, c + r - u, c + r + u, c - r + u, {uv.x, uv.w}, {uv.z, uv.y})
}
box :: proc(b: ^Builder, c, h: vec3, bottom := true) {
	x, y, z := vec3{h.x, 0, 0}, vec3{0, h.y, 0}, vec3{0, 0, h.z}
	quad(b, c - x - y + z, c + x - y + z, c + x + y + z, c - x + y + z)
	quad(b, c + x - y - z, c - x - y - z, c - x + y - z, c + x + y - z)
	quad(b, c + x - y + z, c + x - y - z, c + x + y - z, c + x + y + z)
	quad(b, c - x - y - z, c - x - y + z, c - x + y + z, c - x + y - z)
	quad(b, c - x + y + z, c + x + y + z, c + x + y - z, c - x + y - z)
	if bottom do quad(b, c - x - y - z, c + x - y - z, c + x - y + z, c - x - y + z)
}
box2 :: proc(b: ^Builder, lo, hi: vec3, bottom := true) { box(b, (lo + hi) / 2, (hi - lo) / 2, bottom) }

basis :: proc(d: vec3) -> (s, t: vec3) {
	s = linalg.normalize(linalg.cross(d, abs(d.y) > 0.9 ? vec3{1, 0, 0} : vec3{0, 1, 0}))
	t = linalg.cross(s, d)
	return
}
tube :: proc(b: ^Builder, p0, p1: vec3, r0, r1: f32, n := 8, caps := true) {
	d := linalg.normalize0(p1 - p0)
	if d == 0 do return
	s, t := basis(d)
	L := linalg.length(p1 - p0)
	base := u32(len(b.v))
	for k in 0 ..= n {
		a := f32(k) / f32(n) * math.TAU
		e := s * math.cos(a) + t * math.sin(a)
		u := f32(k) / f32(n) * math.TAU * max(r0, r1)
		vert(b, p0 + e * r0, e, {u, 0}); vert(b, p1 + e * r1, e, {u, L})
	}
	for k in 0 ..< u32(n) {
		i := base + k * 2
		tri(b, i, i + 2, i + 3); tri(b, i, i + 3, i + 1)
	}
	if caps {
		for end in 0 ..< 2 {
			c, r, m := p0, r0, -d
			if end == 1 do c, r, m = p1, r1, d
			if r < 0.004 do continue
			o := vert(b, c, m)
			for k in 0 ..= n {
				a := f32(k) / f32(n) * math.TAU
				vert(b, c + (s * math.cos(a) + t * math.sin(a)) * r, m)
				if k > 0 do tri(b, o, o + u32(k), o + u32(k) + 1)
			}
		}
	}
}
rod :: proc(b: ^Builder, p0, p1: vec3, r: f32, n := 6) { tube(b, p0, p1, r, r, n, false) }

sphere :: proc(b: ^Builder, c, r: vec3, nu := 10, nv := 6, uv_height := false) {
	base := u32(len(b.v))
	for j in 0 ..= nv {
		th := f32(j) / f32(nv) * math.PI
		for i in 0 ..= nu {
			ph := f32(i) / f32(nu) * math.TAU
			n := vec3{math.sin(th) * math.cos(ph), math.cos(th), math.sin(th) * math.sin(ph)}
			vert(b, c + n * r, linalg.normalize(n / r), uv_height ? {0, 0.5 + 0.5 * n.y} : {f32(i), f32(j)})
		}
	}
	w := u32(nu + 1)
	for j in 0 ..< u32(nv) do for i in 0 ..< u32(nu) {
		k := base + j * w + i
		tri(b, k, k + 1, k + w + 1); tri(b, k, k + w + 1, k + w)
	}
}

// Simple polygon triangulation by ear clipping; pts counter-clockwise seen from above (x, z south).
ear_clip :: proc(pts: []vec2, out: ^[dynamic][3]int) {
	n := len(pts)
	idx := make([dynamic]int, 0, n, context.temp_allocator)
	area: f32
	for k in 0 ..< n {
		a, b := pts[k], pts[(k + 1) % n]
		area += a.x * b.y - b.x * a.y
	}
	for k in 0 ..< n do append(&idx, area > 0 ? k : n - 1 - k)
	crs :: proc(a, b, c: vec2) -> f32 { return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
	guard := 0
	for len(idx) > 3 && guard < 4000 {
		guard += 1
		cut := false
		ear: for k in 0 ..< len(idx) {
			m := len(idx)
			i0, i1, i2 := idx[(k + m - 1) % m], idx[k], idx[(k + 1) % m]
			a, b, c := pts[i0], pts[i1], pts[i2]
			if crs(a, b, c) <= 1e-5 do continue
			for j in idx {
				if j == i0 || j == i1 || j == i2 do continue
				p := pts[j]
				if crs(a, b, p) >= 0 && crs(b, c, p) >= 0 && crs(c, a, p) >= 0 do continue ear
			}
			append(out, [3]int{i0, i1, i2})
			ordered_remove(&idx, k)
			cut = true
			break
		}
		if !cut do ordered_remove(&idx, 0)
	}
	if len(idx) == 3 do append(out, [3]int{idx[0], idx[1], idx[2]})
}

translate :: proc(p: vec3) -> mat4 { return linalg.matrix4_translate_f32(p) }
rot_y :: proc(a: f32) -> mat4 { return linalg.matrix4_rotate_f32(a, {0, 1, 0}) }
rot_x :: proc(a: f32) -> mat4 { return linalg.matrix4_rotate_f32(a, {1, 0, 0}) }
rot_z :: proc(a: f32) -> mat4 { return linalg.matrix4_rotate_f32(a, {0, 0, 1}) }
scale_m :: proc(s: vec3) -> mat4 { return linalg.matrix4_scale_f32(s) }
// Columns right, up, back-to-front (+z = dir), origin.
frame_mat :: proc(o, dir, up: vec3) -> mat4 {
	f := linalg.normalize(dir)
	r := linalg.normalize(linalg.cross(up, f)) // +x is the left-hand side when looking along +z
	u := linalg.cross(f, r)
	return mat4{r.x, u.x, f.x, o.x, r.y, u.y, f.y, o.y, r.z, u.z, f.z, o.z, 0, 0, 0, 1}
}

// Small deterministic random source.
Rng :: struct { s: u32 }
rnd :: proc(r: ^Rng) -> f32 {
	r.s ~= r.s << 13; r.s ~= r.s >> 17; r.s ~= r.s << 5
	return f32(r.s & 0xffffff) / 16777216
}
rr :: proc(r: ^Rng, lo, hi: f32) -> f32 { return lo + (hi - lo) * rnd(r) }
hash1 :: proc(i: int) -> f32 { r := Rng{u32(i) * 2654435761 + 12345}; rnd(&r); rnd(&r); return rnd(&r) }
smooth :: proc(a, b, x: f32) -> f32 { t := clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t) }
damp :: proc(a, b, k, dt: f32) -> f32 { return b + (a - b) * math.exp(-k * dt) }
pick :: proc(q: int, a, b, c: $T) -> T { return q == 0 ? a : q == 1 ? b : c } // by level of detail
