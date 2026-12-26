// Small things strewn by the thousand near the line: grass, weeds, loose ballast and rail fastenings.
// Each cell holds its instances in random order, so drawing fewer of them thins the whole cell evenly.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"

Strewn :: enum { Grass, Weed, Stones, Chairs }
STREWN_REACH := [Strewn]f32{.Grass = 62, .Weed = 70, .Stones = 26, .Chairs = 34} // also given to the vertex shader, which shrinks things to nothing there
STREW_CELL :: f32(24)
Strew_Cell :: struct { lo, hi: vec3, rng: [Strewn]Range }

@(private = "file") cells: map[[2]i32]^[Strewn][dynamic]Instance
noise_px: []u8 // the shader's noise tile, kept to repeat its choices here

@(private = "file")
strew :: proc(k: Strewn, p: vec3, scale, turn, stretch, tint, phase: f32) {
	c := [2]i32{i32(math.floor(p.x / STREW_CELL)), i32(math.floor(p.z / STREW_CELL))}
	t, ok := cells[c]
	if !ok { t = new([Strewn][dynamic]Instance); cells[c] = t }
	append(&t[k], Instance{{p.x, p.y, p.z, scale}, {turn, stretch, tint, phase}})
}

noise_at :: proc(u, v: f32, ch: int) -> f32 { // bilinear, wrapping, as the sampler does
	N :: 512
	x, y := u * N - .5, v * N - .5
	i, j := int(math.floor(x)), int(math.floor(y))
	a, b := x - f32(i), y - f32(j)
	t :: proc(i, j, ch: int) -> f32 { return f32(noise_px[((j & 511) * 512 + (i & 511)) * 4 + ch]) / 255 }
	return math.lerp(math.lerp(t(i, j, ch), t(i + 1, j, ch), a), math.lerp(t(i, j + 1, ch), t(i + 1, j + 1, ch), a), b)
}
// How grassy the ground is; the same sum as cover() in world.frag.
turf_cover :: proc(x, z: f32) -> f32 {
	w := &world
	i, j := clamp(int((x - w.x0) / w.cell + .5), 0, w.w - 1), clamp(int((z - w.z0) / w.cell + .5), 0, w.h - 1)
	L := w.land[(j * w.w + i) * 4:]
	sand, grass := f32(L[1]) / 255, f32(L[3]) / 255
	n1, mid, nl := noise_at(x * .11, z * .11, 0), noise_at(x * .5, z * .5, 0), noise_at(x * .013, z * .013, 1)
	g := smooth(.35, .60, grass * 1.5 - .25 + (n1 - .5) + (mid - .5) * .5)
	u := smooth(.50, .57, nl * .55 + n1 * .45 + (mid - .5) * .34)
	return max(g, u) * (1 - smooth(.3, .6, sand + (n1 - .5) * .3))
}

scatter_build :: proc() {
	r := Rng{31337}
	on_platform :: proc(p: vec2) -> bool {
		for q in plats {
			s := (q.s0 + q.s1) / 2
			if linalg.length(at(&world.down, s).xz - p) > (q.s1 - q.s0) / 2 + 12 do continue
			d, ref, ok := near_track(p.x, p.y)
			if !ok do return false
			c := ref.path == 0 ? f32(ref.i) : ref.path == 1 ? world.u2d[ref.i] : s
			if c > q.s0 - 1.5 && c < q.s1 + 1.5 && d < 6.5 do return true
		}
		return false
	}
	turf := 0
	d := &world.down
	for i in 0 ..< len(d.p) - 1 {
		if d.kind[i] == .Tunnel || d.kind[i] == .Bridge || d.kind[i] == .Viaduct do continue
		for side in ([]f32{-1, 1}) do for _ in 0 ..< 110 {
			t := rnd(&r)
			off := side * (2.3 + 17 * math.pow(t, 1.6))
			p := off_at(d, f32(i) + rnd(&r), off)
			e, _ := road_sample(p.x, p.z)
			if e < .30 do continue
			near, ref, ok := near_track(p.x, p.z)
			if ok && near < 2.25 do continue
			edge := ok && near < 3.1 // weeds take the foot of the ballast wherever nobody walks
			if ok && path_ref(ref.path).kind[ref.i] == .Street && near < 3 do continue
			if turf_cover(p.x, p.z) < (edge ? .02 : .45) do continue
			if edge && rnd(&r) < .55 do continue
			y := ground(p.x, p.z)
			if y < 1.3 || near_crossing(f32(i), 3) || on_platform(p.xz) || in_building(p.xz) do continue
			if rnd(&r) < .07 do strew(.Weed, {p.x, y - .02, p.z}, rr(&r, .25, .6), rnd(&r) * math.TAU, rr(&r, .8, 1.4), rnd(&r), rnd(&r) * 1.8)
			else do strew(.Grass, {p.x, y - .02, p.z}, rr(&r, .16, .34) * (edge ? 1.15 : 1), rnd(&r) * math.TAU, rr(&r, .7, 1.35), rnd(&r), rnd(&r) * 1.8)
			turf += 1
		}
	}
	for id in 0 ..< len(world.sidings) + 2 {
		p := path_ref(i16(id))
		for s: f32 = .2; s < p.len; s += .64 {
			i := int(s)
			if p.kind[i] == .Street || p.kind[i] == .Bridge || p.kind[i] == .Tunnel do continue
			if id == 1 && linalg.length(world.down.p[int(world.u2d[i])].xz - p.p[i].xz) < .22 do continue
			q, t := at(p, s), tan_at(p, s)
			strew(.Chairs, q, 1, math.atan2(-t.x, t.z), 1, rnd(&r), 0)
			for _ in 0 ..< 5 {
				x := rr(&r, -2.1, 2.1)
				y := abs(x) < 1.5 ? f32(-.150) : -.150 - (abs(x) - 1.5) * .505
				g := off_at(p, s + rr(&r, -.32, .32), x, y)
				strew(.Stones, g, rr(&r, .8, 1.25), rnd(&r) * math.TAU, rr(&r, .7, 1.2), rnd(&r), 0)
			}
		}
	}
	fmt.printfln("scatter: %d tufts", turf)
}

@(private = "file")
stone :: proc(b: ^Builder, r: ^Rng, c: vec3, q: f32) {
	P: [6]vec3
	D := [6]vec3{{1, 0, 0}, {-1, 0, 0}, {0, 1, 0}, {0, -1, 0}, {0, 0, 1}, {0, 0, -1}}
	turn := rot_y(rnd(r) * 6.28) * rot_x(rnd(r))
	for k in 0 ..< 6 { v := D[k] * q * rr(r, .7, 1.25) + vec3{rr(r, -.3, .3), rr(r, -.2, .2), rr(r, -.3, .3)} * q; w := turn * vec4{v.x, v.y, v.z, 0}; P[k] = c + w.xyz * {1, .72, 1} }
	F := [8][3]int{{0, 2, 4}, {4, 2, 1}, {1, 2, 5}, {5, 2, 0}, {0, 4, 3}, {4, 1, 3}, {1, 5, 3}, {5, 0, 3}}
	for f in F[:6] {
		n := normal_of(P[f[0]], P[f[1]], P[f[2]])
		if linalg.dot(n, (P[f[0]] + P[f[1]] + P[f[2]]) / 3 - c) < 0 do n = -n
		tri(b, vert(b, P[f[0]], n), vert(b, P[f[1]], n), vert(b, P[f[2]], n))
	}
}
scatter_meshes :: proc(b: ^Builder) -> (out: [Strewn]Mesh) {
	r := Rng{8}
	b.xf = 1
	mark :: proc(b: ^Builder, k: Strewn) { b.mat.w = 2; b.mat.y = u8(STREWN_REACH[k]) } // 2: shrinks away at a distance
	blade :: proc(b: ^Builder, r: ^Rng, root: vec3, a, tall, lean, w: f32, tip: f32) {
		d := vec3{math.cos(a), 0, math.sin(a)}
		s := vec3{-d.z, 0, d.x} * w
		p: [3]vec3
		for k in 0 ..< 3 { t := f32(k) / 2; p[k] = root + d * lean * t * t + {0, tall * (t - .18 * lean * t * t), 0} }
		n := linalg.normalize(vec3{d.x * -.5, 1, d.z * -.5})
		i0, i1 := vert(b, p[0] - s, n, {0, 0}), vert(b, p[0] + s, n, {1, 0})
		i2, i3 := vert(b, p[1] - s * .8, n, {0, .5}), vert(b, p[1] + s * .8, n, {1, .5})
		i4 := vert(b, p[2], n, {.5, 1})
		tri(b, i0, i1, i3); tri(b, i0, i3, i2); tri(b, i2, i3, i4)
	}
	for k in Strewn {
		m0 := u32(len(b.i))
		switch k {
		case .Grass:
			pen(b, .Turf, {rnd(&r), 0, 0}); mark(b, k)
			for _ in 0 ..< 24 { b.col.r = u8(rnd(&r) * 255); q := rnd(&r) * math.TAU; m := math.sqrt(rnd(&r)) * .75; blade(b, &r, {math.cos(q) * m, 0, math.sin(q) * m}, q + rr(&r, -1, 1), rr(&r, .45, 1.1), rr(&r, .15, .65), .032, 0) }
		case .Weed: // broad leaves in a rosette with a few seed heads
			pen(b, .Turf, 0, 0, 1); mark(b, k)
			for i in 0 ..< 14 { b.col.r = u8(rnd(&r) * 255); a := f32(i) * 2.4; blade(b, &r, {math.cos(a) * .05, 0, math.sin(a) * .05}, a, rr(&r, .25, .8), rr(&r, .35, .75), .085, 0) }
			for _ in 0 ..< 4 { a := rnd(&r) * 6.28; e := vec3{math.cos(a) * .25, rr(&r, .8, 1.2), math.sin(a) * .25}; b.col.r = 90; blade(b, &r, {}, a, e.y, .25, .012, 0); pen(b, .Turf, .5, 0, 2); mark(b, k); sphere(b, e * {1, .95, 1}, .045, 5, 3); pen(b, .Turf, 0, 0, 1); mark(b, k) }
		case .Stones:
			for _ in 0 ..< 15 { g := rr(&r, .50, .92); pen(b, .Stone, {g * .92, g * .85, g * .78}, 0, 0); mark(b, k); a := rnd(&r) * 6.28; m := math.sqrt(rnd(&r)) * .30; q := rr(&r, .017, .036); stone(b, &r, {math.cos(a) * m, q * .35, math.sin(a) * m}, q) }
		case .Chairs:
			for x in ([]f32{-1, 1}) {
				c := x * (GAUGE / 2 + .032)
				pen(b, .Stone, {.34, .24, .19}, 0, 1); mark(b, k)
				box(b, {c, -.133, 0}, {.155, .008, .085}, false)
				for o in ([]f32{-1, 1}) { box(b, {c + o * .085, -.112, 0}, {.028, .014, .045}, false); tube(b, {c + o * .115, -.13, .02}, {c + o * .115, -.075, .02}, .013, .013, 5) }
			}
		}
		out[k] = {solid = {m0, u32(len(b.i)) - m0}, r = 1.5}
	}
	return
}
scatter_flatten :: proc(inst: ^[dynamic]Instance) {
	r := Rng{5}
	for _, t in cells {
		c := Strew_Cell{lo = 1e9, hi = -1e9}
		for &l, k in t {
			for i := len(l) - 1; i > 0; i -= 1 { j := int(rnd(&r) * f32(i + 1)); l[i], l[j] = l[j], l[i] }
			c.rng[k] = {u32(len(inst)), u32(len(l))}
			for q in l { c.lo = linalg.min(c.lo, q.pos.xyz - 1); c.hi = linalg.max(c.hi, q.pos.xyz + 1) }
			append(inst, ..l[:])
			delete(l)
		}
		append(&gpu.strew, c)
		free(t)
	}
	delete(cells)
}
