// Terrain, buildings, trees, roadside furniture.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"

TREE_CELL :: f32(56) // detail is chosen per cell
chunk_builders: map[[2]i32]^[Layer]Builder
tree_inst: map[[2]i32]^[3][dynamic]Instance
wire_list: map[[2]i32]^[dynamic]Wire

ckey :: proc(x, z: f32) -> [2]i32 { return {i32(math.floor(x / CHUNK)), i32(math.floor(z / CHUNK))} }
cb :: proc(p: vec3, l: Layer = .Near) -> ^Builder {
	k := ckey(p.x, p.z)
	c, ok := chunk_builders[k]
	if !ok {
		c = new([Layer]Builder)
		for &b in c do b = builder_make()
		chunk_builders[k] = c
	}
	c[l].xf = 1
	return &c[l]
}
wire :: proc(a, b: vec3, r: f32 = 0.008, shade: f32 = 0.03) {
	m := (a + b) / 2
	k := ckey(m.x, m.z)
	l, ok := wire_list[k]
	if !ok { l = new([dynamic]Wire); wire_list[k] = l }
	append(l, Wire{{a.x, a.y, a.z, r}, {b.x, b.y, b.z, shade}})
}
// Sagging span.
span :: proc(a, b: vec3, sag: f32, r: f32 = 0.008, n := 6) {
	p := a
	for i in 1 ..= n {
		t := f32(i) / f32(n)
		q := linalg.lerp(a, b, t) - vec3{0, sag * 4 * t * (1 - t), 0}
		wire(p, q, r)
		p = q
	}
}
plant :: proc(p: vec3, scale: f32, kind: int, r: ^Rng) {
	k := [2]i32{i32(math.floor(p.x / TREE_CELL)), i32(math.floor(p.z / TREE_CELL))}
	t, ok := tree_inst[k]
	if !ok { t = new([3][dynamic]Instance); tree_inst[k] = t }
	append(&t[kind], Instance{{p.x, p.y, p.z, scale}, {rnd(r) * math.TAU, rr(r, 0.85, 1.25), rnd(r), rnd(r) * 6}})
}

// Takes away what was planted where a car now stands.
parking_clear :: proc() {
	for &c in parked {
		k := [2]i32{i32(math.floor(c.pos.x / TREE_CELL)), i32(math.floor(c.pos.z / TREE_CELL))}
		for j in k.y - 1 ..= k.y + 1 do for i in k.x - 1 ..= k.x + 1 {
			t := tree_inst[{i, j}] or_continue
			for &l in t do for n := len(l) - 1; n >= 0; n -= 1 {
				d := l[n].pos.xyz - c.pos
				if abs(d.x * c.fwd.x + d.z * c.fwd.z) < 2.9 && abs(d.x * c.fwd.z - d.z * c.fwd.x) < 1.8 do unordered_remove(&l, n)
			}
		}
	}
}

road_sample :: proc(x, z: f32) -> (edge, centre: f32) {
	w := &world
	i, j := int((x - w.x0) / w.rcell), int((z - w.z0) / w.rcell)
	if i < 0 || j < 0 || i >= w.rw || j >= w.rh do return 8, 8
	k := (j * w.rw + i) * 2
	return (f32(w.road[k]) - 128) / 16, f32(w.road[k + 1]) / 32
}

terrain_build :: proc() {
	w := &world
	x1, z1 := w.x0 + f32(w.w - 1) * w.cell, w.z0 + f32(w.h - 1) * w.cell
	for cz := math.floor(w.z0 / CHUNK); cz * CHUNK < z1; cz += 1 do for cx := math.floor(w.x0 / CHUNK); cx * CHUNK < x1; cx += 1 {
		ox, oz := cx * CHUNK, cz * CHUNK
		// distance of this chunk from the line picks its resolution
		near := false
		mid := false
		for r := 0; r < len(w.down.p); r += 20 {
			d := box_dist(w.down.p[r], {ox, 0, oz}, {ox + CHUNK, 0, oz + CHUNK})
			if d < 45 do near = true
			if d < 520 do mid = true
		}
		n := near ? 64 : mid ? 20 : 10
		st := CHUNK / f32(n)
		hs := make([]f32, (n + 3) * (n + 3), context.temp_allocator)
		H :: proc(hs: []f32, n, i, j: int) -> f32 { return hs[(j + 1) * (n + 3) + i + 1] }
		top := f32(-99)
		for j in -1 ..= n + 1 do for i in -1 ..= n + 1 {
			x, z := ox + f32(i) * st, oz + f32(j) * st
			h := near ? ground(x, z) : dem(x, z)
			hs[(j + 1) * (n + 3) + i + 1] = h
			top = max(top, h)
		}
		if top < -7 do continue // open sea: water covers it
		b := cb({ox + 1, 0, oz + 1}, .Far)
		pen(b, .Terrain, 1)
		base := u32(len(b.v))
		for j in 0 ..= n do for i in 0 ..= n {
			nn := linalg.normalize(vec3{H(hs, n, i - 1, j) - H(hs, n, i + 1, j), 2 * st, H(hs, n, i, j - 1) - H(hs, n, i, j + 1)})
			q := vec2{ox + f32(i) * st, oz + f32(j) * st}
			vert(b, {q.x, H(hs, n, i, j), q.y}, nn)
		}
		for j in 0 ..< n do for i in 0 ..< n {
			if near { // leave the tunnel mouths open
				x, z := ox + (f32(i) + 0.5) * st, oz + (f32(j) + 0.5) * st
				if d, r, ok := near_track(x, z); ok && d < 4.2 && r.path < 2 {
					p := path_ref(r.path)
					a, c := p.kind[max(int(r.i) - 5, 0)], p.kind[min(int(r.i) + 5, len(p.kind) - 1)]
					if a != c && (a == .Tunnel || c == .Tunnel) do continue
				}
			}
			k := base + u32(j * (n + 1) + i)
			tri(b, k, k + u32(n) + 1, k + u32(n) + 2)
			tri(b, k, k + u32(n) + 2, k + 1)
		}
		// skirts hide cracks between resolutions
		edge :: proc(b: ^Builder, p, q: vec3) { quad(b, p, q, q - {0, 6, 0}, p - {0, 6, 0}) }
		if top > 0 do for i in 0 ..< n {
			a, c := f32(i) * st, f32(i + 1) * st
			edge(b, {ox + a, H(hs, n, i, 0), oz}, {ox + c, H(hs, n, i + 1, 0), oz})
			edge(b, {ox + a, H(hs, n, i, n), oz + CHUNK}, {ox + c, H(hs, n, i + 1, n), oz + CHUNK})
			edge(b, {ox, H(hs, n, 0, i), oz + a}, {ox, H(hs, n, 0, i + 1), oz + c})
			edge(b, {ox + CHUNK, H(hs, n, n, i), oz + a}, {ox + CHUNK, H(hs, n, n, i + 1), oz + c})
		}
		free_all(context.temp_allocator)
	}
}

WALLS := [?]vec3{{.93, .91, .86}, {.90, .86, .77}, {.95, .95, .94}, {.80, .79, .77}, {.86, .78, .66}, {.70, .62, .53}, {.74, .80, .82}, {.88, .83, .80}, {.58, .55, .52}, {.90, .88, .80}, {.45, .40, .37}, {.83, .86, .84}}
ROOFS := [?]vec3{{.36, .38, .41}, {.42, .43, .45}, {.30, .31, .34}, {.45, .33, .27}, {.55, .33, .25}, {.33, .38, .42}, {.32, .40, .37}, {.50, .48, .45}}

// Distance to the line, coarse, for deciding how much detail a place deserves.
line_dist :: proc(c: vec2) -> f32 {
	best := f32(1e9)
	for i := 0; i < len(world.down.p); i += 25 { d := world.down.p[i].xz - c; best = min(best, d.x * d.x + d.y * d.y) }
	return math.sqrt(best)
}
// Block wall or clipped hedge around the plot, a shrub or two, an air conditioner, a parked bicycle's worth of clutter.
garden :: proc(r: ^Rng, ax, ay, lo, hi: vec2, wall: vec3) {
	o := rr(r, 1.0, 1.7)
	kind := rnd(r)
	A, B := lo - o, hi + o
	P := [4]vec2{A, {B.x, A.y}, B, {A.x, B.y}}
	W :: proc(ax, ay, q: vec2) -> vec2 { return ax * q.x + ay * q.y }
	clear_at :: proc(p: vec2, m: f32) -> bool {
		e, _ := road_sample(p.x, p.y)
		if e < .35 do return false
		if d, _, ok := near_track(p.x, p.y); ok && d < 3.6 do return false
		if _, hit := near_building(p, m); hit do return false
		return dem(p.x, p.y) > 1.5
	}
	gate := int(rnd(r) * 4)
	if kind < .72 do for e in 0 ..< 4 {
		p, q := W(ax, ay, P[e]), W(ax, ay, P[(e + 1) % 4])
		l := linalg.length(q - p)
		n := max(int(l / 2.2), 1)
		for i in 0 ..< n {
			if e == gate && i == n / 2 do continue
			a, c := linalg.lerp(p, q, f32(i) / f32(n)), linalg.lerp(p, q, f32(i + 1) / f32(n))
			if !clear_at((a + c) / 2, .15) do continue
			ya, yc := ground(a.x, a.y), ground(c.x, c.y)
			if abs(ya - yc) > 1.2 do continue
			if kind < .46 {
				b := cb({a.x, 0, a.y})
				pen(b, .Block, {.60, .59, .56}, .85)
				h: f32 = 1.2
				d := linalg.normalize0(c - a)
				s := vec3{-d.y, 0, d.x} * .06
				a0, c0 := vec3{a.x, ya - .4, a.y}, vec3{c.x, yc - .4, c.y}
				a1, c1 := vec3{a.x, ya + h, a.y}, vec3{c.x, yc + h, c.y}
				quad(b, a0 - s, c0 - s, c1 - s, a1 - s); quad(b, c0 + s, a0 + s, a1 + s, c1 + s); pen(b, .Concrete, {.62, .61, .58}, .85); box_line(b, a1 + {0, .03, 0}, c1 + {0, .03, 0}, .085)
			} else do for t in ([]f32{.25, .75}) { m := linalg.lerp(a, c, t); plant({m.x, ground(m.x, m.y) - .15, m.y}, rr(r, 1.25, 1.6), 2, r) }
		}
	}
	for _ in 0 ..< 3 {
		e := int(rnd(r) * 4)
		m := W(ax, ay, linalg.lerp(P[e], P[(e + 1) % 4], rnd(r)) * .97 + (lo + hi) / 2 * .03)
		if !clear_at(m, .5) do continue
		y := ground(m.x, m.y)
		if rnd(r) < .35 do plant({m.x, y - .1, m.y}, rr(r, 3.2, 5.2), rnd(r) < .3 ? 1 : 0, r)
		else do plant({m.x, y - .1, m.y}, rr(r, 1.0, 1.9), 2, r)
	}
	if rnd(r) < .6 { // outdoor unit against the wall
		q := W(ax, ay, {math.lerp(lo.x, hi.x, rr(r, .2, .8)), lo.y - .32})
		y := ground(q.x, q.y)
		if clear_at(q, -.2) { b := cb({q.x, 0, q.y}); pen(b, .Plain, {.86, .85, .81}, .5); m := b.xf; b.xf = frame_mat({q.x, y, q.y}, {ay.x, 0, ay.y}, {0, 1, 0}); box(b, {0, .38, 0}, {.4, .30, .15}); pen(b, .Plain, {.2, .2, .21}, .6); tube(b, {-.1, .38, -.151}, {-.1, .38, -.16}, .22, .22, 12); b.xf = m }
	}
}

buildings_build :: proc() {
	tris := make([dynamic][3]int)
	defer delete(tris)
	dressed := 0
	for &bd, bi in world.bld {
		r := Rng{bd.seed * 2654435761 | 1}
		rnd(&r); rnd(&r)
		c: vec2
		for p in bd.pts do c += p
		c /= f32(len(bd.pts))
		b := cb({c.x, 0, c.y}, .Far)
		n := len(bd.pts)
		// oriented bounding rectangle along the longest edge
		best: f32
		ax := vec2{1, 0}
		per, area: f32
		road, cl: f32 = 8, 8
		for i in 0 ..< n {
			p, q := bd.pts[i], bd.pts[(i + 1) % n]
			l := linalg.length(q - p)
			per += l
			area += (p.x * q.y - q.x * p.y) / 2
			if l > best { best = l; ax = (q - p) / l }
			e, k := road_sample((p.x + q.x) / 2, (p.y + q.y) / 2)
			road, cl = min(road, e), min(cl, k)
		}
		ay := vec2{-ax.y, ax.x}
		lo, hi := vec2{1e9, 1e9}, vec2{-1e9, -1e9}
		for p in bd.pts { q := vec2{linalg.dot(p, ax), linalg.dot(p, ay)}; lo = linalg.min(lo, q); hi = linalg.max(hi, q) }
		sz := hi - lo
		boxy := abs(area) > 0.80 * sz.x * sz.y
		kind := bd.kind
		if kind == 0 && cl < 7.2 && rnd(&r) < 0.55 do kind = 2
		base := (bd.y0 + bd.y1) / 2
		h := max(bd.h, 2.8)
		floors := u8(clamp(math.round(h / 3.0), 1, 60))
		if kind != 3 do h = f32(floors) * 3.0 + (kind == 1 ? 0.9 : 0.25)
		wall := WALLS[int(rnd(&r) * f32(len(WALLS)))]
		if kind == 1 do wall = linalg.lerp(wall, vec3{.88, .87, .84}, 0.6)
		if kind == 3 do wall = {.80, .74, .64}
		pen(b, kind == 1 ? .Apartment : kind == 2 ? .Shop : .House, wall, rnd(&r), kind == 3 ? 0 : floors)
		reach := max(sz.x, sz.y) / 2
		detailed := line_dist(c) - reach < FACADE_DIST
		if detailed {
			facade_build(bi, &bd, wall, kind, int(floors), base, h, area, proc(p: vec2) -> f32 { e, _ := road_sample(p.x, p.y); return e })
			dressed += 1
		} else {
			foot := bd.y0 - 1.2
			for i in 0 ..< n {
				p, q := bd.pts[i], bd.pts[(i + 1) % n]
				l := linalg.length(q - p)
				quad(b, {p.x, foot, p.y}, {q.x, foot, q.y}, {q.x, base + h, q.y}, {p.x, base + h, p.y}, {0, foot - base}, {l, h})
			}
		}
		at2 :: proc(ax, ay: vec2, u, v, y: f32) -> vec3 { p := ax * u + ay * v; return {p.x, y, p.y} }
		pitched := boxy && (kind == 3 || (floors <= 3 && kind != 1 && min(sz.x, sz.y) < 14 && rnd(&r) < 0.88))
		if pitched {
			u0, u1, v0, v1 := lo.x, hi.x, lo.y, hi.y
			X, Y := ax, ay
			if sz.y > sz.x { X, Y = ay, ax; u0, u1, v0, v1 = lo.y, hi.y, lo.x, hi.x }
			o: f32 = kind == 3 ? 1.3 : 0.5
			half := (v1 - v0) / 2
			rise := (half + o) * (kind == 3 ? 0.72 : rr(&r, 0.36, 0.55))
			eave := base + h - o * 0.4
			mid := (v0 + v1) / 2
			hip := kind == 3 || rnd(&r) < 0.45
			ins := hip ? min(half + o, (u1 - u0) / 2 + o - 0.3) * (kind == 3 ? 0.7 : 1) : 0
			col := kind == 3 ? vec3{.33, .36, .36} : ROOFS[int(rnd(&r) * f32(len(ROOFS)))]
			pen(b, .Tile, col, 0.5)
			a, bb, cc, d := at2(X, Y, u0 - o, v0 - o, eave), at2(X, Y, u1 + o, v0 - o, eave), at2(X, Y, u1 + o, v1 + o, eave), at2(X, Y, u0 - o, v1 + o, eave)
			r0, r1 := at2(X, Y, u0 - o + ins, mid, eave + rise), at2(X, Y, u1 + o - ins, mid, eave + rise)
			L := u1 - u0 + 2 * o
			quad_n(b, {a, bb, r1, r0}, normal_of(a, r1, bb), {{0, 0}, {L, 0}, {L - ins, half + o}, {ins, half + o}})
			quad_n(b, {cc, d, r0, r1}, normal_of(cc, r0, d), {{0, 0}, {L, 0}, {L - ins, half + o}, {ins, half + o}})
			if hip {
				for e in 0 ..< 2 {
					p0, p1, t := d, a, r0
					if e == 1 do p0, p1, t = bb, cc, r1
					nn := normal_of(p0, t, p1)
					i0, i1, i2 := vert(b, p0, nn, {0, 0}), vert(b, p1, nn, {2 * (half + o), 0}), vert(b, t, nn, {half + o, half + o})
					tri(b, i0, i1, i2)
				}
			} else {
				pen(b, detailed ? .Wall : .Plain, wall * 0.95, detailed ? .5 : 0.8, detailed ? u8(Cladding.Stucco) : 0)
				for e in 0 ..< 2 {
					u := e == 0 ? u0 : u1
					p0, p1, t := at2(X, Y, u, v0, base + h - 0.3), at2(X, Y, u, v1, base + h - 0.3), at2(X, Y, u, mid, base + h + (rise - o * 0.4) * 0.97)
					nn := normal_of(p0, p1, t)
					tri(b, vert(b, p0, nn), vert(b, p1, nn), vert(b, t, nn))
				}
			}
			if detailed do roof_dress(&r, cb({c.x, 0, c.y}, .Near), b, a, bb, cc, d, r0, r1, wall, kind == 3)
			pen(b, .Plain, col * 0.75, 0.6) // eaves and ridge
			box_line(b, a, bb, 0.10); box_line(b, cc, d, 0.10); box_line(b, r0, r1, 0.16)
			if hip { box_line(b, a, r0, 0.09); box_line(b, d, r0, 0.09); box_line(b, bb, r1, 0.09); box_line(b, cc, r1, 0.09) } else { box_line(b, a, r0, 0.07); box_line(b, d, r0, 0.07); box_line(b, bb, r1, 0.07); box_line(b, cc, r1, 0.07) }
		} else {
			clear(&tris)
			ear_clip(bd.pts, &tris)
			pen(b, .Sheet, linalg.lerp(wall, vec3{.55, .56, .55}, 0.75), 0)
			o := u32(len(b.v))
			for p in bd.pts do vert(b, {p.x, base + h - (kind == 1 ? 0.7 : 0.15), p.y}, {0, 1, 0}, p)
			for t in tris do tri(b, o + u32(t[0]), o + u32(t[1]), o + u32(t[2]))
			if abs(area) > 60 {
				m := (lo + hi) / 2
				p := at2(ax, ay, m.x + rr(&r, -.2, .2) * sz.x, m.y + rr(&r, -.2, .2) * sz.y, base + h)
				if boxy {
					pen(b, .Plain, wall * 0.9, 0.8)
					if kind == 1 && floors > 3 { box(b, p + {0, 0.9, 0}, {1.6, 1.4, 1.6}, false); pen(b, .Metal, {.8, .8, .8}, .4); tube(b, p + {2.6, 0, 0}, p + {2.6, 1.9, 0}, .8, .8, 10) } else { pen(b, .Metal, {.75, .75, .74}, 0.6); box(b, p + {0, .3, 0}, {.5, .45, .3}, false) }
				}
			}
		}
		if kind == 0 && boxy && line_dist(c) < 230 do garden(&r, ax, ay, lo, hi, wall)
		d, _, tok := near_track(c.x, c.y)
		if kind == 2 && (cl < 7.5 || (tok && d < 16)) && road < 3 { // projecting shop sign on the street corner
			bi, bdist := 0, f32(99)
			for p, i in bd.pts { e, _ := road_sample(p.x, p.y); if e < bdist { bdist = e; bi = i } }
			p := bd.pts[bi]
			dir := linalg.normalize(p - c)
			nb := cb({p.x, 0, p.y})
			q := vec3{p.x + dir.x * 0.35, base + 4.0, p.y + dir.y * 0.35}
			if td, _, ok := near_track(q.x, q.z); !ok || td > 2.6 do sign_board(nb, fmt.tprintf("shop%d", int(rnd(&r) * f32(len(SHOPS)))), q, {-dir.y, 0, dir.x}, 0.55, 1.75, 0.9)
		}
	}
	fmt.printfln("facades: %d of %d buildings modelled", dressed, len(world.bld))
}
box_line :: proc(b: ^Builder, p, q: vec3, r: f32) {
	d := linalg.normalize0(q - p)
	s, t := basis(d)
	s *= r; t *= r
	quad(b, p - s + t, q - s + t, q + s + t, p + s + t)
	quad(b, p - s - t, q - s - t, q - s + t, p - s + t)
	quad(b, p + s + t, q + s + t, q + s - t, p + s - t)
}

// Crowns are sprays of leaf cards over a dark core; the core alone casts the shadow.
@(private = "file")
crown :: proc(b: ^Builder, r: ^Rng, c, rad: vec3, n: int, size: f32, mid: vec3, needle := false) {
	pen(b, .Foliage, .35, 0, 0, false, .55)
	sphere(b, c, rad * .74, 7, 5, true)
	for i in 0 ..< n {
		y := 1 - 2 * (f32(i) + .5) / f32(n)
		a := f32(i) * 2.39996 + rnd(r) * .7
		q := math.sqrt(max(1 - y * y, 0))
		d := vec3{math.cos(a) * q, y, math.sin(a) * q}
		p := c + d * rad * rr(r, .70, 1.0)
		up := linalg.normalize(d + vec3{rr(r, -.8, .8), rr(r, -.5, .9), rr(r, -.8, .8)})
		u := linalg.normalize(linalg.cross(up, abs(up.y) > .9 ? vec3{1, 0, 0} : vec3{0, 1, 0}))
		v := linalg.cross(up, u)
		s := size * rr(r, .8, 1.25)
		h := clamp((d.y * .5 + .5) * .7 + p.y * .35, 0, 1)
		pen(b, .Foliage, h, 0, 1, needle, .75 + .25 * h)
		nn := linalg.normalize((p - mid) + vec3{0, .10, 0})
		o := vec2{math.floor(rnd(r) * 30), math.floor(rnd(r) * 30)}
		e: f32 = .002
		i0 := vert(b, p - u * s - v * s, nn, o + e); i1 := vert(b, p + u * s - v * s, nn, o + {1 - e, e})
		i2 := vert(b, p + u * s + v * s, nn, o + 1 - e); i3 := vert(b, p - u * s + v * s, nn, o + {e, 1 - e})
		tri(b, i0, i1, i2); tri(b, i0, i2, i3)
	}
}
tree_meshes :: proc(b: ^Builder) -> (out: [3][5]Mesh) { // kind, lod (2 = near shadow caster, 3 = far crowns and their shadows, 4 = farther)
	for kind in 0 ..< 3 do for lod in 0 ..< 3 {
		m0 := u32(len(b.i))
		r := Rng{u32(77 + kind * 13)}
		b.xf = 1
		k := [3]f32{1, .32, 0}[0]
		if lod == 1 do k = .34
		if lod == 2 do k = 0
		big: f32 = lod == 1 ? 1.65 : 1
		lean := vec3{kind == 1 ? 0.10 : 0.02, 0.62, 0.03}
		if kind < 2 {
			pen(b, .Wood, kind == 0 ? vec3{.36, .30, .25} : vec3{.40, .29, .22}, 0.8)
			tube(b, {0, -0.06, 0}, lean, 0.028, 0.013, lod == 0 ? 7 : 4, false)
			if lod == 0 do for i in 0 ..< 6 { a := f32(i) * 1.3; tube(b, {lean.x * .6, .30 + f32(i) * .05, 0.02}, {math.cos(a) * .25, .52 + f32(i) * .06, math.sin(a) * .25}, .010, .004, 5, false) }
		}
		if kind == 0 {
			crown(b, &r, {0, .70, 0}, {.27, .25, .27}, int(46 * k), .105 * big, {0, .55, 0})
			for i in 0 ..< 6 { a := f32(i) * 1.05 + rnd(&r) * .5; q := rr(&r, .14, .19); crown(b, &r, {math.cos(a) * .25, .48 + rnd(&r) * .26, math.sin(a) * .25}, {q, q * .85, q}, int(24 * k), .095 * big, {0, .50, 0}) }
		} else if kind == 1 { // black pine: flat pads
			for i in 0 ..< 7 { a := f32(i) * 2.1; q := f32(i) / 7; crown(b, &r, {.08 + math.cos(a) * .25 * (1 - q), .46 + q * .5, math.sin(a) * .25 * (1 - q)}, {.21 - q * .07, .055, .19 - q * .06}, int(26 * k), .080 * big, {.06, .40 + q * .42, 0}, true) }
		} else {
			crown(b, &r, {0, .34, 0}, {.42, .40, .42}, int(54 * k), .150 * big, {0, .1, 0})
			for i in 0 ..< 3 { a := f32(i) * 2.1; crown(b, &r, {math.cos(a) * .3, .24, math.sin(a) * .3}, vec3(.26), int(18 * k), .14 * big, {0, .05, 0}) }
		}
		out[kind][lod] = {solid = {m0, u32(len(b.i)) - m0}, r = 1.2}
	}
	for lod in 3 ..= 4 do for kind in 0 ..< 3 { // two overlapping lumps
		m0 := u32(len(b.i))
		pen(b, .Foliage, .55, 0, 0, false, .8)
		q := [3][2][2]vec3{{{{.05, .64, .03}, {.36, .30, .33}}, {{-.10, .50, -.08}, {.27, .22, .30}}}, {{{.08, .60, .02}, {.31, .12, .29}}, {{.12, .80, 0}, {.20, .10, .19}}}, {{{0, .34, 0}, {.44, .38, .42}}, {{.18, .24, .10}, {.32, .26, .34}}}}
		for e in q[kind] do sphere(b, e[0], e[1], lod == 3 ? 6 : 4, lod == 3 ? 3 : 2, true)
		out[kind][lod] = {solid = {m0, u32(len(b.i)) - m0}, r = 1.2}
	}
	return
}

trees_build :: proc() {
	r := Rng{991}
	for t in world.trees {
		if d, tr, ok := near_track(t.x, t.y); ok && d < 7 && path_ref(tr.path).kind[tr.i] != .Tunnel && d < 2.8 + t.z * 0.36 do continue
		y := ground(t.x, t.y)
		if y < 1.2 do continue
		pine := t.y > 700 && rnd(&r) < 0.4
		if t.z < 3 do plant({t.x, y - 0.1, t.y}, t.z * 0.8, 2, &r)
		else do plant({t.x, y - 0.2, t.y}, t.z * 1.15, pine ? 1 : 0, &r)
	}
}

poles: map[[2]i32][dynamic]vec2 // by 32 m cells, to keep them apart
pole_near :: proc(p: vec2, r: f32) -> bool {
	k := [2]i32{i32(math.floor(p.x / 32)), i32(math.floor(p.y / 32))}
	for j in k.y - 1 ..= k.y + 1 do for i in k.x - 1 ..= k.x + 1 do for q in poles[{i, j}] do if linalg.length(q - p) < r do return true
	return false
}
utility_pole :: proc(p, along: vec3, tall: f32, transformer: bool) {
	{ k := [2]i32{i32(math.floor(p.x / 32)), i32(math.floor(p.z / 32))}; if k not_in poles do poles[k] = make([dynamic]vec2); append(&poles[k], p.xz) }
	b := cb(p)
	pen(b, .Concrete, {.72, .71, .68}, 0.8)
	tube(b, p - {0, 0.5, 0}, p + {0, tall, 0}, 0.17, 0.11, 8)
	s := right_of(along)
	pen(b, .Metal, {.55, .56, .56}, 0.6)
	for y in ([]f32{tall - 0.35, tall - 1.35}) do box_line(b, p + s * -0.95 + {0, y, 0}, p + s * 0.95 + {0, y, 0}, 0.045)
	pen(b, .Plain, {.80, .80, .78}, 0.3)
	for x in ([]f32{-.85, -.3, .85}) do tube(b, p + s * x + {0, tall - .3, 0}, p + s * x + {0, tall - .08, 0}, .05, .035, 6)
	if transformer { pen(b, .Plain, {.62, .64, .64}, 0.5); tube(b, p + s * .42 + {0, tall - 2.9, 0}, p + s * .42 + {0, tall - 2.0, 0}, .27, .27, 10) }
	pen(b, .Plain, {.88, .74, .12}, 0.7)
	tube(b, p + {0, .35, 0}, p + {0, 1.7, 0}, .178, .175, 8, false)
}

streets_build :: proc() {
	r := Rng{4242}
	for &o in world.roads {
		acc: f32 = 8
		prev: vec3
		have := false
		n := 0
		tall := rr(&r, 9.5, 11)
		if o.bridge { bridge_deck(&o); continue }
		if o.class == 0 do continue // Route 134 has buried lines and keeps its sea view
		for i in 0 ..< len(o.pts) - 1 {
			a, b := o.pts[i], o.pts[i + 1]
			l := linalg.length(b - a)
			d := (b - a) / max(l, 0.01)
			for acc < l {
				q := a + d * acc + vec2{-d.y, d.x} * (o.w / 2 + 0.45)
				acc += 31
				td, _, ok := near_track(q.x, q.y)
				if (ok && td < 3.4) || dem(q.x, q.y) < 1 { have = false; continue }
				p := vec3{q.x, ground(q.x, q.y), q.y}
				al := vec3{d.x, 0, d.y}
				utility_pole(p, al, tall, n % 3 == 1)
				{ // street lamp
					bl := cb(p)
					s := right_of(al)
					pen(bl, .Metal, {.6, .6, .6}, .5); box_line(bl, p + {0, 5.2, 0}, p - s * 1.3 + {0, 5.6, 0}, .03)
					pen(bl, .Light, {1, .93, .78}, .55); box(bl, p - s * 1.35 + {0, 5.55, 0}, {.12, .05, .3})
					append(&lamps, Lamp{p - s * 1.35 + {0, 5.4, 0}, {1, .86, .62}, 15, false})
				}
				n += 1
				if have {
					s0 := right_of(linalg.normalize(p - prev))
					for x in ([]f32{-.85, -.3, .85}) do span(prev + s0 * x + {0, tall - .08, 0}, p + s0 * x + {0, tall - .08, 0}, .5)
					for x in ([]f32{-.6, .5}) do span(prev + s0 * x + {0, tall - 1.3, 0}, p + s0 * x + {0, tall - 1.3, 0}, .45, .011)
					span(prev + {0, tall - 3.2, 0}, p + {0, tall - 3.2, 0}, .55, .022)
					span(prev + {0, tall - 3.7, 0}, p + {0, tall - 3.7, 0}, .6, .016)
				}
				prev = p
				have = true
			}
			acc -= l
		}
	}
}
// Side streets are only known as a distance map. Poles go up along their edges, a good span apart, and are
// wired to their neighbours down the same street.
lanes_build :: proc() {
	r := Rng{777}
	w := &world
	Post :: struct { p, along: vec3, tall: f32 }
	posts: [dynamic]Post
	defer delete(posts)
	for j in 2 ..< w.rh - 2 do for i in 2 ..< w.rw - 2 {
		e := (f32(w.road[(j * w.rw + i) * 2]) - 128) / 16
		if e < .30 || e > .95 do continue
		q := vec2{w.x0 + (f32(i) + .5) * w.rcell, w.z0 + (f32(j) + .5) * w.rcell}
		if pole_near(q, 27) do continue
		if line_dist(q) > 240 do continue
		gx0, _ := road_sample(q.x - 2, q.y); gx1, _ := road_sample(q.x + 2, q.y); gz0, _ := road_sample(q.x, q.y - 2); gz1, _ := road_sample(q.x, q.y + 2)
		g := vec2{gx1 - gx0, gz1 - gz0}
		if linalg.length(g) < 1.5 do continue // a corner or a stub
		g = linalg.normalize(g)
		if in_building(q) || dem(q.x, q.y) < 1.5 do continue
		if d, _, ok := near_track(q.x, q.y); ok && d < 5 do continue
		p := vec3{q.x, ground(q.x, q.y), q.y}
		al := vec3{-g.y, 0, g.x}
		tall := rr(&r, 8.6, 9.8)
		utility_pole(p, al, tall, rnd(&r) < .3)
		out := vec3{-g.x, 0, -g.y}
		b := cb(p)
		pen(b, .Metal, {.6, .6, .6}, .5); box_line(b, p + {0, 4.7, 0}, p + out * .9 + {0, 5.0, 0}, .025)
		pen(b, .Light, {.92, .96, 1}, .6); box(b, p + out * 1.0 + {0, 4.95, 0}, {.10, .04, .10})
		append(&lamps, Lamp{p + out * 1.0 + {0, 4.8, 0}, {.96, .93, .84}, 13, false})
		append(&posts, Post{p, al, tall})
	}
	for a, i in posts do for sg in ([]f32{-1, 1}) { // the next pole along the street, each way
		best, bj := f32(46), -1
		for b, j in posts {
			if j == i || abs(b.p.x - a.p.x) > 46 || abs(b.p.z - a.p.z) > 46 do continue
			d := b.p - a.p; l := linalg.length(d)
			if l < best && linalg.dot(d / l, a.along) * sg > .86 { best = l; bj = j }
		}
		if bj <= i do continue
		b := posts[bj]
		s0, s1 := right_of(a.along), right_of(b.along)
		if linalg.dot(s0, s1) < 0 do s1 = -s1
		if m, _ := road_sample((a.p.x + b.p.x) / 2, (a.p.z + b.p.z) / 2); m > 2.5 do continue
		for x in ([]f32{-.85, -.3, .85}) do span(a.p + s0 * x + {0, a.tall - .08, 0}, b.p + s1 * x + {0, b.tall - .08, 0}, .5, .008, 5)
		span(a.p + {0, a.tall - 2.6, 0}, b.p + {0, b.tall - 2.6, 0}, .6, .020, 5); span(a.p + {0, a.tall - 3.1, 0}, b.p + {0, b.tall - 3.1, 0}, .7, .015, 5)
	}
	fmt.printfln("lanes: %d poles", len(posts))
}
bridge_deck :: proc(o: ^Road) {
	n := len(o.pts)
	y0, y1 := dem(o.pts[0].x, o.pts[0].y), dem(o.pts[n - 1].x, o.pts[n - 1].y)
	tot: f32
	for i in 0 ..< n - 1 do tot += linalg.length(o.pts[i + 1] - o.pts[i])
	s: f32
	Y :: proc(y0, y1, t, tot: f32) -> f32 { return math.lerp(max(y0, 2.5), max(y1, 2.5), t) + 0.25 + 4 * t * (1 - t) * min(tot * 0.012, 2.5) }
	for i in 0 ..< n - 1 {
		a, b := o.pts[i], o.pts[i + 1]
		l := linalg.length(b - a)
		if l < 0.1 do continue
		k := max(int(l / 14), 1)
		for j in 0 ..< k {
			t0, t1 := (s + l * f32(j) / f32(k)) / tot, (s + l * f32(j + 1) / f32(k)) / tot
			p, q := linalg.lerp(a, b, f32(j) / f32(k)), linalg.lerp(a, b, f32(j + 1) / f32(k))
			d := (b - a) / l
			e := vec3{-d.y, 0, d.x} * (o.w / 2 + 0.6)
			P, Q := vec3{p.x, Y(y0, y1, t0, tot), p.y}, vec3{q.x, Y(y0, y1, t1, tot), q.y}
			m := cb(P, .Far)
			pen(m, .Asphalt, {.36, .36, .37}, .85); quad(m, P - e, Q - e, Q + e, P + e)
			pen(m, .Concrete, {.74, .73, .70}, .8)
			for sg in ([]f32{-1, 1}) {
				quad(m, P + e * sg - {0, 1, 0}, Q + e * sg - {0, 1, 0}, Q + e * sg + {0, .9, 0}, P + e * sg + {0, .9, 0})
			}
			quad(m, P - e - {0, 1, 0}, Q - e - {0, 1, 0}, Q + e - {0, 1, 0}, P + e - {0, 1, 0})
			g := dem(p.x, p.y)
			if j % 2 == 0 && P.y - g > 2.5 do tube(m, {p.x, g - 2, p.y}, P - {0, 1, 0}, .8, .8, 10, false)
		}
		s += l
	}
}

Lamp :: struct { pos, col: vec3, r: f32, always: bool }
lamps: [dynamic]Lamp

landmarks_build :: proc() {
	// Enoshima Sea Candle (59.8 m lighthouse tower on the island's summit)
	{
		x, z: f32 = -3475, 1861
		y := dem(x, z)
		b := cb({x, 0, z}, .Far)
		pen(b, .Metal, {.86, .88, .90}, .5)
		tube(b, {x, y, z}, {x, y + 44, z}, 1.6, 1.6, 14)
		H :: 40
		for i in 0 ..< 16 {
			a0, a1 := f32(i) / 16 * math.TAU, f32(i + 3) / 16 * math.TAU
			rod(b, {x + math.cos(a0) * 3.4, y, z + math.sin(a0) * 3.4}, {x + math.cos(a1) * 7.6, y + H, z + math.sin(a1) * 7.6}, .16, 5)
			rod(b, {x + math.cos(a0) * 3.4, y, z + math.sin(a0) * 3.4}, {x + math.cos(a0 - .9) * 7.6, y + H, z + math.sin(a0 - .9) * 7.6}, .16, 5)
		}
		for k in 1 ..< 6 { t := f32(k) / 6; R := math.lerp(f32(3.4), f32(7.6), t); for i in 0 ..< 16 { a0, a1 := f32(i) / 16 * math.TAU, f32(i + 1) / 16 * math.TAU; rod(b, {x + math.cos(a0) * R, y + H * t, z + math.sin(a0) * R}, {x + math.cos(a1) * R, y + H * t, z + math.sin(a1) * R}, .10, 4) } }
		pen(b, .Plain, {.90, .92, .94}, .4)
		tube(b, {x, y + H, z}, {x, y + H + 1, z}, 7.8, 8.4, 24); tube(b, {x, y + H + 4, z}, {x, y + H + 5, z}, 8.4, 6, 24)
		pen(b, .Light, {.70, .88, 1}, .10); tube(b, {x, y + H + 1, z}, {x, y + H + 4, z}, 7.4, 7.9, 24, false)
		pen(b, .Plain, {.90, .92, .94}, .4); tube(b, {x, y + H + 5, z}, {x, y + H + 12, z}, 2.2, 1.8, 14)
		pen(b, .Light, {1, .95, .8}, 1); tube(b, {x, y + H + 12, z}, {x, y + H + 14.5, z}, 1.3, 1.3, 12)
		pen(b, .Metal, {.8, .8, .8}, .4); tube(b, {x, y + H + 14.5, z}, {x, y + H + 20, z}, 1.4, .05, 10)
	}
	for t in world.torii {
		y := ground(t.x, t.y)
		if y < 0.5 do continue
		if d, _, ok := near_track(t.x, t.y); ok && d < 4 do continue
		b := cb({t.x, 0, t.y}, .Far)
		h := hash1(int(t.x * 10))
		pen(b, .Plain, h < .5 ? vec3{.80, .24, .14} : vec3{.62, .61, .58}, .6)
		b.xf = translate({t.x, y, t.y}) * rot_y(h * 3)
		for s in ([]f32{-1.6, 1.6}) do tube(b, {s, -.3, 0}, {s * .92, 4, 0}, .19, .16, 10)
		box(b, {0, 3.2, 0}, {1.9, .13, .10}); box(b, {0, 4.1, 0}, {2.3, .16, .19}); box(b, {0, 4.32, 0}, {2.55, .09, .25}); box(b, {0, 3.62, 0}, {.12, .3, .08})
		b.xf = 1
	}
	// yachts off Shichirigahama
	for i in 0 ..< 26 {
		p := vec3{-1500 + hash1(i * 3) * 4200, 0, 1550 + hash1(i * 3 + 1) * 1100}
		if dem(p.x, p.z) > -4 do continue
		b := cb(p, .Far)
		b.xf = translate(p) * rot_y(hash1(i * 3 + 2) * 6.28)
		pen(b, .Plain, {.94, .94, .95}, .3)
		quad(b, {-.9, -.2, -3}, {.9, -.2, -3}, {.9, .8, -3}, {-.9, .8, -3})
		quad(b, {-.9, -.2, -3}, {0, -.2, 4}, {0, 1, 4}, {-.9, .8, -3}); quad(b, {.9, -.2, -3}, {0, -.2, 4}, {0, 1, 4}, {.9, .8, -3}); quad(b, {-.9, .75, -3}, {.9, .75, -3}, {0, .95, 4}, {0, .95, 4})
		rod(b, {0, .8, .6}, {0, 10, .6}, .06)
		i0, i1, i2 := vert(b, {0, 1.6, .5}, {1, 0, 0}), vert(b, {.5, 1.6, -3.2}, {1, 0, 0}), vert(b, {0, 9.8, .5}, {1, 0, 0})
		tri(b, i0, i1, i2)
		i0, i1, i2 = vert(b, {0, 1.2, .8}, {1, 0, 0}), vert(b, {.3, 1.2, 3.8}, {1, 0, 0}), vert(b, {0, 8.6, .8}, {1, 0, 0})
		tri(b, i0, i1, i2)
		b.xf = 1
	}
}
