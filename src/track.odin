// The railway itself: ballast, sleepers, rails, bridges, the Gokurakuji tunnel, overhead line, crossings and stations.
package enoden

import "core:fmt"
import "core:math"
import "../forge"
import "core:math/linalg"

GAUGE :: f32(1.067)
WIRE_Y :: f32(4.75)
PLAT_H :: f32(0.98)
PLAT_IN :: f32(1.40)

Plat_Kind :: enum { Side_Down, Side_Up, Island }
Plat :: struct { st: int, kind: Plat_Kind, side: f32, s0, s1, w: f32 }
plats: [dynamic]Plat
Stop :: struct { s0, s1: f32, side_down, side_up: f32 } // platform span; door side seen along increasing chainage (+1 right)
stops: [15]Stop
Signal :: struct { path: int, s: f32, dir: f32, block: int, pos, face: vec3 }
signals: [dynamic]Signal
Wait_Spot :: struct { st, plat: int, up, sit: bool, pos, face: vec3 }
wait_spots: [dynamic]Wait_Spot
Obstacle :: struct { plat: int, pos: vec2, r: f32 }
obstacles: [dynamic]Obstacle // what people on a platform walk around

plat_table :: proc() {
	add :: proc(st: int, k: Plat_Kind, side, s0, s1, w: f32) { append(&plats, Plat{st, k, side, s0, s1, w}) }
	add(0, .Side_Down, -1, 0, 57, 3.2); add(0, .Side_Down, 1, 0, 57, 3.2)
	add(1, .Side_Down, -1, 541, 594, 2.4)
	add(2, .Side_Down, 1, 1106, 1158, 2.4)
	add(3, .Island, 0, 1841, 1896, 0)
	add(4, .Side_Down, -1, 2647, 2699, 2.6)
	add(5, .Side_Down, -1, 3253, 3305, 3.2); add(5, .Side_Up, 1, 3253, 3305, 3.2)
	add(6, .Side_Down, -1, 3862, 3900, 2.2)
	add(7, .Side_Down, -1, 4604, 4660, 2.8)
	add(8, .Side_Down, 1, 5485, 5537, 2.8)
	add(9, .Island, 0, 6690, 6745, 0)
	add(10, .Side_Down, 1, 7571, 7625, 2.6)
	add(11, .Side_Down, -1, 8273, 8325, 3.0); add(11, .Side_Up, 1, 8273, 8325, 3.0)
	add(12, .Side_Down, 1, 8798, 8851, 2.4)
	add(13, .Side_Down, 1, 9157, 9209, 2.4)
	add(14, .Side_Down, 1, 9880, 9934, 3.4); add(14, .Side_Down, -1, 9880, 9934, 2.8)
	for p in plats {
		s := &stops[p.st]
		s.s0, s.s1 = p.s0, p.s1
		switch p.kind {
		case .Side_Down: s.side_down = p.side; if s.side_up == 0 || p.st == 14 || p.st == 0 do s.side_up = p.side
		case .Side_Up: s.side_up = p.side
		case .Island: s.side_down = 1; s.side_up = -1
		}
		world.stations[p.st].s = (p.s0 + p.s1) / 2
	}
}

near_station :: proc(s, margin: f32) -> int { for q, i in stops do if s > q.s0 - margin && s < q.s1 + margin do return i; return -1 }
near_crossing :: proc(s, margin: f32) -> bool { for c in world.cross do if abs(c.s - s) < c.w / 2 + margin do return true; return false }

track_build :: proc() {
	lay(&world.down, 0)
	lay(&world.up, 1)
	for &s, i in world.sidings do lay(&s, i + 2)
	tunnel_build()
	catenary_build()
	crossings_build()
	for p, i in plats do platform_build(p, i)
	station_extras()
	lineside_build()
}

@(private = "file")
twin :: proc(id, i: int) -> bool { // sample of a secondary path that lies on the down track
	if id != 1 do return false
	return linalg.length(world.down.p[int(world.u2d[i])].xz - world.up.p[i].xz) < 0.22
}

@(private = "file")
lay :: proc(p: ^Path, id: int) {
	n := len(p.p)
	STEP :: 2
	for i := 0; i < n - 1; i += STEP {
		j := min(i + STEP, n - 1)
		if twin(id, i) && twin(id, j) do continue
		a, b := p.p[i], p.p[j]
		ra, rb := right_of(p.t[i]), right_of(p.t[j])
		k := p.kind[i]
		m := cb(a, .Near)
		f := cb(a, .Far)
		s0, s1 := f32(i), f32(j)
		forge.pen_dim = k == .Tunnel ? .05 : 1
		strip :: proc(b: ^Builder, a, c, ra, rc: vec3, x0, y0, x1, y1, s0, s1: f32) {
			p0, p1, p2, p3 := a + ra * x0 + {0, y0, 0}, c + rc * x0 + {0, y0, 0}, c + rc * x1 + {0, y1, 0}, a + ra * x1 + {0, y1, 0}
			nn := normal_of(p0, p2, p1)
			if nn.y < -0.01 do nn = -nn
			quad_n(b, {p0, p1, p2, p3}, nn, {{x0, s0}, {x0, s1}, {x1, s1}, {x1, s0}})
		}
		switch k {
		case .Street:
			pen(f, .Paving, {.66, .57, .46}, .8)
			strip(f, a, b, ra, rb, -1.32, -.008, 1.32, -.008, s0, s1)
			pen(f, .Plain, {.10, .10, .10}, .9) // flangeways
			for x in ([]f32{-GAUGE / 2 + .055, GAUGE / 2 - .055}) do strip(f, a, b, ra, rb, x - .035, -.003, x + .035, -.003, s0, s1)
		case .Bridge:
			pen(f, .Plain, {.33, .47, .42}, .5)
			for x in ([]f32{-1.0, 1.0}) {
				strip(f, a, b, ra, rb, x - .16, -.32, x + .16, -.32, s0, s1)
				quad(f, a + ra * x + {0, -1.55, 0}, b + rb * x + {0, -1.55, 0}, b + rb * x + {0, -.32, 0}, a + ra * x + {0, -.32, 0})
			}
			pen(m, .Metal, {.62, .64, .62}, .5)
			for x in ([]f32{-2.0, 2.0}) { rod(m, a + ra * x + {0, .85, 0}, b + rb * x + {0, .85, 0}, .025, 5); rod(m, a + ra * x + {0, .45, 0}, b + rb * x + {0, .45, 0}, .02, 5); rod(m, a + ra * x + {0, -.35, 0}, a + ra * x + {0, .85, 0}, .025, 5) }
			pen(f, .Sheet, {.50, .50, .48}, 0)
			strip(f, a, b, ra, rb, 1.15, -.33, 2.05, -.33, s0, s1); strip(f, a, b, ra, rb, -2.05, -.33, -1.15, -.33, s0, s1)
			if i % 16 < STEP { g := min(ground(a.x, a.z), dem(a.x, a.z)); pen(f, .Concrete, {.70, .69, .66}, .8); if a.y - g > 2.2 { m4 := frame_mat({a.x, 0, a.z}, p.t[i], {0, 1, 0}); f.xf = m4; box2(f, {-1.6, g - 3, -.6}, {1.6, a.y - 1.5, .6}); f.xf = 1 } }
		case .Viaduct, .Ground, .Tunnel:
			pen(f, .Ballast, 1)
			strip(f, a, b, ra, rb, -1.5, -.15, 1.5, -.15, s0, s1)
			strip(f, a, b, ra, rb, -2.45, -.64, -1.5, -.15, s0, s1); strip(f, a, b, ra, rb, 1.5, -.15, 2.45, -.64, s0, s1)
			if k == .Viaduct {
				pen(f, .Concrete, {.76, .75, .71}, .8)
				strip(f, a, b, ra, rb, -2.7, -.6, 2.7, -.6, s0, s1); strip(f, a, b, ra, rb, -2.7, -1.5, 2.7, -1.5, s0, s1)
				for x in ([]f32{-2.7, 2.7, -2.5, 2.5}) { q := x > 0 ? f32(1) : -1; quad(f, a + ra * x + {0, -1.5, 0}, b + rb * x + {0, -1.5, 0}, b + rb * x + {0, .55, 0}, a + ra * x + {0, .55, 0}); if abs(x) > 2.6 do strip(f, a, b, ra, rb, x - q * .2, .55, x, .55, s0, s1) }
				if i % 12 < STEP { g := dem(a.x, a.z); if a.y - g > 2 { f.xf = frame_mat({a.x, 0, a.z}, p.t[i], {0, 1, 0}); box2(f, {-1.7, g - 1, -.5}, {-.7, a.y - 1.5, .5}); box2(f, {.7, g - 1, -.5}, {1.7, a.y - 1.5, .5}); box2(f, {-2.3, a.y - 2.2, -.55}, {2.3, a.y - 1.45, .55}); f.xf = 1 } }
			}
		}
		for side in ([]f32{-1, 1}) { // rails
			x := side * (GAUGE / 2 + .032)
			pen(f, .Rail, 1)
			strip(f, a, b, ra, rb, x - .032, 0, x + .032, 0, s0, s1)
			if k != .Street {
				for q in ([]f32{-.032, .032}) { nn := ra * (q > 0 ? 1 : -1); quad_n(m, {a + ra * (x + q), b + rb * (x + q), b + rb * (x + q * 1.0) - {0, .15, 0}, a + ra * (x + q) - {0, .15, 0}}, nn, 0) }
				strip(m, a, b, ra, rb, x - .06, -.13, x + .06, -.13, s0, s1)
			}
		}
	}
	forge.pen_dim = 1
	r := Rng{u32(id) * 77 + 5}
	for s: f32 = 0.2; s < p.len; s += 0.64 { // sleepers
		i := int(s)
		if twin(id, i) || p.kind[i] == .Street do continue
		forge.pen_dim = p.kind[i] == .Tunnel ? .05 : 1
		m := cb(p.p[i], .Near)
		conc := hash1(i / 180 + id * 50) < 0.45 && abs(p.curv[i]) < 0.004
		if conc do pen(m, .Concrete, {.70, .69, .65}, .8); else do pen(m, .Sleeper, {.40 + rnd(&r) * .07, .355, .315}, .9)
		m.xf = frame_mat(at(p, s) + {0, -.205 + rnd(&r) * .01, 0}, tan_at(p, s), {0, 1, 0}) * rot_y(rr(&r, -.02, .02))
		box(m, 0, {conc ? 1.0 : 1.06, .068, .10}, false)
		m.xf = 1
	}
	forge.pen_dim = 1
	if id == 0 do for q in 0 ..= 1 { // buffer stops
		s: f32 = q == 0 ? .3 : p.len - .3
		m := cb(at(p, s))
		m.xf = frame_mat(at(p, s), q == 0 ? tan_at(p, s) : -tan_at(p, s), {0, 1, 0})
		pen(m, .Plain, {.85, .70, .10}, .6); box(m, {0, .75, 0}, {1.0, .16, .10}); pen(m, .Plain, {.15, .15, .15}, .6); box(m, {.6, .4, 0}, {.08, .45, .08}); box(m, {-.6, .4, 0}, {.08, .45, .08}); box(m, {0, .75, .12}, {.22, .22, .04})
		m.xf = 1
	}
}

@(private = "file")
tunnel_build :: proc() {
	p := &world.down
	a, b := -1, -1
	for k, i in p.kind do if k == .Tunnel { if a < 0 do a = i; b = i }
	if a < 0 do return
	N :: 12
	prof :: proc(k: int, grow: f32) -> vec2 { // horseshoe: walls then a half circle
		if k == 0 do return {-2.15 - grow, -.7}
		if k == N do return {2.15 + grow, -.7}
		t := f32(k - 1) / f32(N - 2) * math.PI
		return {-math.cos(t) * (2.15 + grow), 2.95 + math.sin(t) * (2.15 + grow)}
	}
	for i := a; i < b; i += 3 {
		j := min(i + 3, b)
		m := cb(p.p[i], .Far)
		forge.pen_dim = .05 + .5 * smooth(9, 0, f32(min(i - a, b - i)))
		pen(m, .Brick, 1, .9)
		forge.pen_dim = 1
		per: f32
		for k in 0 ..< N {
			u, v := prof(k, 0), prof(k + 1, 0)
			l := linalg.length(v - u)
			P :: proc(p: ^Path, i: int, q: vec2) -> vec3 { return p.p[i] + right_of(p.t[i]) * q.x + {0, q.y, 0} }
			quad_n(m, {P(p, i, u), P(p, j, u), P(p, j, v), P(p, i, v)}, linalg.normalize(at(p, f32(i)) + {0, 2, 0} - P(p, i, (u + v) / 2)), {{f32(i), per}, {f32(j), per}, {f32(j), per + l}, {f32(i), per + l}})
			per += l
		}
		if (i / 3) % 6 == 2 { q := off_at(p, f32(i), 1.95, 3.3); pen(m, .Light, {1, .9, .7}, .5, 1); box(m, q, {.08, .06, .25}); append(&lamps, Lamp{q - right_of(p.t[i]) * .3, {1, .82, .55}, 13, true}) }
	}
	for e in 0 ..< 2 { // portals: brick face around the arch with a stone ring and name tablet
		i := e == 0 ? a : b
		m := cb(p.p[i], .Far)
		d := e == 0 ? -p.t[i] : p.t[i]
		d.y = 0
		m.xf = frame_mat(p.p[i] + linalg.normalize(d) * .35, d, {0, 1, 0})
		TOP :: 7.4
		pen(m, .Brick, 1, .9)
		quad(m, {-9, -1.2, 0}, {-2.15, -1.2, 0}, {-2.15, TOP, 0}, {-9, TOP, 0}); quad(m, {2.15, -1.2, 0}, {9, -1.2, 0}, {9, TOP, 0}, {2.15, TOP, 0})
		for k in 1 ..< N - 1 { u, v := prof(k, 0), prof(k + 1, 0); quad(m, {u.x, u.y, 0}, {v.x, v.y, 0}, {v.x, TOP, 0}, {u.x, TOP, 0}, {u.x + 20, u.y}, {v.x + 20, TOP}) }
		pen(m, .Concrete, {.66, .63, .56}, .8)
		for k in 0 ..< N { u, v, U, V := prof(k, 0), prof(k + 1, 0), prof(k, .42), prof(k + 1, .42); quad(m, {u.x, u.y, .06}, {v.x, v.y, .06}, {V.x, V.y, .06}, {U.x, U.y, .06}); quad(m, {u.x, u.y, .06}, {v.x, v.y, .06}, {v.x, v.y, -.7}, {u.x, u.y, -.7}) }
		box2(m, {-9.1, TOP, -.4}, {9.1, TOP + .35, .25})
		m.xf = 1
		sign_board(m, "tunnel", p.p[i] + linalg.normalize(d) * .42 + {0, 6.25, 0}, linalg.normalize(d), 2.6, .52, 0, false)
	}
}

// Contact wire height eases down under the tunnel crown.
@(private = "file")
catenary_build :: proc() {
	for id in 0 ..< 2 {
		p := path_ref(i16(id))
		prev: vec3
		prev_i := -1
		z: f32 = .16
		for s: f32 = 6; s < p.len - 1; {
			i := int(s)
			step: f32 = abs(p.curv[i]) > .006 ? 17 : abs(p.curv[i]) > .002 ? 24 : 32
			if near_crossing(id == 0 ? s : world.u2d[i], 1.6) { s += 1.5; continue }
			q := p.p[i]
			t, r := p.t[i], right_of(p.t[i])
			z = -z
			w := q + r * z + {0, WIRE_Y, 0}
			skip := twin(id, i)
			k := p.kind[i]
			if !skip {
				m := cb(q)
				st := near_station(id == 0 ? s : world.u2d[i], 4)
				side: f32 = hash1(i / 400) < .5 ? -1 : 1
				if id == 1 do side = 1
				else if world.d2u[i] >= 0 && linalg.length(world.up.p[int(world.d2u[i])].xz - q.xz) > .5 do side = -1
				off: f32 = 2.45
				if st >= 0 && st != 3 && st != 9 { for pl in plats do if pl.st == st && pl.kind == (id == 0 ? .Side_Down : .Side_Up) { side = -pl.side; if (st == 0 || st == 14 || st == 5 || st == 11) { side = pl.side; off = PLAT_IN + pl.w + .3 } } }
				if s > 4300 && s < 5600 && st < 0 && id == 0 do side = -1 // keep the bay clear of poles
				if k == .Tunnel {
					pen(m, .Metal, {.35, .35, .35}, .7); rod(m, w + {0, .32, 0}, w, .02, 5)
				} else if k == .Street { // span wires between roadside poles
					for g in ([]f32{-1, 1}) { b := q + r * 4.9 * g; b.y = ground(b.x, b.z); pen(m, .Concrete, {.70, .69, .66}, .8); tube(m, b - {0, .4, 0}, b + {0, 7.4, 0}, .15, .10, 8); span(b + {0, 6.3, 0}, w + {0, .75, 0}, .12, .008, 3) }
				} else {
					b := q + r * off * side
					yb := st >= 0 && off > 3 ? q.y - 1 : k == .Viaduct ? q.y - .6 : k == .Bridge ? min(ground(b.x, b.z), dem(b.x, b.z)) - .5 : ground(b.x, b.z) - .4
					top := q.y + 6.9
					if (i / 90) % 3 == 0 { pen(m, .Metal, {.50, .52, .50}, .6); for h in ([]f32{-.13, .13}) do box_line(m, {b.x, yb, b.z} + t * h, {b.x, top, b.z} + t * h, .035); for y := yb + .3; y < top - .4; y += .7 do box_line(m, vec3{b.x, y, b.z} - t * .13, vec3{b.x, y + .35, b.z} + t * .13, .015) } else { pen(m, .Concrete, {.71, .70, .67}, .8); tube(m, {b.x, yb, b.z}, {b.x, top, b.z}, .155, .10, 8) }
					pen(m, .Metal, {.48, .50, .50}, .6)
					arm := vec3{b.x, q.y + WIRE_Y + .78, b.z}
					tip := w + {0, .78, 0} - r * side * .25
					rod(m, arm, tip, .03, 6); rod(m, arm + {0, .75, 0}, linalg.lerp(arm, tip, .75), .014, 5); rod(m, linalg.lerp(arm, tip, .55), w + {0, .05, 0}, .014, 5)
					pen(m, .Plain, {.55, .30, .18}, .3); tube(m, linalg.lerp(arm, tip, .16), linalg.lerp(arm, tip, .26), .06, .06, 7)
				}
			}
			if prev_i >= 0 && !(skip && twin(id, prev_i)) {
				wire(prev, w, .0075, .10)
				if k != .Tunnel || p.kind[prev_i] != .Tunnel {
					n := 6
					pm := prev + {0, .75, 0}
					for h in 1 ..= n { u := f32(h) / f32(n); m := linalg.lerp(prev, w, u) + {0, .75 - 1.8 * u * (1 - u), 0}; wire(pm, m, .007, .05); if h < n do wire(m, linalg.lerp(prev, w, u), .003, .05); pm = m }
				}
				if id == 0 && k == .Ground && p.kind[prev_i] == .Ground { hs: f32 = -1; span(prev + {0, 2.1, 0} + r * hs * .2, w + {0, 2.1, 0} + r * hs * .2, .4, .014) }
			}
			prev = w
			prev_i = i
			s += step
		}
	}
}

Gate :: struct { x: int, base, dir: vec3, len: f32 } // barrier arm, pivots at base, lies along dir when closed
gates: [dynamic]Gate
XHead :: struct { x: int, pos, face: vec3 }
xheads: [dynamic]XHead

@(private = "file")
crossings_build :: proc() {
	for &c, ci in world.cross {
		p := &world.down
		t := tan_at(p, c.s); r := right_of(t)
		dir := vec3{c.dir.x, 0, c.dir.y}
		if linalg.dot(dir, r) < 0 do dir = -dir
		sk := clamp(1 / max(linalg.dot(dir, r), .35), 1, 2.5) // skew
		m := cb(c.pos)
		hw := c.w / 2
		double := false
		ui := int(world.d2u[idx(p, c.s)])
		gap := linalg.dot(world.up.p[ui] - c.pos, r)
		if abs(gap) > .8 do double = true
		lo, hi: f32 = -1.75, 1.75
		if double do lo, hi = min(lo, gap - 1.75), max(hi, gap + 1.75)
		pen(m, c.road ? .Asphalt : .Wood, c.road ? vec3{.42, .42, .42} : vec3{.52, .45, .37}, .85)
		// deck in strips that leave the flangeways open
		cuts := [dynamic][2]f32{}
		cuts.allocator = context.temp_allocator
		cur := lo
		centres := [2]f32{0, gap}
		if double && gap < 0 do centres = {gap, 0}
		for x in centres[:double ? 2 : 1] {
			append(&cuts, [2]f32{cur, x - GAUGE / 2 - .07}, [2]f32{x - GAUGE / 2 + .08, x + GAUGE / 2 - .08})
			cur = x + GAUGE / 2 + .07
		}
		append(&cuts, [2]f32{cur, hi})
		for q in cuts {
			A, B := c.pos + dir * q[0] * sk, c.pos + dir * q[1] * sk
			A.y, B.y = c.pos.y - .012, c.pos.y - .012
			quad(m, A - t * hw, A + t * hw, B + t * hw, B - t * hw)
			for g in ([]f32{-1, 1}) do quad(m, A + t * hw * g, B + t * hw * g, B + t * hw * g - {0, .3, 0}, A + t * hw * g - {0, .3, 0})
		}
		for sg in ([]f32{-1, 1}) { // each approach: warning post on the driver's left, arm across the road
			edge := sg > 0 ? hi : lo
			q := c.pos + dir * (edge + sg * .75) * sk
			left := t * sg // the left of traffic driving towards the track
			if linalg.dot(linalg.cross(-dir * sg, vec3{0, 1, 0}), left) > 0 do left = -left
			b := q + left * (hw + .45)
			b.y = max(ground(b.x, b.z), c.pos.y - .7)
			m2 := cb(b)
			for y in 0 ..< 12 { pen(m2, .Plain, y % 2 == 0 ? vec3{.92, .74, .06} : vec3{.09, .09, .09}, .6); tube(m2, b + {0, f32(y) * .26 - .2, 0}, b + {0, f32(y) * .26 + .06, 0}, .055, .055, 8, false) }
			face := dir * sg
			sign_board(m2, "xing", b + {0, 3.15, 0} + face * .05, face, .95, .95, .25)
			append(&xheads, XHead{ci, b + {0, 2.25, 0}, face})
			if c.road || c.w > 1.5 {
				pen(m2, .Plain, {.85, .82, .72}, .5)
				g0 := b - face * .0 + left * .32
				box(m2, g0 + {0, .5, 0}, {.17, .55, .17})
				append(&gates, Gate{ci, g0 + {0, .95, 0}, -left, c.w > 5.5 ? c.w * .55 : c.w + .4})
				if c.w > 5.5 { o := q - left * (hw + .5); o.y = b.y; box(m2, o + {0, .5, 0}, {.17, .55, .17}); append(&gates, Gate{ci, o + {0, .95, 0}, left, c.w * .48}) }
			}
		}
	}
}

// Position on a platform: u = 0 at the track edge, 1 at the back (or the other edge of an island).
plat_pos :: proc(p: Plat, s, u: f32) -> vec3 {
	switch p.kind {
	case .Side_Down: return off_at(&world.down, s, p.side * (PLAT_IN + p.w * u))
	case .Side_Up: us := math.lerp(world.d2u[idx(&world.down, s)], world.d2u[min(int(s) + 1, len(world.d2u) - 1)], s - math.floor(s)); return off_at(&world.up, us, p.side * (PLAT_IN + p.w * u))
	case .Island:
		us := world.d2u[idx(&world.down, s)]
		a, b := off_at(&world.down, s, PLAT_IN), off_at(&world.up, us, -PLAT_IN)
		return linalg.lerp(a, b, u)
	}
	return 0
}

@(private = "file")
platform_build :: proc(p: Plat, id: int) {
	solid :: proc(id: int, c: vec3, r: f32) { append(&obstacles, Obstacle{id, c.xz, r}) }
	H :: vec3{0, PLAT_H, 0}
	r := Rng{u32(p.st * 31 + 7)}
	wid :: proc(p: Plat, s: f32) -> f32 { return linalg.length(plat_pos(p, s, 1) - plat_pos(p, s, 0)) }
	for s := p.s0; s < p.s1 - .01; s += 2 {
		e := min(s + 2, p.s1)
		if p.kind == .Island && min(wid(p, s), wid(p, e)) < 1.1 do continue
		m := cb(plat_pos(p, s, .5), .Far)
		row :: proc(m: ^Builder, p: Plat, s, e, u0, u1, y: f32) {
			a, b, c, d := plat_pos(p, s, u0), plat_pos(p, e, u0), plat_pos(p, e, u1), plat_pos(p, s, u1)
			w := linalg.length(d - a)
			quad_n(m, {a + {0, y, 0}, b + {0, y, 0}, c + {0, y, 0}, d + {0, y, 0}}, vec3{0, 1, 0}, {{s, 0}, {e, 0}, {e, w}, {s, w}})
		}
		W := wid(p, s)
		cop, ta, tb := .32 / W, .78 / W, 1.08 / W
		pen(m, .Concrete, {.90, .89, .86}, .8); row(m, p, s, e, -.02, cop, PLAT_H + .005)
		pen(m, .Paving, {.67, .66, .63}, .8); row(m, p, s, e, cop, ta, PLAT_H)
		pen(m, .Tactile, {.9, .75, .1}, .8); row(m, p, s, e, ta, tb, PLAT_H + .006)
		pen(m, .Paving, {.67, .66, .63}, .8)
		if p.kind == .Island {
			row(m, p, s, e, tb, 1 - tb, PLAT_H); row(m, p, s, e, 1 - ta, 1 - cop, PLAT_H)
			pen(m, .Tactile, {.9, .75, .1}, .8); row(m, p, s, e, 1 - tb, 1 - ta, PLAT_H + .006)
			pen(m, .Concrete, {.90, .89, .86}, .8); row(m, p, s, e, 1 - cop, 1.02, PLAT_H + .005)
		} else do row(m, p, s, e, tb, 1, PLAT_H)
		pen(m, .Concrete, {.62, .60, .56}, .8)
		for u in ([]f32{.02, 1}) { a, b := plat_pos(p, s, u), plat_pos(p, e, u); quad(m, a - {0, 1.4, 0}, b - {0, 1.4, 0}, b + H, a + H) }
		if s == p.s0 || e == p.s1 { q := s == p.s0 ? s : e; a, b := plat_pos(p, q, 0), plat_pos(p, q, 1); quad(m, a - {0, 1.4, 0}, b - {0, 1.4, 0}, b + H, a + H) }
		if p.kind != .Island { // back fence
			n := cb(plat_pos(p, s, 1))
			a, b := plat_pos(p, s, .985) + H, plat_pos(p, e, .985) + H
			if p.st == 7 || p.st == 8 { pen(n, .Plain, {.90, .91, .90}, .4); for y in ([]f32{.35, .7, 1.05}) do box_line(n, a + {0, y, 0}, b + {0, y, 0}, .025); box_line(n, a, a + {0, 1.1, 0}, .035) } else { pen(n, .Wood, p.st == 10 || p.st == 5 ? vec3{.42, .30, .22} : vec3{.84, .82, .74}, .7); quad(n, a, b, b + {0, 1.15, 0}, a + {0, 1.15, 0}); pen(n, .Plain, {.35, .30, .26}, .6); box_line(n, a + {0, 1.17, 0}, b + {0, 1.17, 0}, .04); box_line(n, a, a + {0, 1.17, 0}, .04) }
		}
	}
	mid := (p.s0 + p.s1) / 2
	// canopy: timber at the old stations, steel at the busy ones
	steel := p.st == 0 || p.st == 14 || p.st == 11 || p.st == 8
	L: f32 = p.st == 0 || p.st == 14 ? 27 : p.st == 5 || p.st == 11 ? 23 : p.st == 7 ? 9 : 12
	post := steel ? vec3{.40, .50, .46} : vec3{.33, .23, .17}
	u_post: f32 = p.kind == .Island ? .5 : .80
	for s := mid - L; s < mid + L - .1; s += 4 {
		e := min(s + 4, mid + L)
		if p.kind == .Island && min(wid(p, s), wid(p, e)) < 1.6 do continue
		m := cb(plat_pos(p, s, .5), .Far)
		y0 :: 3.15
		a, b := plat_pos(p, s, u_post) + H, plat_pos(p, e, u_post) + H
		solid(id, a, .12)
		pen(m, steel ? .Plain : .Wood, post, .6)
		box_line(m, a, a + {0, y0, 0}, .075)
		if e >= mid + L - .1 do box_line(m, b, b + {0, y0, 0}, .075)
		box_line(m, a + {0, y0 - .1, 0}, b + {0, y0 - .1, 0}, .07)
		u0, u1: f32 = p.kind == .Island ? .04 : .06, p.kind == .Island ? .96 : 1.1
		RY :: proc(u, up: f32) -> f32 { return y0 + (up == .5 ? .55 - abs(u - .5) * 1.0 : .05 + (1 - u) * .28) }
		cross_a, cross_b := plat_pos(p, s, u0) + H, plat_pos(p, s, u1) + H
		box_line(m, cross_a + {0, RY(u0, u_post) - .08, 0}, (p.kind == .Island ? a : cross_b) + {0, RY(p.kind == .Island ? .5 : u1, u_post) - .08, 0}, .045)
		if p.kind == .Island do box_line(m, a + {0, RY(.5, .5) - .08, 0}, cross_b + {0, RY(u1, .5) - .08, 0}, .045)
		// knee braces
		d := linalg.normalize(b - a)
		box_line(m, a + {0, y0 - .75, 0}, a + d * .65 + {0, y0 - .12, 0}, .035); box_line(m, b + {0, y0 - .75, 0}, b - d * .65 + {0, y0 - .12, 0}, .035)
		pen(m, steel ? .Sheet : .Tile, steel ? vec3{.78, .80, .78} : vec3{.36, .38, .40}, .5)
		seg :: proc(m: ^Builder, p: Plat, s, e, u0, u1, y0_, y1_: f32) { A, B, C, D := plat_pos(p, s, u0), plat_pos(p, e, u0), plat_pos(p, e, u1), plat_pos(p, s, u1); k := vec3{0, PLAT_H, 0}; quad(m, A + k + {0, y0_, 0}, B + k + {0, y0_, 0}, C + k + {0, y1_, 0}, D + k + {0, y1_, 0}, {s, 0}, {e, 2.5}) }
		if p.kind == .Island { seg(m, p, s - .1, e + .1, u0, .5, RY(u0, .5), RY(.5, .5)); seg(m, p, s - .1, e + .1, .5, u1, RY(.5, .5), RY(u1, .5)) } else do seg(m, p, s - .1, e + .1, u0, u1, RY(u0, .8), RY(u1, .8))
		// strip light under the roof
		q := plat_pos(p, s + 2, p.kind == .Island ? .35 : .5) + H + {0, y0 - .12, 0}
		pen(m, .Light, {1, .97, .90}, .55); m.xf = frame_mat(q, linalg.normalize(b - a), {0, 1, 0}); box(m, 0, {.05, .035, .6}); m.xf = 1
		if int(s - mid + L) % 8 == 0 do append(&lamps, Lamp{q - {0, .15, 0}, {1, .93, .80}, 12, false})
	}
	// boards, benches, machines
	face_u := p.kind == .Island ? f32(.5) : .93
	for q in ([]f32{-.62, 0, .62}) {
		s := mid + q * (p.s1 - p.s0) / 2
		if p.kind == .Island && wid(p, s) < 1.4 do continue
		c := plat_pos(p, s, face_u) + H
		f := linalg.normalize(plat_pos(p, s, 0) - plat_pos(p, s, 1))
		m := cb(c)
		t := right_of(f)
		solid(id, c + t * .74, .08); solid(id, c - t * .74, .08); if p.kind == .Island { solid(id, c, .10); solid(id, c + t * .37, .10); solid(id, c - t * .37, .10) }
		pen(m, .Plain, {.25, .33, .30}, .5)
		box_line(m, c + t * .74, c + t * .74 + {0, 2.05, 0}, .035); box_line(m, c - t * .74, c - t * .74 + {0, 2.05, 0}, .035)
		sign_board(m, fmt.tprintf("st%d", p.st), c + {0, 1.62, 0}, f, 1.5, .675, .8)
	}
	for q in 0 ..< 4 {
		s := mid + (f32(q) - 1.5) * 6.2
		if p.kind == .Island && wid(p, s) < 2 do continue
		c := plat_pos(p, s, p.kind == .Island ? .5 : .86) + H
		m := cb(c)
		f := linalg.normalize(plat_pos(p, s, 0) - plat_pos(p, s, 1))
		m.xf = frame_mat(c, f, {0, 1, 0})
		for x in ([]f32{-.6, 0, .6}) do solid(id, (m.xf * vec4{x, 0, -.02, 1}).xyz, .27)
		for x in ([]f32{-.42, .40}) { q := m.xf * vec4{x, 0, .06, 1}; append(&wait_spots, Wait_Spot{p.st, id, false, true, q.xyz, f}) }
		pen(m, .Wood, {.50, .36, .25}, .6)
		for z in 0 ..< 3 do box(m, {0, .44, f32(z) * .13 - .1}, {.85, .02, .055})
		box(m, {0, .72, -.2}, {.85, .09, .02})
		pen(m, .Metal, {.3, .3, .3}, .6); box(m, {.7, .21, 0}, {.03, .22, .16}); box(m, {-.7, .21, 0}, {.03, .22, .16})
		m.xf = 1
	}
	if p.kind != .Island {
		s := mid + 13.5
		f := linalg.normalize(plat_pos(p, s, 0) - plat_pos(p, s, 1))
		for q in 0 ..< 2 {
			c := plat_pos(p, s + f32(q) * 1.1, .84) + H
			m := cb(c)
			solid(id, c, .50)
			m.xf = frame_mat(c, f, {0, 1, 0}); pen(m, .Plain, q == 0 ? vec3{.78, .08, .07} : vec3{.88, .89, .90}, .35); box2(m, {-.48, 0, -.36}, {.48, 1.83, .34}); m.xf = 1
			sign_board(m, "vend", c + {0, .92, 0} + f * .34, f, .94, 1.78, 1, false)
		}
		c := plat_pos(p, mid - 13, .95) + H
		sign_board(cb(c), "poster", c + {0, 1.35, 0}, f, .75, 1.02, .4, false); sign_board(cb(c), "table", plat_pos(p, mid - 11.8, .95) + H + {0, 1.35, 0}, f, .9, .66, .4, false)
	}
	// ticket gate shelter at the platform end, and stop markers
	for q in 0 ..< 2 {
		c := plat_pos(p, p.s0 + 2.5 + f32(q) * 1.1, p.kind == .Island ? .5 : .6) + H
		m := cb(c)
		solid(id, c, .28)
		m.xf = frame_mat(c, linalg.normalize(tan_at(&world.down, p.s0)), {0, 1, 0}); pen(m, .Plain, {.20, .42, .33}, .4); box2(m, {-.12, 0, -.3}, {.12, 1.0, .3}); pen(m, .Light, {.3, .7, 1}, .3, 1); box(m, {0, 1.02, .1}, {.09, .02, .12}); m.xf = 1
	}
	n := 0
	for s := p.s0 + 4; s < p.s1 - 4 && n < 26; s += rr(&r, 1.1, 3.2) {
		if p.kind == .Island && wid(p, s) < 2.2 do continue
		up := p.kind == .Side_Up || (p.kind == .Island && rnd(&r) < .5)
		u := rr(&r, .42, .72)
		if p.kind == .Island do u = up ? rr(&r, .62, .74) : rr(&r, .26, .38)
		f := plat_pos(p, s, up && p.kind == .Island ? 1 : 0) - plat_pos(p, s, .5)
		append(&wait_spots, Wait_Spot{p.st, id, up, false, plat_pos(p, s, u) + H, linalg.normalize(f)})
		n += 1
	}
}

@(private = "file")
station_extras :: proc() {
	// Fujisawa: the terminal hall wraps the second-floor track
	p := &world.down
	for s: f32 = 0; s < 62; s += 4 {
		m := cb(at(p, s), .Far)
		pen(m, .Concrete, {.82, .80, .76}, .8)
		a, b := s, s + 4
		quad(m, off_at(p, a, -6.2, 5.6), off_at(p, b, -6.2, 5.6), off_at(p, b, 6.2, 5.6), off_at(p, a, 6.2, 5.6))
		quad(m, off_at(p, a, -6.2, 6.3), off_at(p, b, -6.2, 6.3), off_at(p, b, 6.2, 6.3), off_at(p, a, 6.2, 6.3))
		for g in ([]f32{-6.2, 6.2}) { quad(m, off_at(p, a, g, 5.0), off_at(p, b, g, 5.0), off_at(p, b, g, 6.3), off_at(p, a, g, 6.3)); quad(m, off_at(p, a, g, -7), off_at(p, b, g, -7), off_at(p, b, g, 1.9), off_at(p, a, g, 1.9)); box_line(m, off_at(p, a, g, 1.9), off_at(p, a, g, 5.2), .16) }
		pen(m, .Concrete, {.6, .59, .56}, .8); quad(m, off_at(p, a, -6.2, -.7), off_at(p, b, -6.2, -.7), off_at(p, b, 6.2, -.7), off_at(p, a, 6.2, -.7))
		pen(m, .Light, {1, .98, .94}, .5, 1)
		for g in ([]f32{-3.6, 3.6}) { m.xf = frame_mat(off_at(p, s + 2, g, 5.5), tan_at(p, s), {0, 1, 0}); box(m, 0, {.08, .03, 1.2}); m.xf = 1; if int(s) % 12 == 0 do append(&lamps, Lamp{off_at(p, s + 2, g, 5.1), {1, .96, .88}, 16, true}) }
	}
	m := cb(at(p, 0), .Far)
	pen(m, .Shop, {.84, .82, .77}, .3, 1)
	quad(m, off_at(p, -1.2, -6.2, -7), off_at(p, -1.2, 6.2, -7), off_at(p, -1.2, 6.2, 6.3), off_at(p, -1.2, -6.2, 6.3))
	// Kamakura: the big roof over the terminus
	for s: f32 = 9876; s < 9936; s += 4 {
		k := cb(at(p, s), .Far)
		pen(k, .Sheet, {.74, .77, .74}, .6)
		quad(k, off_at(p, s, -5.2, 5.5), off_at(p, s + 4, -5.2, 5.5), off_at(p, s + 4, 0, 6.6), off_at(p, s, 0, 6.6)); quad(k, off_at(p, s, 0, 6.6), off_at(p, s + 4, 0, 6.6), off_at(p, s + 4, 5.8, 5.5), off_at(p, s, 5.8, 5.5))
		pen(k, .Plain, {.42, .30, .24}, .6)
		for g in ([]f32{-4.6, 5.2}) do box_line(k, off_at(p, s, g, -.5), off_at(p, s, g, 5.6), .10)
		box_line(k, off_at(p, s, -5.2, 5.45), off_at(p, s, 0, 6.5), .06); box_line(k, off_at(p, s, 0, 6.5), off_at(p, s, 5.8, 5.45), .06); box_line(k, off_at(p, s, -4.6, 5.3), off_at(p, s, 5.2, 5.3), .05)
	}
}

@(private = "file")
lineside_build :: proc() {
	p := &world.down
	r := Rng{606}
	clear_at :: proc(s, off: f32) -> bool {
		if near_station(s, 5) >= 0 || near_crossing(s, 3.2) do return false
		q := off_at(&world.down, s, off)
		d, _, ok := near_track(q.x, q.z)
		if !ok || d < abs(off) - .4 do return false
		k := world.down.kind[idx(&world.down, s)]
		return k == .Ground
	}
	for g in ([]f32{-1, 1}) {
		off := g * 2.95
		for s: f32 = 60; s < p.len - 60; s += 2.5 {
			sec := int(s / 140)
			if hash1(sec * 2 + int(g)) < .26 || !clear_at(s, off) || !clear_at(s + 2.5, off) do continue
			if g > 0 && s > 4050 && s < 6300 do continue // open towards the sea
			a, b := off_at(p, s, off), off_at(p, s + 2.5, off)
			a.y, b.y = ground(a.x, a.z), ground(b.x, b.z)
			m := cb(a)
			switch int(hash1(sec * 5 + int(g) + 9) * 4) {
			case 0: pen(m, .Concrete, {.72, .70, .66}, .8); quad(m, a, b, b + {0, .95, 0}, a + {0, .95, 0}); pen(m, .Concrete, {.8, .79, .75}, .8); box_line(m, a + {0, .97, 0}, b + {0, .97, 0}, .06)
			case 1: pen(m, .Plain, {.42, .55, .47}, .5); box_line(m, a, a + {0, 1.15, 0}, .025); for y in 0 ..< 6 do box_line(m, a + {0, .15 + f32(y) * .19, 0}, b + {0, .15 + f32(y) * .19, 0}, .007)
			case 2: q := (a + b) / 2; plant(q - {0, .15, 0}, rr(&r, 1.3, 1.9), 2, &r); plant(linalg.lerp(a, b, .1) - {0, .15, 0}, rr(&r, 1.2, 1.8), 2, &r) // hedges and hydrangea
			case: pen(m, .Wood, {.46, .42, .37}, .9); box_line(m, a, a + {0, .85, 0}, .05); box_line(m, a + {0, .7, 0}, b + {0, .7, 0}, .02)
			}
		}
	}
	// low sea wall and parapet between the line and Route 134
	for s: f32 = 4060; s < 5380; s += 3 {
		if !clear_at(s, 2.9) || !clear_at(s + 3, 2.9) do continue
		a, b := off_at(p, s, 2.9), off_at(p, s + 3, 2.9)
		a.y, b.y = ground(a.x, a.z), ground(b.x, b.z)
		m := cb(a)
		pen(m, .Concrete, {.80, .79, .75}, .8); quad(m, a - {0, .3, 0}, b - {0, .3, 0}, b + {0, .5, 0}, a + {0, .5, 0}); box_line(m, a + {0, .5, 0}, b + {0, .5, 0}, .09)
		pen(m, .Metal, {.86, .87, .86}, .4); box_line(m, a + {0, .5, 0}, a + {0, 1.05, 0}, .025); box_line(m, a + {0, 1.03, 0}, b + {0, 1.03, 0}, .025)
	}
	post :: proc(s, off: f32, key: string, face_dir: f32, w, h, y: f32, up := false) {
		p := up ? &world.up : &world.down
		q := off_at(p, s, off)
		k := p.kind[idx(p, s)]
		q.y = k == .Ground ? ground(q.x, q.z) : at(p, s).y - .5
		m := cb(q)
		pen(m, .Metal, {.6, .6, .6}, .5)
		box_line(m, q, q + {0, y + h / 2, 0}, .025)
		sign_board(m, key, q + {0, y, 0} - tan_at(p, s) * face_dir * .035, -tan_at(p, s) * face_dir, w, h, .15, false)
	}
	// speed boards where the limit changes, for both directions; kilometre posts; whistle boards
	for i in 30 ..< len(p.p) - 30 {
		if p.lim[i] != p.lim[i - 1] {
			if p.kind[i] == .Tunnel do continue
			dn, up := int(math.round(p.lim[i] * 3.6)), int(math.round(p.lim[i - 1] * 3.6))
			bs := f32(i)
			for q in plats do if bs > q.s0 - 3 && bs < q.s1 + 3 do bs = bs - q.s0 < q.s1 - bs ? q.s0 - 4 : q.s1 + 4 // clear of platforms
			post(bs, -2.15, fmt.tprintf("lim%d", dn), 1, .42, .42, 2.0); post(bs, 2.15, fmt.tprintf("lim%d", up), -1, .42, .42, 2.0)
		}
	}
	for i in 0 ..= 19 { s := f32(i) * 500; if s < p.len - 20 && s > 0 do post(s, 2.2, fmt.tprintf("km%d", i), 1, .22, .33, .75) }
	for c in world.cross do if c.road && int(c.s) % 3 == 0 && near_station(c.s - 90, 10) < 0 && c.s > 120 do post(c.s - 90, -2.2, "whistle", 1, .36, .36, 1.9)
	for st in 0 ..< 15 do for sets in 1 ..= 2 { // stopping marks beside the cab window, for two and four cars, both ways
		q := stops[st]
		c, h := (q.s0 + q.s1) / 2, f32(sets) * SET_L / 2
		key := sets == 1 ? "stop2" : "stop4"
		if st < 14 do post(st == 0 ? 3 + h * 2 : c + h, q.side_down < 0 ? f32(1.95) : -1.95, key, 1, .28, .36, 2.0)
		if st > 0 do post(st == 14 ? world.up.len - 3 - h * 2 : to_path(-1, c) - h, q.side_up < 0 ? f32(1.95) : -1.95, key, -1, .28, .36, 2.0, true)
	}
	post(at_loop_mid(2), -2.6, "signal", 1, 1.3, .26, 2.0)
}
at_loop_mid :: proc(i: int) -> f32 { l := world.loops[min(i, len(world.loops) - 1)]; return (l.a + l.b) / 2 }
