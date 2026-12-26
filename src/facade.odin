// Modelled facades for the buildings that can be seen from the line: sash windows, balconies, shop fronts,
// doors, gutters, meters and air conditioners. Farther buildings keep the drawn facade of world.frag.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "../forge"

FACADE_DIST :: f32(90) // from the line
STOREY :: f32(3)

Parked :: struct { pos, fwd, tint: vec3, kind: Vehicle, flake: f32 }
parked: [dynamic]Parked

Cladding :: enum u8 { Lap, Stucco, Panel, Rib, Board, Tile }

@(private = "file")
House :: struct {
	r:              Rng,
	far, near:      ^Builder,
	wall, wall2:    vec3,
	clad, clad2:    Cladding,
	frame, trim:    vec3,
	seed:           f32,
	floors, kind:   int,
	h:              f32,
	self:           int,
	mirror:         bool, // x runs right to left for someone facing the wall
}

polygon_has :: proc(pts: []vec2, p: vec2) -> (in_: bool) {
	j := len(pts) - 1
	for i in 0 ..< len(pts) {
		a, b := pts[i], pts[j]
		if (a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x do in_ = !in_
		j = i
	}
	return
}
in_building :: proc(p: vec2, skip := -1) -> bool {
	if len(bld_grid) == 0 do near_building(p, 0)
	k := [2]i32{i32(math.floor(p.x / 32)), i32(math.floor(p.y / 32))}
	for j in k.y - 1 ..= k.y + 1 do for i in k.x - 1 ..= k.x + 1 do for bi in bld_grid[{i, j}] do if bi != skip && polygon_has(world.bld[bi].pts, p) do return true
	return false
}

// Everything below is modelled in the wall's own space: x along the wall, y up from the floor, z outwards.
@(private = "file")
ring :: proc(b: ^Builder, x0, y0, x1, y1, t, z: f32) { // a square frame with depth
	kit(b, {x0 - t, y0 - t, 0}, {x1 + t, y0, z}); kit(b, {x0 - t, y1, 0}, {x1 + t, y1 + t, z})
	kit(b, {x0 - t, y0, 0}, {x0, y1, z}); kit(b, {x1, y0, 0}, {x1 + t, y1, z})
}
// A pane that shows a room behind it. Its size travels in the vertex colour (quarter metres of 1/255 steps).
@(private = "file")
glazing :: proc(b: ^Builder, x0, y0, x1, y1, z: f32, seed: f32, sub: u8) {
	pen(b, .Window, {(x1 - x0) / 6, (y1 - y0) / 6, 0}, seed, sub)
	quad_n(b, {{x0, y0, z}, {x1, y0, z}, {x1, y1, z}, {x0, y1, z}}, vec3{0, 0, 1}, {{0, 0}, {1, 0}, {1, 1}, {0, 1}})
}
@(private = "file")
WIN_ROOM, WIN_FROST, WIN_SHOP, WIN_PAPER :: u8(0), u8(1), u8(2), u8(3)

@(private = "file")
window :: proc(h: ^House, x, y, w, t: f32, sub: u8, grille := false) { // x centre, y sill
	x0, x1, y0, y1 := x - w / 2, x + w / 2, y, y + t
	glazing(h.far, x0, y0, x1, y1, .022, rnd(&h.r), sub)
	n := h.near
	pen(n, .Plain, h.frame, .42)
	ring(n, x0, y0, x1, y1, .045, .07)
	if w > 1.0 do kit(n, {x - .025, y0, .02}, {x + .025, y1, .062})
	if w > 2.4 do for s in ([]f32{-.25, .25}) do kit(n, {x + s * w - .02, y0, .02}, {x + s * w + .02, y1, .055})
	kit(n, {x0 - .08, y0 - .075, 0}, {x1 + .08, y0 - .04, .12})
	if t > 1.5 || rnd(&h.r) < .3 { // rolled shutter box above, its guides at the sides
		pen(n, .Plain, h.trim, .5)
		kit(n, {x0 - .09, y1 + .05, 0}, {x1 + .09, y1 + .30, .17})
		kit(n, {x0 - .10, y0, 0}, {x0 - .05, y1 + .05, .10}); kit(n, {x1 + .05, y0, 0}, {x1 + .10, y1 + .05, .10})
	} else if rnd(&h.r) < .35 { pen(n, .Plain, h.trim, .5); kit(n, {x0 - .2, y1 + .10, 0}, {x1 + .2, y1 + .14, .38}) }
	if grille {
		pen(n, .Metal, h.frame, .5)
		k := max(int(w / .11), 2)
		for i in 0 ..= k { u := math.lerp(x0, x1, f32(i) / f32(k)); kit(n, {u - .009, y0 - .04, .12}, {u + .009, y1 + .04, .135}) }
		for v in ([]f32{y0 + .06, y1 - .06}) do kit(n, {x0 - .04, v - .012, .11}, {x1 + .04, v + .012, .14})
	}
}
@(private = "file")
aircon :: proc(h: ^House, x, y, up: f32) { // outdoor unit at height y, its duct climbing to `up`
	n := h.near
	pen(n, .Plain, {.80, .79, .74}, .5)
	kit(n, {x - .39, y + .06, .10}, {x + .39, y + .62, .40})
	pen(n, .Plain, {.42, .42, .42}, .6)
	kit(n, {x - .33, y, .13}, {x - .25, y + .06, .38}); kit(n, {x + .25, y, .13}, {x + .33, y + .06, .38})
	pen(n, .Fan, {.70, .69, .65}, .6); kit(n, {x - .33, y + .09, .39}, {x + .14, y + .59, .404})
	pen(n, .Plain, h.wall * .96, .6)
	if up > y + .7 { kit(n, {x + .43, y + .2, 0}, {x + .50, up, .065}); kit(n, {x + .41, up, 0}, {x + .52, up + .10, .08}) }
}
@(private = "file")
laundry :: proc(h: ^House, x0, x1, y, z: f32) {
	n := h.near
	pen(n, .Metal, {.80, .82, .84}, .3)
	kit(n, {x0, y - .015, z - .015}, {x1, y + .015, z + .015})
	x := x0 + rr(&h.r, .1, .4)
	COL := [?]vec3{{.88, .88, .86}, {.62, .72, .82}, {.85, .70, .66}, {.32, .38, .50}, {.80, .78, .62}, {.55, .66, .55}, {.30, .29, .31}}
	for x < x1 - .3 {
		w, l := rr(&h.r, .28, .62), rr(&h.r, .45, .85)
		if x + w > x1 do break
		pen(n, .Cloth, COL[int(rnd(&h.r) * len(COL))], .9)
		s := rr(&h.r, -.05, .05)
		kit(n, {x, y - l, z + .015}, {x + w, y + .015, z + .035 + abs(s) * .2})
		x += w + rr(&h.r, .06, .35)
	}
}
@(private = "file")
balcony :: proc(h: ^House, x0, x1, y, depth: f32, style: int, posts: bool) { // y is the floor level
	n := h.near
	pen(h.far, .Concrete, {.70, .69, .66}, .85)
	box2(h.far, {x0, y - .18, 0}, {x1, y, depth})
	T :: f32(1.12)
	switch style {
	case 0: // solid, clad like the house
		pen(h.far, .Wall, h.wall2, h.seed, u8(h.clad2))
		box2(h.far, {x0, y, depth - .1}, {x1, y + T, depth}); box2(h.far, {x0, y, 0}, {x0 + .1, y + T, depth - .1}); box2(h.far, {x1 - .1, y, 0}, {x1, y + T, depth - .1})
		pen(n, .Plain, h.trim, .4); kit(n, {x0 - .02, y + T, depth - .12}, {x1 + .02, y + T + .04, depth + .02})
	case 1: // bars
		pen(n, .Plain, h.frame, .4)
		k := int((x1 - x0) / .115)
		for i in 0 ..= k { u := math.lerp(x0 + .02, x1 - .02, f32(i) / f32(k)); kit(n, {u - .01, y + .06, depth - .045}, {u + .01, y + T, depth - .025}) }
		for u in ([]f32{x0 + .02, x1 - .02}) do for i in 0 ..< int(depth / .115) { v := f32(i) * .115 + .04; kit(n, {u - .01, y + .06, v - .01}, {u + .01, y + T, v + .01}) }
	case: // frosted panels in a frame
		pen(n, .Plain, {.62, .72, .74}, .16)
		kit(n, {x0 + .03, y + .1, depth - .04}, {x1 - .03, y + T - .08, depth - .025})
		pen(n, .Plain, h.frame, .4)
		k := max(int((x1 - x0) / 1.1), 1)
		for i in 0 ..= k { u := math.lerp(x0 + .02, x1 - .02, f32(i) / f32(k)); kit(n, {u - .02, y, depth - .06}, {u + .02, y + T, depth - .01}) }
	}
	if style != 0 { kit(n, {x0, y + T, depth - .07}, {x1, y + T + .05, depth}); kit(n, {x0, y + T, 0}, {x0 + .05, y + T + .05, depth}); kit(n, {x1 - .05, y + T, 0}, {x1, y + T + .05, depth}); kit(n, {x0, y + .03, depth - .06}, {x1, y + .07, depth - .01}) }
	if posts { pen(n, .Plain, h.trim, .5); for u in ([]f32{x0 + .06, x1 - .06}) do kit(n, {u - .05, 0, depth - .11}, {u + .05, y - .18, depth - .01}) }
}
@(private = "file")
front_door :: proc(h: ^House, x: f32) {
	n := h.near
	DOORS := [?]vec3{{.30, .20, .14}, {.20, .21, .23}, {.42, .28, .18}, {.24, .30, .28}, {.55, .54, .52}}
	pen(h.far, .Planks, DOORS[int(rnd(&h.r) * len(DOORS))], .4)
	box2(h.far, {x - .45, .16, 0}, {x + .45, 2.25, .04})
	glazing(n, x + .20, .5, x + .32, 2.0, .046, rnd(&h.r), WIN_FROST)
	pen(n, .Plain, h.frame, .42); ring(n, x - .45, .16, x + .45, 2.25, .06, .09)
	pen(n, .Metal, {.7, .7, .7}, .3); kit(n, {x - .37, 1.0, .04}, {x - .34, 1.35, .09})
	pen(n, .Concrete, {.62, .61, .58}, .85); kit(n, {x - .8, -.5, 0}, {x + .8, .15, 1.0}); kit(n, {x - .8, -.5, 1.0}, {x + .8, -.01, 1.32})
	pen(n, .Plain, h.trim, .5); kit(n, {x - .85, 2.45, 0}, {x + .85, 2.56, .95})
	pen(n, .Plain, {.2, .2, .21}, .4); kit(n, {x + .62, 1.3, 0}, {x + .72, 1.5, .03})
	pen(n, .Light, {1, .86, .62}, .4); kit(n, {x + .60, 1.95, .02}, {x + .74, 2.15, .12})
	{ q := n.xf * vec4{x + .67, 2.0, .45, 1}; append(&lamps, Lamp{q.xyz, {.55, .46, .32}, 5, false}) }
	for i in 0 ..< int(rnd(&h.r) * 4) { // pots by the step
		u, v := x - 1.0 - f32(i) * .34, rr(&h.r, .18, .4)
		pen(n, .Plain, i % 2 == 0 ? vec3{.52, .29, .20} : vec3{.68, .67, .63}, .8)
		kit(n, {u - .12, -.05, v - .12}, {u + .12, .24, v + .12})
		q := n.xf * vec4{u, .18, v, 1}
		plant(q.xyz, rr(&h.r, .30, .55), 2, &h.r)
	}
}
@(private = "file")
shop_front :: proc(h: ^House, L: f32) {
	n := h.near
	x0, x1 := f32(.35), L - .35
	if x1 - x0 < 1.6 do return
	if rnd(&h.r) < .22 { // closed: a rolled-down shutter
		pen(h.far, .Rolled, {.62, .64, .62}, h.seed); box2(h.far, {x0, .05, 0}, {x1, 2.45, .05})
	} else {
		glazing(h.far, x0, .28, x1, 2.4, .03, rnd(&h.r), WIN_SHOP)
		pen(n, .Plain, h.frame, .4)
		ring(n, x0, .28, x1, 2.4, .06, .09)
		k := max(int((x1 - x0) / 1.0), 1)
		for i in 1 ..< k { u := math.lerp(x0, x1, f32(i) / f32(k)); kit(n, {u - .025, .28, .02}, {u + .025, 2.4, .08}) }
		if rnd(&h.r) < .4 { // noren over the door
			c := forge.pick(int(h.seed * 2.99), vec3{.16, .22, .42}, vec3{.55, .16, .12}, vec3{.86, .83, .74})
			u := x0 + 1.0
			for i in 0 ..< 4 { pen(n, .Cloth, c, .9); a := u + f32(i) * .42; kit(n, {a, 1.72, .15}, {a + .40, 2.3, .165}) }
		}
	}
	AW := [?]vec3{{.62, .16, .13}, {.13, .36, .25}, {.16, .25, .48}, {.72, .52, .16}, {.45, .42, .38}}
	aw := AW[int(rnd(&h.r) * len(AW))]
	if rnd(&h.r) < .7 { // striped awning
		k := int((x1 - x0) / .4)
		for i in 0 ..< k {
			a, b := math.lerp(x0, x1, f32(i) / f32(k)), math.lerp(x0, x1, f32(i + 1) / f32(k))
			pen(h.far, .Cloth, i % 2 == 0 ? aw : vec3{.84, .82, .76}, .9)
			quad(h.far, {a, 2.85, .05}, {b, 2.85, .05}, {b, 2.42, 1.15}, {a, 2.42, 1.15}); quad(h.far, {a, 2.42, 1.15}, {b, 2.42, 1.15}, {b, 2.24, 1.16}, {a, 2.24, 1.16})
		}
	}
	pen(h.far, .Plain, aw * .55 + .06, .5); box2(h.far, {x0, 2.88, 0}, {x1, 3.45, .14})
	if x1 - x0 > 2 { // the name in the middle of the fascia
		uv := sign_uv(fmt.tprintf("shop%d", int(rnd(&h.r) * f32(len(SHOPS)))))
		if h.mirror do uv.x, uv.z = uv.z, uv.x
		pen(h.far, .Sign, 1, .6)
		c := (x0 + x1) / 2
		quad(h.far, {c - .16, 2.90, .15}, {c + .16, 2.90, .15}, {c + .16, 3.43, .15}, {c - .16, 3.43, .15}, {uv.x, uv.w}, {uv.z, uv.y})
	}
	if rnd(&h.r) < .45 { // vending machine against the wall
		VM := [?]vec3{{.78, .10, .08}, {.88, .89, .88}, {.10, .24, .56}}
		u := x1 - .6
		pen(n, .Plain, VM[int(rnd(&h.r) * 2.99)], .35); kit(n, {u - .5, .0, .12}, {u + .5, 1.83, .80})
		pen(n, .Light, {.86, .93, 1}, .10); kit(n, {u - .42, .86, .79}, {u + .42, 1.72, .806})
		CAN := [?]vec3{{.7, .2, .15}, {.2, .45, .25}, {.85, .65, .2}, {.2, .3, .6}, {.9, .9, .88}, {.35, .2, .12}}
		for r in 0 ..< 3 do for q in 0 ..< 8 { pen(n, .Plain, CAN[int(rnd(&h.r) * len(CAN))], .4); a := u - .38 + f32(q) * .096; v := .94 + f32(r) * .27; kit(n, {a, v, .80}, {a + .06, v + .16, .815}) }
		pen(n, .Plain, {.08, .08, .09}, .5); kit(n, {u - .3, .22, .79}, {u + .3, .42, .806})
	}
}

// Dresses one building; the caller has worked out its polygon, colours and height.
facade_build :: proc(self: int, bd: ^Building, wall: vec3, kind, floors: int, base, height, area: f32, road_side: proc(p: vec2) -> f32) {
	r := Rng{bd.seed * 2246822519 | 1}
	rnd(&r); rnd(&r)
	c: vec2
	for p in bd.pts do c += p
	c /= f32(len(bd.pts))
	h := House{r = r, far = cb({c.x, 0, c.y}, .Far), wall = wall, seed = rnd(&r), floors = floors, kind = kind, h = height, self = self, mirror = area > 0}
	h.near = cb({c.x, 0, c.y}, .Near)
	h.r = r
	FR := [?]vec3{{.17, .13, .11}, {.13, .13, .14}, {.70, .71, .71}, {.84, .84, .82}}
	h.frame = FR[int(rnd(&h.r) * len(FR))]
	h.trim = rnd(&h.r) < .6 ? vec3{.80, .79, .75} : h.frame
	h.clad = kind == 1 ? (h.seed < .5 ? .Tile : .Stucco) : kind == 3 ? .Stucco : Cladding(int(h.seed * 4.99))
	h.clad2, h.wall2 = h.clad, h.wall
	if h.clad == .Board do h.wall = {.27, .19, .14}
	if h.clad == .Rib do h.wall = h.seed < .7 ? vec3{.26, .29, .33} : vec3{.62, .62, .58}
	h.wall2 = h.wall
	if kind == 0 && floors > 1 && rnd(&h.r) < .5 { h.wall2 = WALLS[int(rnd(&h.r) * len(WALLS))]; h.clad2 = Cladding(int(rnd(&h.r) * 2.99)) }
	n := len(bd.pts)
	flip: f32 = area > 0 ? 1 : -1
	face :: proc(p, q: vec2, flip: f32) -> (d, o: vec2, l: f32) { d = q - p; l = linalg.length(d); d /= max(l, 1e-4); o = vec2{d.y, -d.x} * flip; return }
	// the front looks to the road, the sunny side to the sea
	front, sunny := -1, -1
	fb, sb := f32(1e9), f32(-1e9)
	for i in 0 ..< n {
		p, q := bd.pts[i], bd.pts[(i + 1) % n]
		_, o, l := face(p, q, flip)
		if l < 1.8 do continue
		m := (p + q) / 2
		if in_building(m + o * 1.0, self) do continue
		if e := road_side(m + o * .8) - min(l, 6) * .15; e < fb { fb = e; front = i }
		if e := (o.y + .15) * min(l, 12); e > sb { sb = e; sunny = i }
	}
	if front >= 0 && kind != 3 && rnd(&h.r) < .62 { // a car on the forecourt
		p, q := bd.pts[front], bd.pts[(front + 1) % n]
		d, o, l := face(p, q, flip)
		nose_in := rnd(&h.r) < .5
		c := linalg.lerp(p, q, rr(&h.r, .3, .7)) + o * (nose_in ? 3.0 : 1.7)
		f := nose_in ? o : d
		s := vec2{-f.y, f.x}
		ok := l > 3
		for e in ([][2]f32{{2, .95}, {2, -.95}, {-2, .95}, {-2, -.95}, {0, 0}}) {
			g := c + f * e.x + s * e.y
			if road_side(g) < .25 || in_building(g) do ok = false
			if t, _, near := near_track(g.x, g.y); near && t < 4.6 do ok = false
			if abs(ground(g.x, g.y) - ground(c.x, c.y)) > .35 do ok = false
		}
		if ok { append(&parked, Parked{{c.x, ground(c.x, c.y), c.y}, {f.x, 0, f.y}, 1, .N_Box, 0}); q := &parked[len(parked) - 1]; q.kind, q.tint, q.flake = vehicle_pick(&h.r, false) }
	}
	for i in 0 ..< n {
		p, q := bd.pts[i], bd.pts[(i + 1) % n]
		d, o, L := face(p, q, flip)
		if L < .05 do continue
		m := mat4{d.x, 0, o.x, p.x, 0, 1, 0, base, d.y, 0, o.y, p.y, 0, 0, 0, 1}
		h.far.xf, h.near.xf = m, m
		foot := min(bd.y0, base) - base - 1.2
		// cladding, storey by storey where it changes
		split := h.wall2 != h.wall || h.clad2 != h.clad
		y1 := split ? STOREY : height
		pen(h.far, .Wall, h.wall, h.seed, u8(h.clad)); quad(h.far, {0, .38, 0}, {L, .38, 0}, {L, y1, 0}, {0, y1, 0}, {0, .38}, {L, y1})
		if split { pen(h.far, .Wall, h.wall2, h.seed, u8(h.clad2)); quad(h.far, {0, y1, 0}, {L, y1, 0}, {L, height, 0}, {0, height, 0}, {0, y1}, {L, height}) }
		pen(h.far, .Concrete, {.60, .59, .56}, .85); quad(h.far, {0, foot, .02}, {L, foot, .02}, {L, .38, .02}, {0, .38, .02})
		mid := (p + q) / 2
		if L < .9 || in_building(mid + o * .55, self) do continue // nothing to see in a party wall
		pen(h.near, .Plain, h.trim, .55)
		if floors > 1 && (split || rnd(&h.r) < .5) do kit(h.near, {0, STOREY - .07, 0}, {L, STOREY + .07, .03})
		if L > 4 { // downpipe with its brackets
			u := rnd(&h.r) < .5 ? f32(.12) : L - .12
			pen(h.near, .Plain, h.trim * .9, .45); kit(h.near, {u - .033, foot + 1, .035}, {u + .033, height - .1, .10})
			for v: f32 = .8; v < height; v += 1.4 do kit(h.near, {u - .05, v, 0}, {u + .05, v + .03, .11})
		}
		if kind == 3 { // temple hall: posts, a rail and paper screens
			k := max(int(L / 1.9), 1)
			for j in 0 ..= k { u := L * f32(j) / f32(k); pen(h.far, .Wood, {.32, .24, .18}, .8); box2(h.far, {u - .11, -.4, 0}, {u + .11, height, .12}, false); if j < k do glazing(h.far, u + .16, .55, L * f32(j + 1) / f32(k) - .16, min(2.5, height - .4), .03, rnd(&h.r), WIN_PAPER) }
			pen(h.far, .Wood, {.32, .24, .18}, .8); for v in ([]f32{.42, min(2.6, height - .3)}) do box2(h.far, {0, v - .07, 0}, {L, v + .07, .10})
			continue
		}
		if L < 1.7 do continue
		is_front, is_sunny := i == front, i == sunny
		if kind == 2 && is_front do shop_front(&h, L)
		door_x: f32 = -9
		if kind == 0 && is_front && L > 2.6 { door_x = L * rr(&h.r, .2, .8); door_x = clamp(door_x, 1.1, L - 1.1); front_door(&h, door_x) }
		bay := kind == 1 ? rr(&h.r, 2.9, 3.5) : rr(&h.r, 2.1, 3.1)
		k := max(int(L / bay), 1)
		style := int(h.seed * 2.99)
		for f in 0 ..< floors {
			y := f32(f) * STOREY
			if y + 2.5 > height do break
			if kind == 2 && f == 0 && is_front do continue
			long := (kind == 1 && is_sunny && f > 0) || (kind != 1 && is_sunny && f == 1 && L > 3 && h.seed > .25)
			b0, b1 := f32(0), L
			if long {
				if kind != 1 { b0 = L * rr(&h.r, .04, .3); b1 = min(b0 + rr(&h.r, 2.8, 5.4), L - .1) }
				dep: f32 = kind == 1 ? 1.35 : 1.05
				if b1 - b0 > 2 && !in_building(p + d * ((b0 + b1) / 2) + o * (dep + .3), self) {
					balcony(&h, b0 + .05, b1 - .05, y, dep, style, kind != 1 && rnd(&h.r) < .5)
					if rnd(&h.r) < .6 do laundry(&h, b0 + .3, min(b1 - .3, b0 + 3.6), y + 1.95, dep * .62)
					if kind == 1 do for j in 1 ..< k { u := L * f32(j) / f32(k); pen(h.near, .Plain, {.80, .80, .77}, .7); kit(h.near, {u - .02, y, .05}, {u + .02, y + 2.1, dep - .12}) }
				} else do long = false
			}
			for j in 0 ..< k {
				u := L * (f32(j) + .5) / f32(k) + (kind == 0 ? rr(&h.r, -.25, .25) : 0)
				if f == 0 && abs(u - door_x) < 1.9 do continue
				if u < .55 || u > L - .55 do continue
				room := min(u - .3, L - u - .3) * 2
				e := rnd(&h.r)
				if long && u > b0 + .8 && u < b1 - .8 { window(&h, u, y + .12, min(room, kind == 1 ? 2.3 : 1.75), 1.98, WIN_ROOM); if kind == 1 && e < .5 { h.near.xf = m * translate({0, y, .2}); aircon(&h, u - 1.1, 0, 0); h.near.xf = m }; continue }
				switch {
				case is_sunny && f == 0 && e < .75: window(&h, u, .45, min(room, 1.75), 1.75, WIN_ROOM)
				case e < .16:
				case e < .48: window(&h, u, y + 1.35, min(room, e < .32 ? .55 : .8), rnd(&h.r) < .5 ? .55 : .9, WIN_FROST, f == 0 || rnd(&h.r) < .3)
				case: window(&h, u, y + .95, min(room, 1.68), 1.12, WIN_ROOM, f == 0 && rnd(&h.r) < .3)
				}
				if f == 0 && rnd(&h.r) < .32 do aircon(&h, u + (rnd(&h.r) < .5 ? f32(-.2) : .3), clamp(ground((p + d * u).x + o.x * .3, (p + d * u).y + o.y * .3) - base, -1.2, .8), rnd(&h.r) < .5 && floors > 1 ? 5.2 : 2.4)
				if rnd(&h.r) < .3 { // extractor hood and the grime below it
					v := y + 2.45
					pen(h.near, .Metal, {.72, .73, .73}, .5); kit(h.near, {u + bay * .38 - .1, v - .1, 0}, {u + bay * .38 + .1, v + .1, .12})
				}
			}
		}
		if rnd(&h.r) < .55 { // electricity meter and its conduit
			u := L - .45
			pen(h.near, .Plain, {.62, .63, .62}, .5); kit(h.near, {u - .11, 1.55, 0}, {u + .11, 1.95, .13}); pen(h.near, .Plain, {.12, .13, .13}, .1); kit(h.near, {u - .07, 1.76, .13}, {u + .07, 1.90, .15})
			pen(h.near, .Plain, {.55, .55, .53}, .6); kit(h.near, {u - .013, 1.95, 0}, {u + .013, height - .2, .035})
		}
	}
	h.far.xf, h.near.xf = 1, 1
}

// Rainwater goods, soffits, aerials and panels on a pitched roof. a-b and c-d are the long eaves.
roof_dress :: proc(r: ^Rng, near, far: ^Builder, a, b, c, d, r0, r1: vec3, wall: vec3, temple: bool) {
	pen(far, .Plain, temple ? vec3{.40, .30, .22} : vec3{.74, .73, .70}, .8)
	dn := vec3{0, .13, 0}
	quad(far, a - dn, b - dn, c - dn, d - dn) // soffit
	if temple do return
	pen(near, .Plain, rnd(r) < .5 ? vec3{.30, .25, .22} : vec3{.80, .79, .75}, .45)
	out := linalg.normalize0((a + b) / 2 - (c + d) / 2) * .07
	out.y = 0
	tube(near, a + out - {0, .05, 0}, b + out - {0, .05, 0}, .06, .06, 6, false); tube(near, c - out - {0, .05, 0}, d - out - {0, .05, 0}, .06, .06, 6, false)
	ridge := r1 - r0
	if linalg.length(ridge) > 1.2 {
		if rnd(r) < .45 { // television aerial, stayed
			p := linalg.lerp(r0, r1, rr(r, .2, .8))
			pen(near, .Metal, {.66, .67, .68}, .5)
			rod(near, p, p + {0, 1.9, 0}, .016, 5)
			u := linalg.normalize(ridge)
			box_line(near, p + {0, 1.75, 0} - u * .6, p + {0, 1.75, 0} + u * .6, .010)
			s := vec3{-u.z, 0, u.x}
			for i in 0 ..< 6 { q := p + {0, 1.75, 0} + u * (f32(i) * .19 - .57); box_line(near, q - s * (.22 + f32(i) * .02), q + s * (.22 + f32(i) * .02), .005) }
		}
		if rnd(r) < .16 { // photovoltaic panels laid on one slope
			e0, e1 := a, b
			n := normal_of(a, b, r1)
			if n.y < 0 do n = -n
			P :: proc(e0, e1, t0, t1: vec3, u, v: f32, n: vec3) -> vec3 { return linalg.lerp(linalg.lerp(e0, e1, u), linalg.lerp(t0, t1, u), v) + n * .09 }
			for v in 0 ..< 2 do for u in 0 ..< 4 {
				u0, v0 := .20 + f32(u) * .15, .20 + f32(v) * .32
				pen(near, .Plain, {.05, .07, .13}, .10); quad(near, P(e0, e1, r0, r1, u0, v0, n), P(e0, e1, r0, r1, u0 + .145, v0, n), P(e0, e1, r0, r1, u0 + .145, v0 + .31, n), P(e0, e1, r0, r1, u0, v0 + .31, n))
			}
		}
	}
}
