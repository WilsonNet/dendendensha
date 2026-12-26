// Coachwork: smooth closed bodies from a blueprint. A body is what three outlines have in common - the side view, the
// plan (one at the waist, one at the roof) and the front view - with every edge between them rounded. An even grid is
// shrunk on to it, and windows, lamps and panel gaps are cut out along outlines drawn on the same views. The same
// blueprint gives every level of detail: only the cell of the grid changes.
package forge

import "core:math"
import "core:math/linalg"

View :: enum u8 { Side, Front, Rear, Top } // (z, y), (x, y), (x, y), (x, z)

// Closed outline from corners {a, b, radius}. Large radii make gently curved panels.
outline :: proc(c: []vec3, seg := 7) -> []vec2 {
	o := make([dynamic]vec2, context.temp_allocator)
	n := len(c)
	for i in 0 ..< n {
		p, q, s := c[i].xy, c[(i + n - 1) % n].xy, c[(i + 1) % n].xy
		a, b := linalg.normalize0(q - p), linalg.normalize0(s - p)
		h := math.acos(clamp(linalg.dot(a, b), -1, 1)) / 2
		if c[i].z < 1e-4 || h > 1.565 || h < .02 { append(&o, p); continue }
		// the arc may use up to half of either edge; what it cannot have makes it tighter
		t := min(c[i].z / math.tan(h), linalg.length(q - p) * .499, linalg.length(s - p) * .499)
		r := t * math.tan(h)
		m := p + linalg.normalize0(a + b) * (r / math.sin(h))
		u, w := p + a * t - m, p + b * t - m
		ang := math.acos(clamp(linalg.dot(u, w) / (r * r), -1, 1))
		k := max(int(f32(seg) * ang / 1.2), 2)
		for j in 0 ..= k { f := f32(j) / f32(k); append(&o, m + (u * math.sin((1 - f) * ang) + w * math.sin(f * ang)) / max(math.sin(ang), 1e-5)) }
	}
	return o[:]
}
// Signed distance to a closed outline, negative inside.
outline_sdf :: proc(o: []vec2, p: vec2) -> f32 {
	d: f32 = 1e9
	in_ := false
	j := len(o) - 1
	for i in 0 ..< len(o) {
		a, b := o[j], o[i]
		e, w := b - a, p - a
		q := w - e * clamp(linalg.dot(w, e) / max(linalg.dot(e, e), 1e-12), 0, 1)
		d = min(d, linalg.dot(q, q))
		if (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x do in_ = !in_
		j = i
	}
	return in_ ? -math.sqrt(d) : math.sqrt(d)
}
smax :: proc(a, b, k: f32) -> f32 { h := max(k - abs(a - b), 0) / k; return max(a, b) + h * h * h * k / 6 } // curvature stays continuous

Coach :: struct {
	side, front:        []vec2,
	waist, roof:        []vec2, // plans
	y0, y1:             f32,    // heights at which the plans hold
	soft:               f32,    // rounding between the views
	arches:             []vec3, // z, y, radius: the skin swells around them
	flare:              f32,
	lo, hi, in_lo, in_hi: vec3, // bounds, and the core the grid is shrunk towards
}
coach_sdf :: proc(c: ^Coach, p: vec3) -> f32 {
	k := smooth(c.y0, c.y1, p.y)
	w := k < 1 ? outline_sdf(c.waist, p.xz) : 0
	r := k > 0 ? outline_sdf(c.roof, p.xz) : 0
	d := smax(smax(math.lerp(w, r, k), outline_sdf(c.front, p.xy), c.soft), outline_sdf(c.side, p.zy), c.soft)
	for a in c.arches { q := linalg.length(p.zy - a.xy) - a.z; d -= c.flare * math.exp(-q * q / .004) * smooth(.3, .8, abs(p.x) / c.hi.x) }
	return d
}

// Something drawn on a view. `line` > 0 keeps only a strip that wide on either side of the outline.
Cut :: struct {
	view:  View,
	shape: []vec2,
	line:  f32,
	hole:  bool,
	mat:   Mat,
	col:   vec3,
	param: f32,
	sub:   u8,
	tint:  bool,
	ao:    f32,
	one:   bool, // not mirrored; on a side view, on the +x side only
	fine:  bool, // only on the closest model
}
@(private = "file") Pt :: struct { p, n: vec3 }
@(private = "file")
on_view :: proc(v: View, p: vec3, one: bool) -> vec2 {
	x := one ? p.x : abs(p.x)
	switch v {
	case .Side: return {p.z, p.y}
	case .Front, .Rear: return {x, p.y}
	case .Top: return {x, p.z}
	}
	return 0
}
@(private = "file")
faces :: proc(c: ^Cut, n, p: vec3, half: f32) -> bool {
	if c.hole do return abs(p.x) > half * .5
	switch c.view {
	case .Side: return abs(n.x) > .5 && (!c.one || n.x > 0)
	case .Front: return n.z > .22
	case .Rear: return n.z < -.22
	case .Top: return n.y > .6
	}
	return false
}
// Splits a polygon at sdf = at; `keep` has the smaller side.
@(private = "file")
split :: proc(q: []Pt, c: ^Cut, at: f32, keep, rest: ^[dynamic]Pt) {
	d: [24]f32
	for k, i in q do d[i] = outline_sdf(c.shape, on_view(c.view, k.p, c.one)) - at
	for i in 0 ..< len(q) {
		j := (i + 1) % len(q)
		append(d[i] <= 0 ? keep : rest, q[i])
		if (d[i] <= 0) != (d[j] <= 0) {
			f := d[i] / (d[i] - d[j])
			m := Pt{linalg.lerp(q[i].p, q[j].p, f), linalg.normalize0(linalg.lerp(q[i].n, q[j].n, f))}
			append(keep, m); append(rest, m)
		}
	}
}

// Skins the body with cells of about `cell` metres. The pen gives the paint of whatever no cut claims.
coach :: proc(b: ^Builder, c: ^Coach, cuts: []Cut, cell: f32, fine := true) {
	mat, col := b.mat, b.col
	emit :: proc(b: ^Builder, c: ^Coach, q: []Pt, k: ^Cut) {
		if len(q) < 3 do return
		lo, hi := vec2(1e9), vec2(-1e9)
		if k != nil do for s in k.shape { lo = linalg.min(lo, s); hi = linalg.max(hi, s) }
		ix: [24]u32
		for v, i in q {
			uv := k != nil ? (on_view(k.view, v.p, k.one) - lo) / linalg.max(hi - lo, vec2(1e-4)) : vec2{v.p.z, v.p.y}
			ix[i] = vert(b, v.p, v.n, uv)
			if k == nil do b.v[ix[i]].col.w = u8(f32(b.col.w) * (.45 + .55 * smooth(c.lo.y - .02, c.lo.y + .28, v.p.y)))
		}
		for i in 2 ..< len(q) do tri(b, ix[0], ix[i - 1], ix[i])
	}
	size := c.hi - c.lo
	for f in 0 ..< 6 {
		ax := f / 2
		ua, va := (ax + 1) % 3, (ax + 2) % 3
		nu, nv := max(int(math.ceil(size[ua] / cell)), 3), max(int(math.ceil(size[va] / cell)), 3)
		P := make([]Pt, (nu + 1) * (nv + 1), context.temp_allocator)
		for j in 0 ..= nv do for i in 0 ..= nu {
			q: vec3
			q[ax] = f % 2 == 0 ? c.lo[ax] : c.hi[ax]
			q[ua] = c.lo[ua] + size[ua] * f32(i) / f32(nu); q[va] = c.lo[va] + size[va] * f32(j) / f32(nv)
			s := linalg.clamp(q, c.in_lo, c.in_hi)
			dir := linalg.normalize(s - q)
			L, t := linalg.length(s - q), f32(0)
			t0: f32
			for _ in 0 ..< 200 { // small steps: where the plans blend, the distance is only a rough one
				d := coach_sdf(c, q + dir * t)
				if d < 2e-4 || t >= L do break
				t0 = t
				t = min(t + clamp(d * .55, 2e-4, .12), L)
			}
			for _ in 0 ..< 10 { m := (t0 + t) / 2; if coach_sdf(c, q + dir * m) < 2e-4 do t = m; else do t0 = m }
			p := q + dir * t
			E :: f32(.012)
			n: vec3
			for a in 0 ..< 3 { e: vec3; e[a] = E; n[a] = coach_sdf(c, p + e) - coach_sdf(c, p - e) }
			P[j * (nu + 1) + i] = {p, linalg.normalize0(n)}
		}
		for j in 0 ..< nv do for i in 0 ..< nu {
			a := j * (nu + 1) + i
			parts := make([dynamic][]Pt, context.temp_allocator)
			quad_ := make([]Pt, 4, context.temp_allocator)
			quad_[0], quad_[1], quad_[2], quad_[3] = P[a], P[a + 1], P[a + nu + 2], P[a + nu + 1]
			mid := (quad_[0].p + quad_[1].p + quad_[2].p + quad_[3].p) / 4
			nn := linalg.normalize0(quad_[0].n + quad_[1].n + quad_[2].n + quad_[3].n)
			reach := max(linalg.length(quad_[0].p - quad_[2].p), linalg.length(quad_[1].p - quad_[3].p))
			append(&parts, quad_)
			for &k in cuts {
				if k.fine && !fine || !faces(&k, nn, mid, c.hi.x) do continue
				if d := outline_sdf(k.shape, on_view(k.view, mid, k.one)); d > reach + k.line || k.line > 0 && d < -reach - k.line do continue
				next := make([dynamic][]Pt, context.temp_allocator)
				for q in parts {
					keep, rest := make([dynamic]Pt, context.temp_allocator), make([dynamic]Pt, context.temp_allocator)
					split(q, &k, k.line, &keep, &rest)
					if len(rest) > 2 do append(&next, rest[:])
					if len(keep) < 3 do continue
					if k.line > 0 { in_, strip := make([dynamic]Pt, context.temp_allocator), make([dynamic]Pt, context.temp_allocator); split(keep[:], &k, -k.line, &in_, &strip); if len(in_) > 2 do append(&next, in_[:]); keep = strip }
					if k.hole do continue
					pen(b, k.mat, k.col, k.param, k.sub, k.tint, k.ao == 0 ? 1 : k.ao)
					emit(b, c, keep[:], &k)
				}
				parts = next
			}
			b.mat, b.col = mat, col
			for q in parts do emit(b, c, q, nil)
		}
	}
}
