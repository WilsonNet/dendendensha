// Modelling tools for close-up work: turned profiles, bent pipes, rounded boxes, curved skins with cut-outs, baked occlusion.
package forge

import "core:math"
import "core:math/linalg"
import "core:sync"
import "core:thread"

// Surface of revolution about `axis` through `o`; prof holds (radius, height). Each segment is flat-shaded
// along its length unless `soft`, so turned edges stay crisp.
lathe :: proc(b: ^Builder, o, axis: vec3, prof: []vec2, n := 24, soft := false) {
	d := linalg.normalize(axis)
	s, t := basis(d)
	for i in 0 ..< len(prof) - 1 {
		p, q := prof[i], prof[i + 1]
		nn :: proc(p, q: vec2) -> vec2 { return linalg.normalize0(vec2{q.y - p.y, p.x - q.x}) }
		m0 := nn(p, q)
		m1 := m0
		if soft {
			if i > 0 do m0 = linalg.normalize0(m0 + nn(prof[i - 1], p))
			if i < len(prof) - 2 do m1 = linalg.normalize0(m1 + nn(q, prof[i + 2]))
		}
		base := u32(len(b.v))
		for k in 0 ..= n {
			a := f32(k) / f32(n) * math.TAU
			e := s * math.cos(a) + t * math.sin(a)
			vert(b, o + e * p.x + d * p.y, e * m0.x + d * m0.y, {a * max(p.x, q.x), p.y})
			vert(b, o + e * q.x + d * q.y, e * m1.x + d * m1.y, {a * max(p.x, q.x), q.y})
		}
		for k in 0 ..< u32(n) { j := base + k * 2; if p.x > 1e-5 do tri(b, j, j + 2, j + 1); if q.x > 1e-5 do tri(b, j + 1, j + 2, j + 3) }
	}
}

// Smooth pipe through points.
pipe :: proc(b: ^Builder, pts: []vec3, r: f32, n := 8, closed := false) {
	c := len(pts)
	if c < 2 do return
	base := u32(len(b.v))
	s: vec3
	m := closed ? c + 1 : c
	run: f32
	for i in 0 ..< m {
		p := pts[i % c]
		a := closed ? pts[(i + c - 1) % c] : pts[max(i - 1, 0)]
		z := closed ? pts[(i + 1) % c] : pts[min(i + 1, c - 1)]
		d := linalg.normalize0(z - a)
		if i == 0 do s, _ = basis(d); else { s = linalg.normalize0(s - d * linalg.dot(s, d)); run += linalg.length(p - pts[(i - 1) % c]) }
		t := linalg.cross(d, s)
		for k in 0 ..= n { w := f32(k) / f32(n) * math.TAU; e := s * math.cos(w) + t * math.sin(w); vert(b, p + e * r, e, {w * r, run}) }
	}
	w := u32(n + 1)
	for i in 0 ..< u32(m - 1) do for k in 0 ..< u32(n) { j := base + i * w + k; tri(b, j, j + 1, j + w + 1); tri(b, j, j + w + 1, j + w) }
}
// Quadratic bend from p to q pulled towards c.
bend :: proc(b: ^Builder, p, c, q: vec3, r: f32, n := 6, seg := 10) {
	pts: [24]vec3
	for i in 0 ..= seg { t := f32(i) / f32(seg); pts[i] = p * (1 - t) * (1 - t) + c * 2 * t * (1 - t) + q * t * t }
	pipe(b, pts[:seg + 1], r, n)
}
coil :: proc(b: ^Builder, p, q: vec3, R, r: f32, turns: f32, n := 5) {
	d := linalg.normalize(q - p)
	s, t := basis(d)
	m := int(turns * 12)
	pts := make([]vec3, m + 1, context.temp_allocator)
	for i in 0 ..= m { u := f32(i) / f32(m); a := u * turns * math.TAU; pts[i] = linalg.lerp(p, q, u) + (s * math.cos(a) + t * math.sin(a)) * R }
	pipe(b, pts, r, n)
}

// Box with rolled edges: the bevel is what catches the light.
rbox :: proc(b: ^Builder, c, h: vec3, r: f32 = .008) {
	r := min(r, min(h.x, h.y, h.z) * .95)
	ix: [8][3]u32
	for k in 0 ..< 8 {
		s := vec3{k & 1 == 0 ? -1 : 1, k & 2 == 0 ? -1 : 1, k & 4 == 0 ? -1 : 1}
		q := c + s * (h - r)
		for a in 0 ..< 3 {
			n: vec3
			n[a] = s[a]
			p := q + n * r
			ix[k][a] = vert(b, p, n, a == 0 ? {p.z, p.y} : a == 1 ? {p.x, p.z} : {p.x, p.y})
		}
	}
	qd :: proc(b: ^Builder, a, c, d, e: u32) { tri(b, a, c, d); tri(b, a, d, e) }
	for a in 0 ..< 3 {
		u, v := uint((a + 1) % 3), uint((a + 2) % 3)
		for s in 0 ..< 2 { k := s << uint(a); qd(b, ix[k][a], ix[k | 1 << u][a], ix[k | 1 << u | 1 << v][a], ix[k | 1 << v][a]) } // faces
		for s in 0 ..< 2 do for t in 0 ..< 2 { k := s << u | t << v; o := k | 1 << uint(a); qd(b, ix[k][u], ix[o][u], ix[o][v], ix[k][v]) } // edges along a
	}
	for k in 0 ..< 8 do tri(b, ix[k][0], ix[k][1], ix[k][2])
}
rbox2 :: proc(b: ^Builder, p, q: vec3, r: f32 = .008) { lo, hi := linalg.min(p, q), linalg.max(p, q); rbox(b, (lo + hi) / 2, (hi - lo) / 2, r) }

// Slotted screw or bolt head standing on a surface.
screw :: proc(b: ^Builder, p, n: vec3, r: f32 = .006, hex := false) {
	om, oc := b.mat, b.col
	pen(b, .Brushed, {.66, .65, .62}, .25)
	lathe(b, p, n, {{r * 1.25, 0}, {r * 1.2, r * .15}, {r, r * .2}, {r * .92, r * .6}, {0, r * .7}}, hex ? 6 : 14)
	if !hex { s, _ := basis(linalg.normalize(n)); pen(b, .Plain, {.03, .03, .03}, .9); tube(b, p - s * r * .8 + n * r * .68, p + s * r * .8 + n * r * .68, r * .14, r * .14, 4, false) }
	b.mat, b.col = om, oc
}

// Body through a stack of level rounded sections, smooth all over. `square` 2 = ellipse, more = boxier.
Section :: struct { c: vec3, r: vec2 }
loft :: proc(b: ^Builder, secs: []Section, n := 14, square: f32 = 2.2) {
	m := len(secs)
	P := make([]vec3, m * n, context.temp_allocator)
	for q, j in secs do for i in 0 ..< n {
		a := f32(i) / f32(n) * math.TAU
		c, s := math.cos(a), math.sin(a)
		P[j * n + i] = q.c + vec3{math.sign(c) * math.pow(abs(c), 2 / square) * q.r.x, 0, math.sign(s) * math.pow(abs(s), 2 / square) * q.r.y}
	}
	hull(b, P, m, n)
}
// Closed skin over `rows` rings of `cols` points, each ring running around a vertical axis; smooth normals face away from it.
hull :: proc(b: ^Builder, P: []vec3, rows, cols: int) {
	base := u32(len(b.v))
	top, bot: vec3
	for i in 0 ..< cols { top += P[i] / f32(cols); bot += P[(rows - 1) * cols + i] / f32(cols) }
	for j in 0 ..< rows {
		c: vec3
		for i in 0 ..< cols do c += P[j * cols + i] / f32(cols)
		for i in 0 ..< cols {
			p := P[j * cols + i]
			du := P[j * cols + (i + 1) % cols] - P[j * cols + (i + cols - 1) % cols]
			dv := P[min(j + 1, rows - 1) * cols + i] - P[max(j - 1, 0) * cols + i]
			nn := linalg.normalize0(linalg.cross(dv, du))
			if nn == 0 do nn = {0, math.sign(p.y - (top.y + bot.y) / 2), 0}
			o := p - c
			if linalg.length(o) < .004 do o = p - (top + bot) / 2
			if linalg.dot(nn, o) < 0 do nn = -nn
			vert(b, p, nn)
		}
	}
	for j in 0 ..< u32(rows - 1) do for i in 0 ..< u32(cols) {
		n := u32(cols)
		k, l := base + j * n + i, base + j * n + (i + 1) % n
		tri(b, k, l, l + n); tri(b, k, l + n, k + n)
	}
}

// ---------------------------------------------------------------- curved skins
// A skin is any surface p(u, v) with a normal; `off` lifts the point along the normal. sx, rake and flip are free for the
// surface to use (flip = text on it runs towards +u).
Surface :: #type proc(m: Smap, u, v, off: f32) -> (p, n: vec3)
Smap :: struct { at: Surface, sx, rake: f32, flip: bool }
smap :: proc(m: Smap, u, v, off: f32) -> (p, n: vec3) { return m.at(m, u, v, off) }
RR :: struct { u0, u1, v0, v1, r: f32 }     // rounded cut-out
Band :: struct { v0, v1: f32, c: vec3 }

rr_sdf :: proc(h: RR, p: vec2) -> f32 {
	c, e := vec2{(h.u0 + h.u1) / 2, (h.v0 + h.v1) / 2}, vec2{(h.u1 - h.u0) / 2 - h.r, (h.v1 - h.v0) / 2 - h.r}
	q := vec2{abs(p.x - c.x) - e.x, abs(p.y - c.y) - e.y}
	return linalg.length(linalg.max(q, vec2(0))) + min(max(q.x, q.y), 0) - h.r
}
rr_grow :: proc(h: RR, d: f32) -> RR { return {h.u0 - d, h.u1 + d, h.v0 - d, h.v1 + d, max(h.r + d, .004)} }
rr_path :: proc(h: RR, seg := 6, fine: f32 = .12) -> []vec2 {
	o := make([dynamic]vec2, context.temp_allocator)
	c := [4]vec2{{h.u1 - h.r, h.v1 - h.r}, {h.u0 + h.r, h.v1 - h.r}, {h.u0 + h.r, h.v0 + h.r}, {h.u1 - h.r, h.v0 + h.r}}
	for k in 0 ..< 4 {
		for i in 0 ..= seg { a := (f32(k) + f32(i) / f32(seg)) * math.PI / 2; append(&o, c[k] + vec2{math.cos(a), math.sin(a)} * h.r) }
		a := (f32(k) + 1) * math.PI / 2 // subdivide the straight so it follows a curved skin
		p, q := c[k] + vec2{math.cos(a), math.sin(a)} * h.r, c[(k + 1) % 4] + vec2{math.cos(a), math.sin(a)} * h.r
		n := int(linalg.length(q - p) / fine)
		for i in 1 ..= n do append(&o, linalg.lerp(p, q, f32(i) / f32(n + 1)))
	}
	return o[:]
}
// Skin between u0 and u1, painted in horizontal bands, with exact cut-outs.
skin :: proc(b: ^Builder, m: Smap, u0, u1: f32, bands: []Band, holes: []RR, off: f32, mat: Mat, param: f32, sub: u8 = 0, du: f32 = .07) {
	nc := max(int(math.ceil((u1 - u0) / du)), 1)
	for w in bands {
		pen(b, mat, w.c, param, sub)
		nr := max(int(math.ceil((w.v1 - w.v0) / du)), 1)
		for j in 0 ..< nr do for i in 0 ..< nc {
			a0, a1 := math.lerp(u0, u1, f32(i) / f32(nc)), math.lerp(u0, u1, f32(i + 1) / f32(nc))
			b0, b1 := math.lerp(w.v0, w.v1, f32(j) / f32(nr)), math.lerp(w.v0, w.v1, f32(j + 1) / f32(nr))
			q := [4]vec2{{a0, b0}, {a1, b0}, {a1, b1}, {a0, b1}}
			d: [4]f32 = 9
			in_, out := 0, 0
			for k in 0 ..< 4 { for h in holes do d[k] = min(d[k], rr_sdf(h, q[k])); if d[k] > 1e-5 do out += 1; else do in_ += 1 }
			if out == 0 do continue
			poly: [8]vec2
			n := 0
			for k in 0 ..< 4 {
				l := (k + 1) % 4
				if d[k] > 0 { poly[n] = q[k]; n += 1 }
				if (d[k] > 0) != (d[l] > 0) { poly[n] = linalg.lerp(q[k], q[l], d[k] / (d[k] - d[l])); n += 1 }
			}
			_ = in_
			ix: [8]u32
			for k in 0 ..< n { p, nn := smap(m, poly[k].x, poly[k].y, off); ix[k] = vert(b, p, nn, poly[k]) }
			for k in 2 ..< n do tri(b, ix[0], ix[k - 1], ix[k])
		}
	}
}
// Flat trim around a cut-out, from its edge outwards by w (negative: inwards).
trim :: proc(b: ^Builder, m: Smap, h: RR, w, off: f32, lip: f32 = 0) {
	p := rr_path(h)
	out :: proc(h: RR, p: vec2, w: f32) -> vec2 { E :: f32(.002); g := vec2{rr_sdf(h, p + {E, 0}) - rr_sdf(h, p - {E, 0}), rr_sdf(h, p + {0, E}) - rr_sdf(h, p - {0, E})}; return p + linalg.normalize0(g) * w }
	for i in 0 ..< len(p) {
		j := (i + 1) % len(p)
		k0, k1 := out(h, p[i], w), out(h, p[j], w)
		a, na := smap(m, p[i].x, p[i].y, off); c, nc := smap(m, p[j].x, p[j].y, off)
		d, nd := smap(m, k1.x, k1.y, off - lip); e, ne := smap(m, k0.x, k0.y, off - lip)
		quad_n(b, {a, c, d, e}, {na, nc, nd, ne}, {p[i], p[j], k1, k0})
	}
}
// Depth of an opening, between two offsets.
reveal :: proc(b: ^Builder, m: Smap, h: RR, o0, o1: f32) {
	p := rr_path(h)
	c := vec2{(h.u0 + h.u1) / 2, (h.v0 + h.v1) / 2}
	for i in 0 ..< len(p) { j := (i + 1) % len(p); a, _ := smap(m, p[i].x, p[i].y, o0); d, _ := smap(m, p[j].x, p[j].y, o0); e, _ := smap(m, p[j].x, p[j].y, o1); f, _ := smap(m, p[i].x, p[i].y, o1); mid, _ := smap(m, c.x, c.y, (o0 + o1) / 2)
		nn := normal_of(a, d, e); if linalg.dot(nn, mid - a) < 0 do nn = -nn; quad_n(b, {a, d, e, f}, nn, {{0, 0}, {.05, 0}, {.05, .05}, {0, .05}}) }
}
gasket :: proc(b: ^Builder, m: Smap, h: RR, off, r: f32, n := 6) {
	p := rr_path(h)
	q := make([]vec3, len(p), context.temp_allocator)
	for v, i in p do q[i], _ = smap(m, v.x, v.y, off)
	pipe(b, q, r, n, true)
}
pane :: proc(b: ^Builder, m: Smap, h: RR, off: f32, nc := 1) {
	for i in 0 ..< nc { a, c := math.lerp(h.u0, h.u1, f32(i) / f32(nc)), math.lerp(h.u0, h.u1, f32(i + 1) / f32(nc))
		p0, n0 := smap(m, a, h.v0, off); p1, n1 := smap(m, c, h.v0, off); p2, _ := smap(m, c, h.v1, off); p3, _ := smap(m, a, h.v1, off)
		quad_n(b, {p0, p1, p2, p3}, {n0, n1, n1, n0}, {{a, h.v0}, {c, h.v0}, {c, h.v1}, {a, h.v1}}) }
}
// Atlas picture on a skin.
decal :: proc(b: ^Builder, m: Smap, q: vec4, u, v, w, h, off: f32, lit: f32 = 0, sub: u8 = 0) {
	pen(b, .Sign, 1, lit, sub)
	left: f32 = m.flip ? -1 : 1 // side on which text starts
	N :: 8 // strips, so the picture follows a curved skin
	for k in 0 ..< N {
		f, g := f32(k) / f32(N), f32(k + 1) / f32(N)
		x0, x1 := u + left * w * (.5 - f), u + left * w * (.5 - g)
		a, na := smap(m, x0, v - h / 2, off); c, nc := smap(m, x1, v - h / 2, off)
		d, nd := smap(m, x1, v + h / 2, off); e, ne := smap(m, x0, v + h / 2, off)
		s, t := math.lerp(q.x, q.z, f), math.lerp(q.x, q.z, g)
		quad_n(b, {a, c, d, e}, {na, nc, nd, ne}, {{s, q.w}, {t, q.w}, {t, q.y}, {s, q.y}})
	}
}

// ---------------------------------------------------------------- baked occlusion
// Fills vertex occlusion for v0..v1 by marching rays through a voxel copy of the same triangles.
Bake :: struct { b: ^Builder, v0, v1, i0, i1: int, cell: f32, ground: f32 } // cell size; surfaces below `ground` count as half open
bake_list: [dynamic]Bake

@(private = "file")
bake_one :: proc(k: Bake) {
	b := k.b
	VOX := k.cell
	lo, hi := vec3(1e9), vec3(-1e9)
	for v in b.v[k.v0:k.v1] { lo = linalg.min(lo, v.pos); hi = linalg.max(hi, v.pos) }
	lo -= VOX * 2; hi += VOX * 2
	G :: struct { o: vec3, c: f32, n: [3]int }
	gr := G{lo, VOX, {int((hi.x - lo.x) / VOX) + 1, int((hi.y - lo.y) / VOX) + 1, int((hi.z - lo.z) / VOX) + 1}}
	grid := make([]u8, gr.n.x * gr.n.y * gr.n.z)
	defer delete(grid)
	at3 :: proc(g: G, p: vec3) -> int {
		VN := g.n
		q := (p - g.o) / g.c
		if q.x < 0 || q.y < 0 || q.z < 0 do return -1
		i, j, l := int(q.x), int(q.y), int(q.z)
		if i >= VN.x || j >= VN.y || l >= VN.z do return -1
		return (l * VN.y + j) * VN.x + i
	}
	for i := k.i0; i < k.i1; i += 3 {
		a, c, d := b.v[b.i[i]], b.v[b.i[i + 1]], b.v[b.i[i + 2]]
		if a.mat.x == u8(Mat.Light) do continue
		e, f := c.pos - a.pos, d.pos - a.pos
		n := min(int(max(linalg.length(e), linalg.length(f), linalg.length(f - e)) / (VOX * .6)) + 1, 600)
		for u in 0 ..= n do for v in 0 ..= n - u { g := at3(gr, a.pos + e * (f32(u) / f32(n)) + f * (f32(v) / f32(n))); if g >= 0 do grid[g] = 1 }
	}
	DIRS :: 56
	dir: [DIRS]vec3
	for i in 0 ..< DIRS { y := 1 - 2 * (f32(i) + .5) / DIRS; a := f32(i) * 2.39996; q := math.sqrt(1 - y * y); dir[i] = {math.cos(a) * q, y, math.sin(a) * q} }
	last: Vertex
	last_ao: f32
	for i in k.v0 ..< k.v1 {
		v := &b.v[i]
		nn := vec3{f32(v.nrm.x), f32(v.nrm.y), f32(v.nrm.z)} / 127
		best: f32
		if i > k.v0 && last.pos == v.pos && last.nrm == v.nrm do best = last_ao
		else do for side in ([]f32{1, -1}) { // the visible face is the open one
			m := nn * side
			o := v.pos + m * VOX * 1.4
			sum, tot: f32
			for d in dir {
				w := linalg.dot(d, m)
				if w < .08 do continue
				tot += w
				t: f32 = .02
				open: f32 = 1
				for t < 3.2 {
					p := o + d * t
					if p.y < k.ground { open = .5; break }
					g := at3(gr, p)
					if g < 0 do break
					if grid[g] != 0 { open = smooth(1.6, 3.2, t) * .6; break }
					t += .034 + t * .05
				}
				sum += w * open
			}
			best = max(best, sum / max(tot, .01))
			if best > .62 do break
		}
		last = v^
		last_ao = best
		v.col.a = u8(clamp(f32(v.col.a) * clamp(math.pow(best, .85) * 1.06, .03, 1), 2, 255))
	}
}
bake_all :: proc() {
	next: int
	Job :: struct { n: ^int }
	work :: proc(raw: rawptr) { n := (^int)(raw); for { i := sync.atomic_add(n, 1); if i >= len(bake_list) do return; bake_one(bake_list[i]) } }
	th: [8]^thread.Thread
	for &t in th do t = thread.create_and_start_with_data(&next, work)
	for t in th { thread.join(t); thread.destroy(t) }
	clear(&bake_list)
}
