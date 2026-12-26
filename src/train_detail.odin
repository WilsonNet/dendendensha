// The detailed train: body, driver's cab, saloon, roof, underframe and bogies. Car space as in train_model.odin.
package enoden

import "../forge"
import "core:fmt"
import "core:math"
import "core:math/linalg"

// Plan of the driving end by arc length from the centre line: a shallow arc running into tight corners.
FR_R :: f32(3.5)
FR_C :: f32(.24)
FR_TH :: f32(.30532)
FR_U1 :: FR_R * FR_TH
FR_END :: FR_U1 + FR_C * (math.PI / 2 - FR_TH)
FR_DROP :: f32(.3902) // the straight side starts this far behind the nose
front_plan :: proc(u: f32) -> (x, z, nx, nz: f32) {
	a := abs(u)
	sg: f32 = u < 0 ? -1 : 1
	if a <= FR_U1 { th := a / FR_R; return sg * FR_R * math.sin(th), CAR_L - FR_R * (1 - math.cos(th)), sg * math.sin(th), math.cos(th) }
	th := min(FR_TH + (a - FR_U1) / FR_C, math.PI / 2)
	x = FR_R * math.sin(FR_TH) + FR_C * (math.sin(th) - math.sin(FR_TH))
	z = CAR_L - FR_R * (1 - math.cos(FR_TH)) - FR_C * (math.cos(FR_TH) - math.cos(th))
	return sg * x, z, sg * math.sin(th), math.cos(th)
}
fz :: proc(x: f32) -> f32 { a := min(abs(x), 1.0522); return CAR_L - FR_R + math.sqrt(FR_R * FR_R - a * a) }
side_at :: proc(m: Smap, u, v, off: f32) -> (p, n: vec3) { return {m.sx * (CAR_W + off), v, u}, {m.sx, 0, 0} }
nose_at :: proc(m: Smap, u, v, off: f32) -> (p, n: vec3) { x, z, nx, nz := front_plan(u); return {x + nx * off, v, z + nz * off - m.rake * max(v - 1.9, 0)}, linalg.normalize(vec3{nx, m.rake * nz, nz}) }
leaf_at :: proc(m: Smap, u, v, off: f32) -> (p, n: vec3) { return {off, v, u}, {1, 0, 0} }
CAB_X :: f32(.10)  // the driver sits behind the centre window
CAB_BACK :: CAR_L - f32(1.72)
DESK_Y :: f32(1.70)
// Instrument panel frame: x to the driver's right, y up the slope, z towards the driver.
PANEL_O :: vec3{CAB_X, 1.865, CAR_L - .47}
panel_mat :: proc() -> mat4 { u := linalg.normalize(vec3{0, .255, .13}); n := linalg.normalize(vec3{0, .13, -.255}); return mat4{-1, u.x, n.x, PANEL_O.x, 0, u.y, n.y, PANEL_O.y, 0, u.z, n.z, PANEL_O.z, 0, 0, 0, 1} }
DIALS := [4]vec4{{0, .012, .100, 0}, {-.232, .006, .080, 1}, {.198, .030, .060, 2}, {.345, .030, .060, 3}} // x, y, radius, picture
DIAL_KEY := [4]string{"speedo", "press", "amp", "volt"}
LAMP_POS :: proc(i: int) -> vec3 { return {.150 + f32(i) * .0475, -.082, .004} }
WATCH_POS :: vec3{-.405, .012, .004}
MC_POS :: vec3{CAB_X + .40, DESK_Y + .075, CAR_L - .76}  // master controller, left hand
BV_POS :: vec3{CAB_X - .37, DESK_Y + .105, CAR_L - .78}  // brake valve, right hand

Style :: struct { win: []RR, wide: bool, glass_n: int }

front_windows :: proc(style: int) -> []RR {
	@(static) w0 := [3]RR{{-1.03, -.545, 1.92, 2.80, .05}, {-.475, .475, 1.92, 2.80, .05}, {.545, 1.03, 1.92, 2.80, .05}}
	@(static) w1 := [1]RR{{-1.17, 1.17, 1.80, 2.92, .15}}
	@(static) w2 := [1]RR{{-1.20, 1.20, 1.70, 3.00, .10}}
	@(static) w3 := [1]RR{{-1.15, 1.15, 1.78, 2.86, .13}}
	switch style { case 0: return w0[:]; case 1: return w1[:]; case 2: return w2[:] }
	return w3[:]
}

// ---------------------------------------------------------------- body shell
@(private = "file")
shell :: proc(b: ^Builder, L: Livery, no: string) {
	ZB :: f32(.32)
	Z1 := CAR_L - FR_DROP
	SK :: f32(.80)
	dark := vec3{.035, .035, .035}
	frame: vec3 = {.80, .81, .80}
	DOORS := [2][2]f32{{2.0, 3.24}, {8.55, 9.79}}
	for sx in ([]f32{-1, 1}) {
		m := Smap{side_at, sx, 0, sx < 0}
		holes := make([dynamic]RR, context.temp_allocator)
		wins := make([dynamic]RR, context.temp_allocator)
		append(&wins, RR{.50, 1.84, SILL, HEAD - .02, .055})
		for i in 0 ..< 5 { w := f32((8.55 - 3.24 - .13 * 6) / 5.0); a := 3.24 + .13 + f32(i) * (w + .13); append(&wins, RR{a, a + w, SILL, HEAD - .02, .055}) }
		append(&wins, RR{10.98, 11.58, SILL, HEAD - .02, .055})
		crew := RR{10.20, 10.72, SK + .10, HEAD + .08, .05}
		append(&wins, RR{10.27, 10.65, SILL, HEAD - .06, .045})
		for w in wins do append(&holes, w)
		for d in DOORS do append(&holes, RR{d[0], d[1], FLOOR, HEAD + .06, .03})
		bands := []Band{{SK, SILL - .10, L.lower}, {SILL - .10, SILL - .055, L.line}, {SILL - .055, HEAD + .02, L.belt}, {HEAD + .02, EAVE, L.upper}}
		skin(b, m, ZB, Z1, bands, holes[:], 0, .Enamel, .5)
		// lining with the same openings
		liner := []Band{{FLOOR, SILL - .16, L.wood ? vec3{.62, .50, .34} : vec3{.80, .76, .66}}, {SILL - .16, EAVE + .10, {.90, .885, .82}}}
		skin(b, m, ZB, Z1, liner, holes[:], -.075, .Interior, 0)
		for w, wi in wins {
			pen(b, .Plain, {.55, .55, .53}, .5); reveal(b, m, w, 0, -.075)
			pen(b, .Plain, dark, .55); gasket(b, m, w, .001, .011)
			fr := L.wood && wi < 6 ? vec3{.45, .325, .21} : frame
			pen(b, L.wood && wi < 6 ? Mat.Wood : Mat.Brushed, fr, .3); trim(b, m, w, -.032, -.026, .012); trim(b, m, rr_grow(w, .035), -.05, -.080)
			if wi < 6 { // two-part sash: rail, catches, upper pane set outside the lower
				y := math.lerp(w.v0, w.v1, f32(.52))
				a, _ := smap(m, w.u0, y, -.03); c, _ := smap(m, w.u1, y, -.03)
				rbox2(b, a - {.010, .016, 0}, c + {.010, .016, 0}, .005)
				for t in ([]f32{.12, .88}) { pen(b, .Brushed, {.75, .74, .70}, .2); q := linalg.lerp(a, c, t) - {sx * .02, 0, 0}; rbox(b, q, {.008, .010, .028}, .003); rbox(b, q - {sx * .010, -.012, 0}, {.004, .012, .008}, .002) }
				up, dn := w, w
				up.v0, dn.v1 = y, y
				pen(b, .Glass, 1, 0); pane(b, m, up, -.028); pane(b, m, dn, -.040)
				if wi % 2 == 1 { pen(b, .Interior, {.86, .84, .74}, 0); x := sx * (CAR_W - .082); rbox2(b, {x - .012, w.v1 - .02, w.u0 + .01}, {x + .012, w.v1 + .02, w.u1 - .01}, .01) } // roller blind
			} else { pen(b, .Glass, 1, 0); pane(b, m, w, -.034) }
		}
		// doorways: jambs, treads, guide rail, side lamp
		for d in DOORS {
			h := RR{d[0], d[1], FLOOR, HEAD + .06, .03}
			pen(b, .Brushed, {.62, .62, .60}, .5); reveal(b, m, h, 0, -.075)
			pen(b, .Plain, dark, .6); gasket(b, m, h, .001, .009)
			rbox2(b, {sx * (CAR_W - .06), FLOOR - .055, d[0] + .02}, {sx * (CAR_W + .075), FLOOR - .012, d[1] - .02}, .008)
			pen(b, .Brushed, {.70, .69, .66}, .5); for i in 0 ..< 5 { x := sx * (CAR_W - .035 + f32(i) * .022); rbox2(b, {x - .004, FLOOR - .014, d[0] + .03}, {x + .004, FLOOR - .006, d[1] - .03}, .002) }
			decal(b, m, "cock", d[1] + .10, SILL - .25, .20, .057, .003)
			pen(b, .Interior, {.80, .79, .73}, 0); rbox2(b, {sx * (CAR_W - .30), HEAD + .10, d[0] - .06}, {sx * (CAR_W - .08), HEAD + .33, d[1] + .06}, .015) // door engine cover
			{ q := sign_uv("route"); x := sx * (CAR_W - .304); zc := (d[0] + d[1]) / 2; pen(b, .Sign, 1, .12); z0, z1 := zc - .62 * sx, zc + .62 * sx; quad(b, {x, HEAD + .13, z0}, {x, HEAD + .13, z1}, {x, HEAD + .30, z1}, {x, HEAD + .30, z0}, {q.x, q.w}, {q.z, q.y}) }
		}
		// side lamps that show open doors
		for z in ([]f32{8.40, 3.40}) { p, n := smap(m, z, EAVE - .10, 0); pen(b, .Plain, {.20, .20, .20}, .4); lathe(b, p, n, {{.045, 0}, {.045, .02}, {.032, .028}}, 16); pen(b, .Light, {1, .16, .05}, .5, 5); lathe(b, p + n * .02, n, {{.032, 0}, {.028, .022}, {.014, .034}, {0, .037}}, 14, true) }
		// crew door: seam, handle, rails, step
		pen(b, .Plain, dark, .7); gasket(b, m, crew, .0005, .005)
		pen(b, .Brushed, {.82, .81, .78}, .15)
		for z in ([]f32{10.12, 10.80}) { a, _ := smap(m, z, 1.25, .045); c, _ := smap(m, z, 2.15, .045); p, _ := smap(m, z, 1.25, 0); q, _ := smap(m, z, 2.15, 0); pipe(b, {p, linalg.lerp(p, a, .7), a + {0, .03, 0}, linalg.lerp(a, c, .5), c - {0, .03, 0}, linalg.lerp(q, c, .7), q}, .012, 8); lathe(b, p, {sx, 0, 0}, {{.026, 0}, {.024, .006}, {.012, .010}}, 12); lathe(b, q, {sx, 0, 0}, {{.026, 0}, {.024, .006}, {.012, .010}}, 12) }
		{ p, n := smap(m, 10.63, 1.68, 0); rbox(b, p + n * .006, {.006, .05, .022}, .004); pipe(b, {p + n * .008, p + n * .042, p + n * .046 - {0, 0, .03}, p + n * .046 - {0, 0, .10}}, .008, 7) }
		// lettering
		decal(b, m, fmt.tprintf("big%s", no), 6.0, 1.42, .52, .195, .003)
		decal(b, m, "emblem2", 7.55, 1.40, .36, .36, .003)
		decal(b, m, "stencil", 1.15, .99, .46, .106, .003)
		if L.style == 3 { pen(b, .Brushed, {.80, .64, .28}, .25); for r in ([]RR{{3.42, 8.38, .98, 1.68, .10}, {.45, 1.88, .98, 1.68, .10}, {9.95, 11.65, .98, 1.68, .10}}) { trim(b, m, r, .010, .003); trim(b, m, rr_grow(r, -.035), .004, .003) } }
		// body details: rain strip, drip mouldings over openings, solebar, jacking pads
		pen(b, .Enamel, L.upper * .92, .5); { a, _ := smap(m, ZB, EAVE - .015, .012); c, _ := smap(m, Z1 - .02, EAVE - .015, .012); rbox2(b, a - {.010, .010, 0}, c + {.010, .010, 0}, .006) }
		pen(b, .Under, {.16, .15, .14}, .6); rbox2(b, {sx * (CAR_W - .10), SK - .10, ZB + .05}, {sx * (CAR_W - .015), SK + .005, Z1 - .05}, .012)
		for z in ([]f32{1.75, 7.45, 10.6}) { rbox2(b, {sx * (CAR_W - .12), SK - .16, z - .09}, {sx * (CAR_W - .01), SK - .09, z + .09}, .01) }
		if L.wood do for z := f32(.6); z < 11.7; z += .32 { p, n := smap(m, z, SK + .035, 0); pen(b, .Enamel, L.lower, .5); lathe(b, p, n, {{.011, 0}, {.008, .005}, {0, .007}}, 8, true) }
	}
	// ---- roof
	N :: 26
	roof :: proc(k: int) -> (p, n: vec2) { a := f32(k) / N * math.PI; e :: proc(a: f32) -> vec2 { return {math.cos(a) * CAR_W, EAVE + math.pow(max(math.sin(a), 0), .72) * .46} }; p = e(a); q := e(min(a + .02, math.PI)) - e(max(a - .02, 0)); n = linalg.normalize(vec2{q.y, -q.x}); if n.y < 0 do n = -n; return }
	for k in 0 ..< N {
		p, pn := roof(k); q, qn := roof(k + 1)
		for j in 0 ..< 26 { z0, z1 := math.lerp(ZB, Z1, f32(j) / f32(26)), math.lerp(ZB, Z1, f32(j + 1) / f32(26))
			pen(b, .Enamel, k < 2 || k >= N - 2 ? L.upper : L.roof, .5, k < 2 || k >= N - 2 ? 0 : 1)
			quad_n(b, {{p.x, p.y, z0}, {p.x, p.y, z1}, {q.x, q.y, z1}, {q.x, q.y, z0}}, {{pn.x, pn.y, 0}, {pn.x, pn.y, 0}, {qn.x, qn.y, 0}, {qn.x, qn.y, 0}}, {{p.x, z0}, {p.x, z1}, {q.x, z1}, {q.x, z0}}) }
		pen(b, .Interior, {.93, .925, .89}, 0)
		if k > 0 && k < N - 1 do for j in 0 ..< 12 { z0, z1 := math.lerp(ZB, CAB_BACK, f32(j) / 12), math.lerp(ZB, CAB_BACK, f32(j + 1) / 12); s := vec2{.93, .975}; quad_n(b, {{p.x * s.x, p.y * s.y, z0}, {p.x * s.x, p.y * s.y, z1}, {q.x * s.x, q.y * s.y, z1}, {q.x * s.x, q.y * s.y, z0}}, vec3{-pn.x, -pn.y, 0}, {{p.x, z0}, {p.x, z1}, {q.x, z1}, {q.x, z0}}) }
		// dome down to the nose
		pen(b, .Enamel, L.upper, .5)
		H :: 7
		dome :: proc(k, h: int, rake: f32) -> vec3 { p, _ := roof(k); f := f32(h) / H * math.PI / 2; x := p.x; z0 := abs(x) < 1.0522 ? fz(x) : CAR_L - .1612 - math.sqrt(max(FR_C * FR_C - (abs(x) - (CAR_W - FR_C)) * (abs(x) - (CAR_W - FR_C)), 0)) * 0 - (FR_C * .954 - math.sqrt(max(FR_C * FR_C - math.pow(max(abs(x) - (CAR_W - FR_C), 0), 2), 0))); z1 := CAR_L - .62; return {x, math.lerp(EAVE, p.y, math.sin(f)), math.lerp(z0 - rake * (EAVE - 1.9), z1, 1 - math.cos(f))} }
		dn :: proc(k, h: int, rake: f32) -> vec3 { a, c := dome(max(k - 1, 0), h, rake), dome(min(k + 1, N), h, rake); d, e := dome(k, max(h - 1, 0), rake), dome(k, min(h + 1, H), rake); n := linalg.normalize0(linalg.cross(c - a, e - d)); if n.y + n.z < 0 do n = -n; return n }
		for h in 0 ..< H do quad_n(b, {dome(k, h, L.rake), dome(k + 1, h, L.rake), dome(k + 1, h + 1, L.rake), dome(k, h + 1, L.rake)}, {dn(k, h, L.rake), dn(k + 1, h, L.rake), dn(k + 1, h + 1, L.rake), dn(k, h + 1, L.rake)}, {{f32(k) * .1, f32(h) * .1}, {f32(k + 1) * .1, f32(h) * .1}, {f32(k + 1) * .1, f32(h + 1) * .1}, {f32(k) * .1, f32(h + 1) * .1}})
		pen(b, .Plain, {.14, .14, .14}, .8); quad(b, {p.x, p.y, ZB}, {q.x, q.y, ZB}, {q.x, EAVE, ZB}, {p.x, EAVE, ZB})
	}
	// roof furniture: running boards, conduit, cable, ventilators, whistle, aerial
	pen(b, .Wood, {.42, .40, .36}, .9)
	for sx in ([]f32{-1, 1}) do for i in 0 ..< 2 { x := sx * (.62 + f32(i) * .13); y := EAVE + math.pow(math.sqrt(1 - x * x / (CAR_W * CAR_W)), .72) * .46 + .045; rbox2(b, {x - .055, y - .010, 5.0}, {x + .055, y + .012, 9.2}, .005) }
	pen(b, .Under, {.30, .30, .29}, .5)
	pipe(b, {{.30, 3.60, 8.0}, {.30, 3.605, 6.4}, {.34, 3.60, 5.6}, {.34, 3.60, 1.0}, {.40, 3.52, .5}, {.44, 3.40, .34}}, .022, 8)
	for z := f32(1.2); z < 7.8; z += .75 do rbox(b, {.335, 3.585, z}, {.045, .014, .018}, .004)
	pipe(b, {{-.28, 3.60, 7.8}, {-.30, 3.605, 6.0}, {-.30, 3.60, 1.2}, {-.38, 3.50, .4}}, .014, 7)
	for z in ([]f32{1.0, 6.05, 10.2}) { pen(b, .Enamel, L.roof * .95, .5, 1); rbox(b, {0, 3.61, z}, {.20, .05, .17}, .03); pen(b, .Plain, {.05, .05, .05}, .9); for q in 0 ..< 4 do rbox(b, {0, 3.585 + f32(q) * .018, z + .171}, {.16, .004, .003}, .001) }
	pen(b, .Brushed, {.72, .60, .32}, .3); for q in 0 ..< 2 do lathe(b, {.10 + f32(q) * .09, 3.60, CAR_L - .95}, {0, .12, 1}, {{.012, 0}, {.014, .10}, {.022, .16}, {.040, .21}, {.036, .212}, {.018, .17}, {0, .16}}, 16, true)
	pen(b, .Plain, {.12, .12, .12}, .4); lathe(b, {-.35, 3.55, CAR_L - 1.25}, {0, 1, 0}, {{.05, 0}, {.045, .02}, {.012, .035}, {.006, .30}, {0, .302}}, 12)
	// ---- gangway end and bellows
	pen(b, .Enamel, L.lower * .9, .5)
	for sx in ([]f32{-1, 1}) { rbox2(b, {sx * .52, SK, ZB - .012}, {sx * CAR_W, EAVE + .02, ZB + .012}, .004); pen(b, .Interior, {.86, .85, .79}, 0); rbox2(b, {sx * .56, FLOOR, ZB + .014}, {sx * (CAR_W - .07), 3.35, ZB + .03}, .003); pen(b, .Enamel, L.lower * .9, .5) }
	pen(b, .Interior, {.86, .85, .79}, 0); rbox2(b, {-.56, 2.98, ZB + .014}, {.56, 3.40, ZB + .03}, .003)
	for k in 0 ..< 9 { // folded hood
		z0, z1 := f32(k) * .036 - .005, f32(k + 1) * .036 - .005
		w0, w1: f32 = k % 2 == 0 ? .60 : .66, k % 2 == 0 ? .66 : .60
		pen(b, .Plain, {.085, .085, .082}, .85)
		quad(b, {-w0, .92, z0}, {-w1, .92, z1}, {-w1, 3.0 + w1 * .1, z1}, {-w0, 3.0 + w0 * .1, z0}); quad(b, {w0, .92, z0}, {w1, .92, z1}, {w1, 3.0 + w1 * .1, z1}, {w0, 3.0 + w0 * .1, z0}); quad(b, {-w0, 3.0 + w0 * .1, z0}, {-w1, 3.0 + w1 * .1, z1}, {w1, 3.0 + w1 * .1, z1}, {w0, 3.0 + w0 * .1, z0})
	}
	pen(b, .Brushed, {.55, .55, .53}, .6); rbox2(b, {-.54, FLOOR - .03, -.02}, {.54, FLOOR + .006, ZB + .05}, .004)
	for x := f32(-.48); x < .5; x += .08 do rbox2(b, {x - .004, FLOOR + .005, 0}, {x + .004, FLOOR + .010, ZB}, .002)
	pen(b, .Brushed, {.80, .79, .76}, .2); for sx in ([]f32{-1, 1}) do pipe(b, {{sx * .55, 1.75, ZB + .03}, {sx * .55, 1.75, ZB + .08}, {sx * .55, 1.80, ZB + .09}, {sx * .55, 2.35, ZB + .09}, {sx * .55, 2.40, ZB + .08}, {sx * .55, 2.40, ZB + .03}}, .012, 8)

	// ---- driving end
	m := Smap{nose_at, 1, L.rake, true}
	w := front_windows(L.style)
	wb: vec3 = L.style == 0 ? L.belt : L.upper
	lo := w[0].v0
	bands: []Band
	black := vec3{.045, .047, .05}
	switch L.style {
	case 0: bands = {{SK - .02, 1.80, L.lower}, {1.80, 2.90, L.belt}, {2.90, EAVE, L.upper}}
	case 1: bands = {{SK - .02, 1.02, L.lower}, {1.02, 1.05, L.belt}, {1.05, 1.62, L.lower}, {1.62, 1.66, L.line}, {1.66, EAVE, L.belt}}
	case 2: bands = {{SK - .02, 1.24, L.lower}, {1.24, 1.60, black}, {1.60, 1.64, L.belt}, {1.64, EAVE, L.upper}}
	case: bands = {{SK - .02, 1.66, L.lower}, {1.66, 1.74, L.belt}, {1.74, 2.92, L.belt}, {2.92, EAVE, L.upper}}
	}
	_ = lo; _ = wb
	skin(b, m, -FR_END, FR_END, bands, w, 0, .Enamel, .5, 0, .05)
	skin(b, m, -FR_END + .03, FR_END - .03, {{FLOOR, 3.08, {.58, .625, .575}}}, w, -.055, .Interior, 0, 1, .06)
	for h, i in w {
		pen(b, .Plain, {.40, .42, .40}, .5); reveal(b, m, h, 0, -.055)
		if L.style > 0 { pen(b, .Enamel, black, .5); trim(b, m, rr_grow(h, -.055), .055, -.012, 0); trim(b, m, rr_grow(h, -.10), .05, -.013, 0) } else { pen(b, .Brushed, {.84, .84, .82}, .22); trim(b, m, rr_grow(h, -.030), .034, -.004, .010) }
		pen(b, .Plain, dark, .5); gasket(b, m, h, .002, .014, 8)
		pen(b, .Glass, 1, 0); b.mat.y = 3; pane(b, m, h, -.022, L.style == 0 ? 3 : 18)
		_ = i
	}
	if L.style == 1 do for u in ([]f32{-.50, .50}) { pen(b, .Enamel, black, .5); a, _ := smap(m, u, w[0].v0, -.02); c, _ := smap(m, u, w[0].v1, -.02); q := (a + c) / 2; rbox(b, q, {.028, linalg.length(c - a) / 2, .012}, .006) }
	// destination
	if L.style == 0 {
		pen(b, .Brushed, {.80, .80, .78}, .25); rbox(b, {0, 1.745, CAR_L + .018}, {.335, .078, .016}, .006); { q := sign_uv("board305"); pen(b, .Sign, 1, .10); z := CAR_L + .0355; quad(b, {-.31, 1.683, z}, {.31, 1.683, z}, {.31, 1.807, z}, {-.31, 1.807, z}, {q.x, q.w}, {q.z, q.y}) }
		for sx in ([]f32{-1, 1}) do rbox(b, {sx * .30, 1.66, CAR_L + .025}, {.02, .012, .02}, .004)
	} else { v := w[0].v1 - (L.style == 2 ? f32(.16) : .15); pen(b, .Plain, {.02, .02, .022}, .4); a, _ := smap(m, 0, v, -.075); rbox(b, a, {.29, .085, .03}, .01); decal(b, m, L.style == 2 ? "rollk" : "rollk", 0, v, .40, .147, -.040, .85) }
	decal(b, m, fmt.tprintf("big%s", no), 0, L.style == 2 ? 1.42 : L.style == 3 ? 1.30 : 1.42, L.style == 0 ? .42 : .36, L.style == 0 ? .158 : .135, .003)
	if L.style == 3 { pen(b, .Brushed, {.80, .64, .28}, .25); trim(b, m, RR{-1.02, 1.02, .94, 1.60, .12}, .010, .003); trim(b, m, RR{-.98, .98, .98, 1.56, .09}, .004, .003) }
	// head and tail lamps
	head :: proc(b: ^Builder, x, y, r, proud: f32) {
		z := fz(x)
		pen(b, .Brushed, {.88, .88, .86}, .06)
		lathe(b, {x, y, z - .01}, {0, 0, 1}, {{r * 1.22, 0}, {r * 1.22, proud * .3}, {r * 1.14, proud * .8}, {r * 1.06, proud}, {r * .98, proud}, {r * .95, proud * .8}}, 32, true)
		lathe(b, {x, y, z - .01}, {0, 0, 1}, {{r * .95, proud * .8}, {r * .72, .015 + proud * .25}, {r * .30, .013 + proud * .1}, {0, .013 + proud * .1}}, 28, true) // reflector
		pen(b, .Light, {1, .93, .76}, 1, 2); lathe(b, {x, y, z + .005 + proud * .15}, {0, 0, 1}, {{r * .70, 0}, {r * .40, proud * .25}, {0, proud * .35}}, 18, true)
		pen(b, .Glass, 1, 1); b.mat.z = 1; lathe(b, {x, y, z - .01}, {0, 0, 1}, {{r * .97, proud * .86}, {r * .6, proud * .86 + r * .14}, {0, proud * .86 + r * .20}}, 24, true)
		for k in 0 ..< 3 { a := f32(k) * 2.094 + .5; screw(b, {x + math.cos(a) * r * 1.13, y + math.sin(a) * r * 1.13, z - .012 + proud * .82}, {0, 0, 1}, .005) }
	}
	tail :: proc(b: ^Builder, x, y, hx, hy: f32) {
		z := fz(x)
		pen(b, .Brushed, {.86, .86, .84}, .1); rbox(b, {x, y, z + .010}, {hx + .018, hy + .018, .022}, .010)
		pen(b, .Plain, {.05, .05, .05}, .6); rbox(b, {x, y, z + .024}, {hx + .004, hy + .004, .012}, .004)
		pen(b, .Light, {1, .045, .02}, .45, 4); rbox(b, {x, y, z + .034}, {hx, hy, .010}, .008)
	}
	for sx in ([]f32{-1, 1}) do switch L.style {
	case 0: head(b, sx * .76, 1.50, .092, .085); tail(b, sx * .76, 1.285, .070, .032)
	case 1: head(b, sx * .74, 1.33, .082, .030); tail(b, sx * .945, 1.33, .052, .070)
	case 2: head(b, sx * .70, 1.42, .078, .022); tail(b, sx * .925, 1.42, .080, .055)
	case: head(b, sx * .78, 1.42, .070, .045); tail(b, sx * .95, 1.18, .050, .030)
	}
	if L.style == 3 do head(b, 0, 1.52, .088, .055)
	// handrails, steps, lifeguard, buffer beam, coupler, hoses
	for sx in ([]f32{-1, 1}) {
		pen(b, .Brushed, {.82, .81, .78}, .2)
		{ x := sx * 1.06; z := fz(1.05) - .02; pipe(b, {{x, 1.08, z}, {x, 1.08, z + .045}, {x, 1.12, z + .055}, {x, 1.66, z + .055}, {x, 1.70, z + .045}, {x, 1.70, z}}, .011, 8) }
		pen(b, .Plain, {.06, .06, .06}, .5) // mirror
		{ z := fz(1.05); pipe(b, {{sx * 1.12, 2.66, z - .08}, {sx * 1.24, 2.70, z + .02}, {sx * 1.31, 2.68, z + .05}}, .009, 6); rbox(b, {sx * 1.33, 2.52, z + .05}, {.065, .13, .022}, .018); pen(b, .Brushed, {.9, .9, .9}, .02); quad(b, {sx * 1.33 - .055, 2.40, z + .026}, {sx * 1.33 + .055, 2.40, z + .026}, {sx * 1.33 + .055, 2.64, z + .026}, {sx * 1.33 - .055, 2.64, z + .026}) }
		pen(b, .Under, {.62, .62, .59}, .3) // step brackets
		rbox(b, {sx * .92, .56, CAR_L - .20}, {.055, .26, .022}, .008); rbox(b, {sx * .92, .33, CAR_L - .13}, {.13, .012, .085}, .006); rbox(b, {sx * .92, .57, CAR_L - .13}, {.11, .010, .070}, .005)
		pen(b, .Under, {.22, .21, .20}, .5); rbox(b, {sx * .70, .30, CAR_L - .30}, {.024, .22, .05}, .01); rbox(b, {sx * .56, .16, CAR_L - .22}, {.20, .055, .012}, .006)
	}
	pen(b, .Under, {.20, .19, .185}, .5); rbox2(b, {-1.04, .62, CAR_L - .50}, {1.04, .80, CAR_L - .20}, .02)
	for i in 0 ..< 9 { x := -.96 + f32(i) * .24; if abs(x) > .2 do screw(b, {x, .71, CAR_L - .20}, {0, 0, 1}, .014, true) }
	{ // tight-lock coupler
		pen(b, .Under, {.26, .25, .24}, .4); rbox(b, {0, .64, CAR_L - .08}, {.070, .075, .20}, .02); rbox(b, {0, .64, CAR_L - .16}, {.16, .13, .025}, .012)
		pen(b, .Under, {.36, .35, .33}, .35); rbox(b, {0, .64, CAR_L + .20}, {.145, .125, .085}, .022)
		pen(b, .Brushed, {.55, .54, .51}, .5); rbox(b, {-.062, .64, CAR_L + .30}, {.052, .075, .055}, .02); lathe(b, {.066, .64, CAR_L + .27}, {0, 0, 1}, {{.060, 0}, {.060, .02}, {.044, .022}, {.040, -.03}, {0, -.032}}, 18)
		for q in ([]f32{-.045, .045}) { pen(b, .Brushed, {.74, .62, .34}, .3); lathe(b, {q, .55, CAR_L + .275}, {0, 0, 1}, {{.020, 0}, {.020, .02}, {.010, .022}, {.009, 0}}, 12) }
		pen(b, .Under, {.45, .44, .42}, .4); rbox(b, {0, .44, CAR_L + .16}, {.20, .045, .06}, .012) // jumper box
		for x in ([]f32{-.15, -.05, .05, .15}) do screw(b, {x, .44, CAR_L + .22}, {0, 0, 1}, .010, true)
		pen(b, .Brushed, {.60, .59, .56}, .4); pipe(b, {{.14, .70, CAR_L + .18}, {.30, .72, CAR_L + .20}, {.34, .66, CAR_L + .20}, {.34, .58, CAR_L + .20}}, .010, 7)
	}
	for sx in ([]f32{-1, 1}) do for q in 0 ..< 2 { // brake and reservoir hoses with coloured cocks
		x := sx * (.34 + f32(q) * .12)
		pen(b, .Plain, q == 0 ? vec3{.62, .08, .06} : vec3{.86, .85, .80}, .45); rbox(b, {x, .66, CAR_L - .165}, {.026, .026, .035}, .008); rbox(b, {x + .03, .69, CAR_L - .15}, {.035, .007, .010}, .003)
		pen(b, .Plain, {.05, .05, .05}, .6); bend(b, {x, .65, CAR_L - .13}, {x, .20, CAR_L + .14}, {x - sx * .10, .56, CAR_L + .10}, .017, 8, 14)
		pen(b, .Brushed, {.70, .68, .62}, .3); lathe(b, {x, .65, CAR_L - .14}, {0, 0, 1}, {{.024, 0}, {.024, .03}, {.019, .032}, {.019, .05}}, 10)
	}
	{ // wiper motor boss and jumper socket
		pen(b, .Plain, {.09, .09, .09}, .4); lathe(b, {0, w[0].v0 - .035, CAR_L - .01 - L.rake * .0}, {0, 0, 1}, {{.030, 0}, {.030, .02}, {.018, .032}, {.010, .045}, {0, .046}}, 16)
		pen(b, .Under, {.32, .31, .30}, .4); for sx in ([]f32{-1, 1}) { rbox(b, {sx * .62, .90, fz(.62) + .015}, {.055, .045, .03}, .012); lathe(b, {sx * .62, .90, fz(.62) + .045}, {0, 0, 1}, {{.036, 0}, {.036, .012}, {.028, .016}, {0, .017}}, 16) }
	}
}

// ---------------------------------------------------------------- driver's cab
@(private = "file")
cab :: proc(b: ^Builder, L: Livery) {
	crinkle := L.wood ? vec3{.42, .475, .435} : vec3{.33, .345, .36}
	wall := vec3{.60, .645, .595}
	ivory := vec3{.86, .85, .79}
	// side walls: lower panel in the cab colour, pale above, posts that close the corners
	for sx in ([]f32{-1, 1}) {
		m := Smap{side_at, sx, 0, sx < 0}
		h := []RR{{10.98, 11.58, SILL, HEAD - .02, .055}, {10.20, 10.72, FLOOR, HEAD + .10, .05}}
		skin(b, m, CAB_BACK, CAR_L - .36, {{FLOOR, SILL - .06, wall}, {SILL - .06, SILL - .02, {.30, .33, .31}}, {SILL - .02, EAVE + .12, ivory}}, h, -.079, .Interior, 0, 1)
		pen(b, .Interior, wall * .9, 0, 1); rbox2(b, {sx * 1.05, FLOOR, CAR_L - .47}, {sx * 1.16, 3.04, CAR_L - .33}, .03)
		pen(b, .Brushed, {.80, .79, .75}, .25); pipe(b, {{sx * 1.13, 1.80, 10.95}, {sx * 1.10, 1.80, 10.98}, {sx * 1.10, 1.80, 11.55}, {sx * 1.13, 1.80, 11.58}}, .011, 8)
	}
	// bulkhead with two windows and a door
	pen(b, .Interior, wall, 0, 1)
	for x in ([][2]f32{{-1.14, -.36}, {.34, 1.14}}) { rbox2(b, {x[0], FLOOR, CAB_BACK - .025}, {x[1], 1.95, CAB_BACK}, .006); rbox2(b, {x[0], 2.86, CAB_BACK - .025}, {x[1], 3.42, CAB_BACK}, .006) }
	rbox2(b, {-.36, 3.05, CAB_BACK - .025}, {.34, 3.52, CAB_BACK}, .006)
	for x in ([]f32{-1.13, -.38, .36, 1.13}) do rbox2(b, {x - .035, FLOOR, CAB_BACK - .032}, {x + .035, 3.42, CAB_BACK + .008}, .008)
	pen(b, .Interior, {.60, .64, .58}, 0, 1); rbox2(b, {-.33, FLOOR + .01, CAB_BACK - .02}, {.31, 1.88, CAB_BACK - .004}, .008) // door
	rbox2(b, {-.33, 1.88, CAB_BACK - .02}, {-.25, 3.03, CAB_BACK - .004}, .006); rbox2(b, {.23, 1.88, CAB_BACK - .02}, {.31, 3.03, CAB_BACK - .004}, .006); rbox2(b, {-.33, 2.94, CAB_BACK - .02}, {.31, 3.03, CAB_BACK - .004}, .006)
	pen(b, .Brushed, {.80, .79, .75}, .2); lathe(b, {-.26, 1.95, CAB_BACK - .004}, {0, 0, 1}, {{.028, 0}, {.026, .008}, {.012, .012}, {.012, .040}, {.026, .046}, {.030, .062}, {.022, .076}, {0, .080}}, 18, true)
	pen(b, .Glass, 1, 0); quad(b, {-1.10, 1.95, CAB_BACK - .012}, {-.40, 1.95, CAB_BACK - .012}, {-.40, 2.86, CAB_BACK - .012}, {-1.10, 2.86, CAB_BACK - .012}); quad(b, {.38, 1.95, CAB_BACK - .012}, {1.10, 1.95, CAB_BACK - .012}, {1.10, 2.86, CAB_BACK - .012}, {.38, 2.86, CAB_BACK - .012}); quad(b, {-.25, 1.88, CAB_BACK - .012}, {.23, 1.88, CAB_BACK - .012}, {.23, 2.94, CAB_BACK - .012}, {-.25, 2.94, CAB_BACK - .012})
	pen(b, .Interior, {.90, .89, .84}, 0, 1); { N :: 12; for k in 0 ..< N { a0, a1 := math.lerp(f32(.25), 2.89, f32(k) / f32(N)), math.lerp(f32(.25), 2.89, f32(k + 1) / f32(N)); e :: proc(a: f32) -> vec2 { return {math.cos(a) * 1.13, 3.08 + math.pow(math.sin(a), .72) * .40} }; p, q := e(a0), e(a1); quad(b, {p.x, p.y, CAB_BACK}, {q.x, q.y, CAB_BACK}, {q.x, q.y, CAR_L - .42}, {p.x, p.y, CAR_L - .42}) } }
	pen(b, .Interior, {.40, .42, .40}, 0, 1); rbox2(b, {-1.0, 2.96, CAR_L - .56}, {1.0, 3.26, CAR_L - .40}, .03) // header box above the windscreen
	pen(b, .Plain, {.13, .14, .13}, .8); rbox2(b, {-1.14, FLOOR - .01, CAB_BACK}, {1.14, FLOOR + .008, CAR_L - .25}, .003)
	// desk: carcass, knee recess, top with rolled edge
	pen(b, .Panel, crinkle * 1.25, .5)
	rbox2(b, {CAB_X - .60, FLOOR, CAR_L - .60}, {CAB_X + .62, DESK_Y - .02, CAR_L - .30}, .012)
	for x in ([][2]f32{{CAB_X - .60, CAB_X - .24}, {CAB_X + .26, CAB_X + .62}}) { rbox2(b, {x[0], FLOOR, CAR_L - .92}, {x[1], DESK_Y - .02, CAR_L - .58}, .014)
		pen(b, .Panel, crinkle * 1.05, .5); rbox2(b, {x[0] + .03, FLOOR + .06, CAR_L - .928}, {x[1] - .03, DESK_Y - .09, CAR_L - .915}, .005)
		for y in ([]f32{FLOOR + .10, DESK_Y - .13}) do for q in ([]f32{x[0] + .055, x[1] - .055}) do screw(b, {q, y, CAR_L - .928}, {0, 0, -1}, .006)
		pen(b, .Brushed, {.70, .69, .65}, .3); rbox(b, {(x[0] + x[1]) / 2, DESK_Y - .28, CAR_L - .932}, {.030, .010, .006}, .004); pen(b, .Panel, crinkle * 1.25, .5) }
	pen(b, .Panel, crinkle, .5); rbox2(b, {CAB_X - .62, DESK_Y - .028, CAR_L - .945}, {CAB_X + .64, DESK_Y, CAR_L - .50}, .010)
	pen(b, .Brushed, {.66, .65, .62}, .35); rbox2(b, {CAB_X - .622, DESK_Y - .024, CAR_L - .950}, {CAB_X + .642, DESK_Y - .006, CAR_L - .943}, .003)
	// instrument panel
	P := panel_mat()
	b.xf = P
	pen(b, .Panel, crinkle * .92, .5); rbox(b, {0, 0, -.055}, {.560, .142, .045}, .010); rbox(b, {0, 0, -.006}, {.545, .128, .010}, .005)
	pen(b, .Panel, crinkle * .75, .5) // hood that shades the glass
	rbox(b, {0, .152, .012}, {.575, .009, .066}, .006); for sx in ([]f32{-1, 1}) do rbox(b, {sx * .566, .010, -.010}, {.009, .150, .045}, .006)
	for x in ([]f32{-.52, -.13, .13, .52}) do for y in ([]f32{-.112, .112}) do screw(b, {x, y, .004}, {0, 0, 1}, .0058)
	for d, i in DIALS {
		c := vec3{d.x, d.y, .004}
		R := d.z
		q := sign_uv(DIAL_KEY[i])
		pen(b, .Sign, 1, .26, 3); quad(b, c + {-R, -R, .004}, c + {R, -R, .004}, c + {R, R, .004}, c + {-R, R, .004}, {q.x, q.w}, {q.z, q.y})
		pen(b, .Plain, {.030, .030, .032}, .35); lathe(b, c, {0, 0, 1}, {{R * 1.17, 0}, {R * 1.17, .008}, {R * 1.12, .013}, {R * 1.06, .014}}, 56)
		pen(b, .Brushed, {.86, .85, .82}, .08); lathe(b, c, {0, 0, 1}, {{R * 1.06, .010}, {R * 1.05, .024}, {R * 1.01, .028}, {R * .965, .026}}, 56, true)
		pen(b, .Plain, {.10, .10, .10}, .7); lathe(b, c, {0, 0, 1}, {{R * .965, .026}, {R * .955, .004}}, 56)
		for k in 0 ..< 3 { a := f32(k) * 2.094 + math.PI / 2 + (i == 0 ? 0 : 1.047); screw(b, c + {math.cos(a) * R * 1.115, math.sin(a) * R * 1.115, .012}, {0, 0, 1}, .0045) }
		pen(b, .Glass, 1, 1); b.mat.z = 2; lathe(b, c, {0, 0, 1}, {{R * .97, .024}, {R * .75, .0275}, {R * .4, .0300}, {0, .0310}}, 40, true)
	}
	for i in 0 ..< 6 { // pilot lamps: chrome ferrule here, lens drawn by the rig
		c := LAMP_POS(i)
		pen(b, .Brushed, {.86, .85, .82}, .1); lathe(b, c, {0, 0, 1}, {{.0165, 0}, {.0165, .004}, {.0150, .008}, {.0125, .009}, {.0118, .004}}, 24)
		q := sign_uv(fmt.tprintf("lamp%d", i)); pen(b, .Sign, 1, .10, 3); quad(b, c + {-.0205, -.0335, .003}, c + {.0205, -.0335, .003}, c + {.0205, -.0210, .003}, c + {-.0205, -.0210, .003}, {q.x, q.w}, {q.z, q.y})
	}
	{ // recess for the railway watch
		c := WATCH_POS
		pen(b, .Brushed, {.78, .64, .32}, .2); lathe(b, c, {0, 0, 1}, {{.060, 0}, {.060, .006}, {.056, .010}, {.052, .010}, {.051, .004}}, 40, true)
		pen(b, .Brushed, {.86, .85, .82}, .06); lathe(b, c, {0, 0, 1}, {{.050, 0}, {.050, .010}, {.046, .015}, {.043, .014}}, 40, true)
		q := sign_uv("watch"); pen(b, .Sign, 1, .16, 3); quad(b, c + {-.0435, -.0435, .007}, c + {.0435, -.0435, .007}, c + {.0435, .0435, .007}, c + {-.0435, .0435, .007}, {q.x, q.w}, {q.z, q.y})
		pen(b, .Glass, 1, 1); b.mat.z = 2; lathe(b, c, {0, 0, 1}, {{.044, .013}, {.03, .0165}, {0, .018}}, 28, true)
		q = sign_uv("maker"); pen(b, .Sign, 1, .03); quad(b, {-.455, -.118, .006}, {-.355, -.118, .006}, {-.355, -.076, .006}, {-.455, -.076, .006}, {q.x, q.w}, {q.z, q.y})
	}
	b.xf = 1
	pen(b, .Panel, crinkle * .8, .5) // back of the panel down to the window sill
	rbox2(b, {CAB_X - .57, DESK_Y - .02, CAR_L - .395}, {CAB_X + .57, 1.925, CAR_L - .28}, .015)
	// master controller
	{
		o := MC_POS - {0, .075, 0}
		pen(b, .Under, {.44, .46, .44}, .2, 1); rbox(b, o + {0, .020, 0}, {.128, .024, .128}, .022)
		pen(b, .Brushed, {.72, .71, .68}, .35); lathe(b, o, {0, 1, 0}, {{.122, .040}, {.122, .056}, {.116, .062}, {.114, .0625}}, 48)
		plate_top(b, "mc", o + {0, .063, 0}, .115)
		for k in 0 ..< 4 { a := f32(k) * math.PI / 2 + math.PI / 4; screw(b, o + {math.cos(a) * .150, .036, math.sin(a) * .150}, {0, 1, 0}, .007, true) }
		pen(b, .Brushed, {.80, .79, .76}, .15); lathe(b, o, {0, 1, 0}, {{.058, .062}, {.056, .074}, {.040, .080}, {.034, .082}}, 32, true)
		// reverser stub and key
		pen(b, .Brushed, {.74, .73, .70}, .25); lathe(b, o + {-.205, 0, .03}, {0, 1, 0}, {{.034, 0}, {.032, .014}, {.020, .018}, {.018, .040}, {.012, .044}, {0, .045}}, 24, true)
		pen(b, .Plain, {.60, .07, .05}, .35); rbox(b, o + {-.205, .050, .012}, {.009, .008, .040}, .006)
	}
	{ // brake valve on its pedestal, with copper pipes down the side
		o := BV_POS - {0, .105, 0}
		pen(b, .Under, {.44, .46, .44}, .2, 1); lathe(b, o, {0, 1, 0}, {{.112, 0}, {.112, .014}, {.082, .024}, {.076, .060}, {.094, .074}, {.118, .078}}, 40, true)
		for k in 0 ..< 6 { a := f32(k) * math.TAU / 6; screw(b, o + {math.cos(a) * .098, .014, math.sin(a) * .098}, {0, 1, 0}, .008, true) }
		pen(b, .Brushed, {.72, .71, .68}, .35); lathe(b, o, {0, 1, 0}, {{.118, .078}, {.120, .088}, {.114, .0925}, {.112, .093}}, 48)
		plate_top(b, "bv", o + {0, .0935, 0}, .113)
		pen(b, .Brushed, {.84, .83, .80}, .08); lathe(b, o, {0, 1, 0}, {{.050, .093}, {.047, .108}, {.030, .112}}, 32, true)
		for q in 0 ..< 3 { pen(b, .Brushed, {.76, .46, .30}, .3); x := o.x - .125 - f32(q) * .030; pipe(b, {o + {-.07, .03, .02 * f32(q)}, {x + .01, o.y + .030, o.z + .02 * f32(q)}, {x, o.y + .015, o.z + .02 * f32(q)}, {x, FLOOR + .05, o.z + .02 * f32(q)}}, .009, 8) }
	}
	// timetable stand with its shaded lamp
	{
		o := vec3{CAB_X + .03, DESK_Y + .004, CAR_L - .705}
		tilt := mat4(1); tilt = translate(o) * rot_x(-.62) * scale_m(1)
		b.xf = tilt * mat4{-1, 0, 0, 0, 0, 0, -1, 0, 0, 1, 0, 0, 0, 0, 0, 1} // x right, y away, z up
		b.xf = translate(o + {0, .048, 0}) * mat4{-1, 0, 0, 0, 0, .342, .940, 0, 0, .940, -.342, 0, 0, 0, 0, 1}
		pen(b, .Brushed, {.74, .73, .70}, .3); rbox(b, {0, 0, -.004}, {.092, .125, .004}, .004); rbox(b, {0, -.122, .006}, {.092, .006, .010}, .003); for sx in ([]f32{-1, 1}) do rbox(b, {sx * .089, 0, .003}, {.004, .125, .006}, .002)
		q := sign_uv("card"); pen(b, .Sign, 1, .20, 3); quad(b, {-.082, -.115, .002}, {.082, -.115, .002}, {.082, .118, .002}, {-.082, .118, .002}, {q.x, q.w}, {q.z, q.y})
		pen(b, .Panel, crinkle * .7, .5); lathe(b, {-.05, .132, .030}, {1, 0, 0}, {{0, 0}, {.012, .001}, {.012, .099}, {0, .10}}, 16)
		b.xf = 1
	}
	{ // switch bank to the right, emergency plunger and buzzer to the left
		for i in 0 ..< 6 {
			o := vec3{CAB_X - .175 - f32(i % 3) * .044 + .0, DESK_Y, CAR_L - .59 + f32(i / 3) * .0}
			o.z -= i >= 3 ? 0.075 : 0
			o.x = CAB_X - .115 - f32(i % 3) * .046
			pen(b, .Brushed, {.80, .79, .76}, .15); lathe(b, o, {0, 1, 0}, {{.0105, 0}, {.0105, .003}, {.007, .005}, {.0065, .010}, {.004, .012}}, 14)
			pipe(b, {o + {0, .008, 0}, o + {0, .020, i % 2 == 0 ? .006 : -.006}, o + {0, .034, i % 2 == 0 ? .013 : -.013}}, .0032, 8)
			q := sign_uv(fmt.tprintf("sw%d", i)); pen(b, .Sign, 1, .06, 3); quad(b, o + {.020, .0015, -.030}, o + {-.020, .0015, -.030}, o + {-.020, .0015, -.018}, o + {.020, .0015, -.018}, {q.x, q.w}, {q.z, q.y})
		}
		o := vec3{CAB_X + .185, DESK_Y, CAR_L - .865}
		pen(b, .Plain, {.92, .74, .08}, .45); lathe(b, o, {0, 1, 0}, {{.036, 0}, {.036, .010}, {.032, .013}, {.016, .013}}, 32)
		pen(b, .Plain, {.78, .05, .035}, .22); lathe(b, o, {0, 1, 0}, {{.014, .010}, {.014, .026}, {.027, .029}, {.028, .036}, {.022, .044}, {0, .048}}, 32, true)
		o.x -= .085; pen(b, .Brushed, {.84, .83, .80}, .12); lathe(b, o, {0, 1, 0}, {{.019, 0}, {.019, .006}, {.016, .009}, {.012, .009}}, 24); pen(b, .Plain, {.05, .05, .05}, .3); lathe(b, o, {0, 1, 0}, {{.012, .006}, {.0115, .014}, {.007, .017}, {0, .0175}}, 20, true)
	}
	// radio handset with a coiled lead on the left wall, fan, notices, extinguisher, sun blind, mirror
	{
		x := f32(1.07)
		pen(b, .Plain, {.10, .10, .105}, .45); rbox(b, {x, 2.05, CAR_L - .98}, {.035, .12, .055}, .012)
		pen(b, .Plain, {.045, .045, .048}, .35); rbox(b, {x - .055, 2.06, CAR_L - .98}, {.018, .095, .020}, .012); rbox(b, {x - .060, 2.145, CAR_L - .98}, {.024, .026, .026}, .012); rbox(b, {x - .060, 1.975, CAR_L - .98}, {.024, .026, .026}, .012)
		coil(b, {x - .055, 1.95, CAR_L - .98}, {x - .03, 1.62, CAR_L - .93}, .016, .0035, 24, 5)
		pen(b, .Brushed, {.60, .60, .58}, .4); lathe(b, {-.78, 3.20, CAR_L - .80}, {0, -1, -.4}, {{.05, 0}, {.045, .03}, {.030, .05}, {.030, .10}, {0, .101}}, 20)
		for k in 0 ..< 3 { R := .045 + f32(k) * .035; c := vec3{-.78, 3.085, CAR_L - .846}; pts: [24]vec3; s, t := basis(linalg.normalize(vec3{0, -1, -.4})); for i in 0 ..< 24 { a := f32(i) / 24 * math.TAU; pts[i] = c + (s * math.cos(a) + t * math.sin(a)) * R + linalg.normalize(vec3{0, -1, -.4}) * (.04 - R * .25) }; pipe(b, pts[:], .0022, 5, true) }
		pen(b, .Plain, {.18, .32, .30}, .4); for k in 0 ..< 4 { a := f32(k) * math.PI / 2; s, t := basis(linalg.normalize(vec3{0, -1, -.4})); c := vec3{-.78, 3.075, CAR_L - .850}; d := s * math.cos(a) + t * math.sin(a); e := s * math.cos(a + .7) + t * math.sin(a + .7); quad(b, c + d * .02, c + d * .10, c + e * .10, c + e * .02) }
		q := sign_uv("notice"); pen(b, .Sign, 1, .02); quad(b, {-.86, 2.16, CAB_BACK + .002}, {-.86, 2.16, CAB_BACK + .002}, {-.86, 2.16, CAB_BACK + .002}, {-.86, 2.16, CAB_BACK + .002}, {q.x, q.w}, {q.z, q.y})
		quad(b, {.86, 3.20, CAR_L - .563}, {.58, 3.20, CAR_L - .563}, {.58, 3.34, CAR_L - .563}, {.86, 3.34, CAR_L - .563}, {q.x, q.w}, {q.z, q.y})
		pen(b, .Plain, {.70, .06, .045}, .25); lathe(b, {-1.02, FLOOR + .02, CAB_BACK + .16}, {0, 1, 0}, {{.062, 0}, {.066, .02}, {.066, .33}, {.055, .37}, {.022, .40}, {.020, .43}}, 28, true); pen(b, .Plain, {.05, .05, .05}, .4); rbox(b, {-1.02, FLOOR + .47, CAB_BACK + .16}, {.014, .025, .05}, .006); bend(b, {-1.02, FLOOR + .45, CAB_BACK + .18}, {-.98, FLOOR + .42, CAB_BACK + .30}, {-.98, FLOOR + .15, CAB_BACK + .23}, .009, 7)
		pen(b, .Brushed, {.55, .56, .55}, .4); pipe(b, {{-.44, 2.93, CAR_L - .20}, {.52, 2.93, CAR_L - .20}}, .010, 8)
		if L.style == 0 { pen(b, .Plain, {.22, .34, .30}, .5); rbox(b, {.05, 2.885, CAR_L - .20}, {.44, .045, .006}, .004) }
	}
	// driver's seat: sprung cushion on a pillar, set back so the desk stays clear
	pen(b, .Cloth, {.12, .20, .17}, .5); rbox(b, {CAB_X, FLOOR + .47, CAR_L - 1.40}, {.20, .045, .19}, .035); rbox(b, {CAB_X, FLOOR + .74, CAR_L - 1.60}, {.18, .13, .030}, .028)
	pen(b, .Under, {.30, .31, .30}, .3, 1); lathe(b, {CAB_X, FLOOR, CAR_L - 1.40}, {0, 1, 0}, {{.13, 0}, {.12, .02}, {.045, .04}, {.040, .42}}, 24); rbox(b, {CAB_X, FLOOR + .55, CAR_L - 1.60}, {.03, .10, .012}, .006)
	pen(b, .Plain, {.10, .10, .10}, .5); rbox(b, {CAB_X + .12, FLOOR + .05, CAR_L - .72}, {.05, .012, .08}, .008) // horn pedal
}
@(private = "file")
plate_top :: proc(b: ^Builder, key: string, c: vec3, r: f32) {
	q := sign_uv(key)
	pen(b, .Sign, 1, .16, 2)
	// picture up = away from the driver (+z), picture right = driver's right (-x)
	quad(b, c + {r, 0, -r}, c + {-r, 0, -r}, c + {-r, 0, r}, c + {r, 0, r}, {q.x, q.w}, {q.z, q.y})
}

// ---------------------------------------------------------------- saloon
@(private = "file")
saloon :: proc(b: ^Builder, L: Livery) {
	if L.wood { pen(b, .Planks, {.46, .30, .17}, .5) } else do pen(b, .Interior, {.44, .43, .40}, 0)
	for j in 0 ..< 20 { z0, z1 := math.lerp(f32(.32), CAB_BACK, f32(j) / 20), math.lerp(f32(.32), CAB_BACK, f32(j + 1) / 20); for i in 0 ..< 6 { x0, x1 := -1.15 + f32(i) * .3833, -1.15 + f32(i + 1) * .3833; quad_n(b, {{x0, FLOOR, z0}, {x1, FLOOR, z0}, {x1, FLOOR, z1}, {x0, FLOOR, z1}}, vec3{0, 1, 0}, {{x0, z0}, {x1, z0}, {x1, z1}, {x0, z1}}) } }
	pen(b, .Brushed, {.62, .60, .55}, .5); for z in ([]f32{2.62, 9.17}) do for sx in ([]f32{-1, 1}) do rbox2(b, {sx * .86, FLOOR, z - .60}, {sx * 1.15, FLOOR + .004, z + .60}, .002)
	if L.wood { pen(b, .Brushed, {.60, .56, .46}, .5); for z in ([]f32{3.0, 6.0, 9.0}) { rbox(b, {0, FLOOR + .002, z}, {.30, .003, .42}, .002); for q in ([]vec2{{-.26, -.38}, {.26, -.38}, {-.26, .38}, {.26, .38}}) do screw(b, {q.x, FLOOR + .004, z + q.y}, {0, 1, 0}, .008) } }
	seat := L.wood ? vec3{.10, .30, .17} : L.style == 3 ? vec3{.42, .10, .12} : vec3{.12, .32, .20}
	for sx in ([]f32{-1, 1}) do for z in ([][2]f32{{3.40, 8.42}, {.45, 1.86}}) {
		n := max(int((z[1] - z[0]) / .84), 1)
		w := (z[1] - z[0]) / f32(n)
		for i in 0 ..< n { c := z[0] + w * (f32(i) + .5); pen(b, .Cloth, seat, .5); rbox(b, {sx * .925, FLOOR + .405, c}, {.205, .055, w / 2 - .003}, .040); b.xf = translate({sx * 1.085, FLOOR + .665, c}) * rot_z(sx * -.10); rbox(b, 0, {.045, .200, w / 2 - .003}, .035); b.xf = 1 }
		pen(b, .Interior, L.wood ? vec3{.36, .27, .185} : vec3{.62, .60, .55}, 0); rbox2(b, {sx * .78, FLOOR, z[0]}, {sx * 1.14, FLOOR + .345, z[1]}, .008) // heater box with slots
		pen(b, .Plain, {.05, .05, .05}, .8); for q := z[0] + .08; q < z[1] - .05; q += .055 do rbox(b, {sx * .779, FLOOR + .16, q}, {.002, .06, .010}, .001)
		pen(b, L.wood ? Mat.Wood : Mat.Brushed, L.wood ? vec3{.45, .325, .21} : vec3{.80, .79, .77}, .3)
		for e in z { rbox(b, {sx * .955, FLOOR + .62, e}, {.195, .30, .014}, .012) }
		pen(b, .Brushed, {.86, .85, .83}, .1)
		for e, ei in z { d: f32 = ei == 0 ? 1 : -1; pipe(b, {{sx * .735, FLOOR, e}, {sx * .735, FLOOR + .9, e}, {sx * .735, 2.62, e}, {sx * .74, 2.86, e + d * .02}, {sx * .80, 3.04, e + d * .05}, {sx * .86, 3.22, e + d * .06}}, .016, 10); lathe(b, {sx * .735, FLOOR, e}, {0, 1, 0}, {{.034, 0}, {.032, .006}, {.018, .014}}, 14) }
		pipe(b, {{sx * .70, 2.92, z[0]}, {sx * .70, 2.92, (z[0] + z[1]) / 2}, {sx * .70, 2.92, z[1]}}, .013, 9)
		for q := z[0] + .3; q < z[1]; q += 1.25 do pipe(b, {{sx * .70, 2.92, q}, {sx * .72, 3.18, q}}, .010, 7)
		// luggage rack
		for k in 0 ..< 5 { x := sx * (.86 + f32(k) * .058); pipe(b, {{x, 2.925 + (k == 0 ? f32(.03) : 0), z[0] + .03}, {x, 2.925 + (k == 0 ? f32(.03) : 0), z[1] - .03}}, k == 0 ? .012 : .007, 7) }
		pen(b, .Plain, {.80, .80, .77}, .4); for q := z[0] + .05; q < z[1]; q += .98 { bend(b, {sx * 1.14, 2.80, q}, {sx * 1.0, 2.86, q}, {sx * .86, 2.945, q}, .013, 7, 8) }
		// advertisements over the windows
		for q, k in ([]f32{z[0] + .55, z[0] + 1.45, z[0] + 2.35, z[0] + 3.25, z[0] + 4.15}) { if q + .30 > z[1] do break; u := sign_uv(fmt.tprintf("ad%d", (k + (sx > 0 ? 3 : 0)) % 6)); pen(b, .Sign, 1, .08); x := sx * 1.135; quad(b, {x, 2.97, q - .30 * sx}, {x, 2.97, q + .30 * sx}, {x - sx * .13, 3.24, q + .30 * sx}, {x - sx * .13, 3.24, q - .30 * sx}, {u.x, u.w}, {u.z, u.y}) }
		if z[0] < 1 { u := sign_uv("prio"); pen(b, .Sign, 1, .05); x := sx * 1.142; quad(b, {x, 1.56, .95 - .11 * sx}, {x, 1.56, .95 + .11 * sx}, {x, 1.71, .95 + .11 * sx}, {x, 1.71, .95 - .11 * sx}, {u.x, u.w}, {u.z, u.y}) }
	}
	// ceiling: duct, lamps in reflectors, fans or line-flow slots, hanging cards
	pen(b, .Interior, {.88, .875, .84}, 0); rbox2(b, {-.21, 3.36, .5}, {.21, 3.50, CAB_BACK - .1}, .03)
	pen(b, .Plain, {.09, .09, .09}, .8); for sx in ([]f32{-1, 1}) do for z := f32(.7); z < 10.2; z += .16 do rbox(b, {sx * .15, 3.359, z}, {.018, .002, .055}, .001)
	for z := f32(1.25); z < 10.2; z += 1.42 do for sx in ([]f32{-1, 1}) { pen(b, .Interior, {.92, .92, .90}, 0); rbox(b, {sx * .42, 3.415, z}, {.085, .022, .64}, .012); pen(b, .Light, {1, .955, .87}, .42, 3); rod(b, {sx * .42, 3.375, z - .59}, {sx * .42, 3.375, z + .59}, .016, 8); pen(b, .Brushed, {.8, .8, .8}, .2); for e in ([]f32{-.61, .61}) do lathe(b, {sx * .42, 3.375, z + e}, {0, 0, e < 0 ? 1 : -1}, {{.018, 0}, {.018, .03}, {0, .031}}, 10) }
	for z in ([]f32{4.3, 7.5}) { if !L.wood do break; pen(b, .Brushed, {.70, .70, .67}, .3); lathe(b, {0, 3.36, z}, {0, -1, 0}, {{.09, 0}, {.08, .04}, {.045, .06}, {.045, .13}, {0, .135}}, 24, true); pen(b, .Plain, {.28, .42, .38}, .4); for k in 0 ..< 4 { a := f32(k) * math.PI / 2; b.xf = translate({0, 3.24, z}) * rot_y(a) * rot_x(.35); rbox(b, {.10, 0, 0}, {.065, .002, .045}, .001); b.xf = 1 }; pen(b, .Brushed, {.8, .8, .78}, .2); for r in ([]f32{.07, .12, .17, .20}) { pts: [28]vec3; for i in 0 ..< 28 { a := f32(i) / 28 * math.TAU; pts[i] = {math.cos(a) * r, 3.215 + r * r * .8, z + math.sin(a) * r} }; pipe(b, pts[:], .0022, 4, true) } }
	for z, k in ([]f32{3.6, 5.2, 6.7, 8.2}) { u := sign_uv(fmt.tprintf("ad%d", (k * 2 + 1) % 6)); v := sign_uv(fmt.tprintf("ad%d", (k * 2 + 2) % 6)); pen(b, .Brushed, {.7, .7, .7}, .3); rod(b, {-.27, 3.35, z}, {.27, 3.35, z}, .006, 6); pen(b, .Sign, 1, .06); quad(b, {.26, 2.985, z + .003}, {-.26, 2.985, z + .003}, {-.26, 3.345, z + .003}, {.26, 3.345, z + .003}, {u.z, u.w}, {u.x, u.y}); quad(b, {.26, 2.985, z - .003}, {-.26, 2.985, z - .003}, {-.26, 3.345, z - .003}, {.26, 3.345, z - .003}, {v.x, v.w}, {v.z, v.y}) }
}

// ---------------------------------------------------------------- underframe
@(private = "file")
under :: proc(b: ^Builder) {
	steel := vec3{.21, .20, .19}
	pen(b, .Under, steel * .8, .5)
	rbox2(b, {-1.10, FLOOR - .10, .34}, {1.10, FLOOR - .03, CAR_L - .45}, .01)
	for x in ([]f32{-.34, .34}) do rbox2(b, {x - .04, .80, .5}, {x + .04, .96, CAR_L - .6}, .006)
	for z := f32(.8); z < 11.5; z += .9 do rbox2(b, {-1.08, .84, z - .03}, {1.08, .95, z + .03}, .005)
	chest :: proc(b: ^Builder, sx, z0, z1, y0: f32, c: vec3, doors: int, louvre: bool) { // equipment case with lids, hinges, catches
		pen(b, .Under, c, .5); rbox2(b, {sx * .50, y0, z0}, {sx * 1.10, .80, z1}, .016)
		for h in ([]f32{z0 + .10, z1 - .10}) { rbox2(b, {sx * .62, .78, h - .02}, {sx * .66, .88, h + .02}, .004); rbox2(b, {sx * .98, .78, h - .02}, {sx * 1.02, .88, h + .02}, .004) }
		w := (z1 - z0) / f32(doors)
		for i in 0 ..< doors {
			a, e := z0 + w * f32(i) + .022, z0 + w * f32(i + 1) - .022
			pen(b, .Under, c * 1.18, .5); rbox2(b, {sx * 1.095, y0 + .03, a}, {sx * 1.116, .775, e}, .007)
			pen(b, .Brushed, {.42, .40, .37}, .7); for h in ([]f32{a + .06, e - .06}) { rod(b, {sx * 1.118, .765, h - .03}, {sx * 1.118, .765, h + .03}, .009, 8); rbox(b, {sx * 1.122, y0 + .065, h}, {.008, .022, .010}, .003) }
			if louvre { pen(b, .Under, c * .45, .8); for q in 0 ..< 5 { y := y0 + .13 + f32(q) * .045; if y > .73 do break; rbox2(b, {sx * 1.112, y, a + .05}, {sx * 1.120, y + .014, e - .05}, .003) } }
		}
	}
	tank :: proc(b: ^Builder, x, y, z0, z1, r: f32) { pen(b, .Under, {.25, .24, .23}, .45); L := z1 - z0; lathe(b, {x, y, z0}, {0, 0, 1}, {{0, 0}, {r * .55, .015}, {r * .88, .05}, {r, .10}, {r, L - .10}, {r * .88, L - .05}, {r * .55, L - .015}, {0, L}}, 28, true); pen(b, .Under, {.18, .17, .16}, .5); for q in ([]f32{.22, L - .22}) { pts: [21]vec3; for i in 0 ..< 21 { a := f32(i) / 20 * math.PI + math.PI; pts[i] = {x + math.cos(a) * (r + .006), y + math.sin(a) * (r + .006), z0 + q} }; pipe(b, pts[:], .010, 5); for s in ([]f32{-1, 1}) do rod(b, {x + s * (r + .006), y, z0 + q}, {x + s * (r + .006), .86, z0 + q}, .009, 6) }; pen(b, .Brushed, {.70, .56, .30}, .4); lathe(b, {x, y - r, z0 + L / 2}, {0, -1, 0}, {{.014, 0}, {.014, .02}, {.008, .022}, {.008, .045}, {0, .046}}, 8) }
	chest(b, 1, 1.62, 3.20, .34, {.27, .255, .24}, 3, false)
	chest(b, -1, 3.05, 4.40, .40, {.25, .24, .225}, 2, true)
	chest(b, -1, 4.62, 6.15, .36, {.29, .275, .26}, 2, false)
	{ // starting resistors: a rack of ribbon grids
		for r in 0 ..< 2 { z0 := 3.45 + f32(r) * .82
			pen(b, .Under, {.22, .20, .18}, .5); for q in ([]f32{0, .74}) { rbox2(b, {.56, .42, z0 + q - .012}, {1.10, .80, z0 + q + .012}, .004) }
			for x in ([]f32{.62, .83, 1.04}) do for y in ([]f32{.50, .70}) { pen(b, .Plain, {.76, .72, .64}, .3); rod(b, {x, y, z0}, {x, y, z0 + .74}, .009, 6) }
			pen(b, .Under, {.38, .23, .14}, .8); for k in 0 ..< 27 { z := z0 + .035 + f32(k) * .0258; rbox2(b, {.58, .455, z - .0035}, {1.08, .755, z + .0035}, .002) } }
		u := sign_uv("hv"); pen(b, .Sign, 1, .02); quad(b, {1.118, .50, 3.02}, {1.118, .50, 2.86}, {1.118, .62, 2.86}, {1.118, .62, 3.02}, {u.x, u.w}, {u.z, u.y})
	}
	{ // motor compressor
		pen(b, .Under, {.24, .235, .22}, .45); rbox2(b, {-1.02, .42, 1.62}, {-.58, .74, 2.02}, .03)
		lathe(b, {-.80, .58, 2.02}, {0, 0, 1}, {{.155, 0}, {.165, .03}, {.165, .50}, {.150, .54}, {.06, .56}, {0, .565}}, 28)
		for k in 0 ..< 16 { a := f32(k) / 16 * math.TAU; rbox(b, {-.80 + math.cos(a) * .172, .58 + math.sin(a) * .172, 2.30}, {.008, .008, .20}, .002) }
		pen(b, .Under, {.34, .32, .29}, .5); for k in 0 ..< 2 { z := 1.72 + f32(k) * .20; lathe(b, {-.80, .74, z}, {0, 1, 0}, {{.075, 0}, {.075, .10}, {.05, .115}, {0, .118}}, 18); for q in 0 ..< 4 do lathe(b, {-.80, .75 + f32(q) * .022, z}, {0, 1, 0}, {{.076, 0}, {.092, .003}, {.092, .007}, {.076, .010}}, 18) }
	}
	tank(b, .80, .56, 5.35, 6.75, .155)
	tank(b, -.80, .56, 6.35, 7.35, .135)
	tank(b, .28, .58, 5.5, 6.7, .11)
	// pipework and conduits along the solebars
	for sx in ([]f32{-1, 1}) {
		pen(b, .Under, {.30, .27, .24}, .5)
		for q in 0 ..< 3 { x, y := sx * (1.02 - f32(q) * .055), .835 + f32(q % 2) * .03; pipe(b, {{x, y, .7}, {x, y, 1.4}, {x, y, 5.0}, {x, y, 7.5}, {x - sx * .06, y + .05, 7.75}, {x - sx * .06, y + .05, 10.2}, {x, y - .02, 10.5}, {x, y - .02, CAR_L - .55}}, .013 + f32(q) * .002, 7) }
		pen(b, .Plain, {.05, .05, .05}, .6); for q in 0 ..< 4 { z := 7.42 + f32(q) * .06; bend(b, {sx * .72, .84, z}, {sx * .74, .52, z + .25}, {sx * .56, .62, z + .75}, .016, 6, 12) }
		pen(b, .Under, {.42, .41, .39}, .5) // steps below the doorways
		for z in ([]f32{2.62, 9.17}) { rbox(b, {sx * 1.13, .56, z}, {.075, .012, .40}, .005); for e in ([]f32{-.36, .36}) do rbox(b, {sx * 1.10, .68, z + e}, {.012, .13, .022}, .004) }
	}
}

car_detail :: proc(b: ^Builder, L: Livery, no: string) -> Mesh {
	m := mesh_begin(b)
	v0, i0 := len(b.v), len(b.i)
	shell(b, L, no)
	cab(b, L)
	saloon(b, L)
	under(b)
	append(&forge.bake_list, forge.Bake{b, v0, len(b.v), i0, len(b.i), .04, .03})
	mesh_end(b, &m, 14)
	free_all(context.temp_allocator)
	return m
}
door_leaf :: proc(b: ^Builder, L: Livery, hand: f32) -> Mesh { // one of a pair, 62 cm wide, outside towards +x, meeting edge at hand * z
	m := mesh_begin(b)
	s := Smap{leaf_at, 1, 0, false}
	W :: f32(.308)
	h := []RR{{-.185, .185, 1.62, HEAD - .10, .06}}
	skin(b, s, -W, W, {{FLOOR + .01, SILL - .10, L.lower}, {SILL - .10, SILL - .055, L.line}, {SILL - .055, HEAD + .05, L.belt}}, h, .016, .Enamel, .5, 0, .1)
	skin(b, s, -W, W, {{FLOOR + .01, HEAD + .05, {.70, .70, .68}}}, h, -.016, .Brushed, .45, 0, .15)
	pen(b, .Plain, {.035, .035, .035}, .6); gasket(b, s, h[0], .017, .010); gasket(b, s, h[0], -.017, .009); reveal(b, s, h[0], .016, -.016)
	for z in ([]f32{-W, W}) do rbox(b, {0, (FLOOR + HEAD) / 2 + .03, z}, {.020, (HEAD - FLOOR) / 2 + .02, .010}, .009)
	pen(b, .Glass, 1, 0); pane(b, s, h[0], 0)
	for q in ([]f32{.018, -.018}) { pen(b, .Plain, {.10, .10, .10}, .5); rbox(b, {q, 1.42, hand * .22}, {.003, .075, .022}, .002); pen(b, .Brushed, {.8, .79, .77}, .15); rbox(b, {q, 1.42, hand * .238}, {.007, .075, .005}, .003) }
	decal(b, s, "doorst", -.02, 1.50, .11, .13, .0185)
	{ q := sign_uv("doorst"); pen(b, .Sign, 1, .05); quad(b, {-.0185, 1.44, -.09}, {-.0185, 1.44, .02}, {-.0185, 1.57, .02}, {-.0185, 1.57, -.09}, {q.x, q.w}, {q.z, q.y}) }
	pen(b, .Brushed, {.6, .6, .58}, .4); rbox(b, {0, FLOOR + .02, 0}, {.019, .012, W - .01}, .003)
	mesh_end(b, &m, 3.4)
	return m
}

// ---------------------------------------------------------------- running gear and roof gear
gear_build :: proc(b: ^Builder) {
	M := &models
	mark :: proc(b: ^Builder) -> (int, int) { return len(b.v), len(b.i) }
	m := mesh_begin(b) // bogie: bar frame, coil and leaf springs, axle boxes, motors, brake gear
	v0, i0 := mark(b)
	F := vec3{.20, .19, .18}
	for sx in ([]f32{-1, 1}) {
		x := sx * .80
		pen(b, .Under, F, .5); rbox2(b, {x - .035, .615, -1.18}, {x + .035, .715, 1.18}, .012); rbox2(b, {x - .045, .30, -.34}, {x + .045, .36, .34}, .01)
		for z in ([]f32{-.30, .30}) do rbox2(b, {x - .04, .33, z - .03}, {x + .04, .64, z + .03}, .008)
		for z in ([]f32{-.82, .82}) {
			for e in ([]f32{-.155, .155}) { rbox2(b, {x - .035, .27, z + e - .022}, {x + .045, .63, z + e + .022}, .006) } // horn guides
			rbox2(b, {x - .03, .245, z - .19}, {x + .035, .275, z + .19}, .005)
			pen(b, .Under, F * 1.35, .5); rbox(b, {x + sx * .035, .43, z}, {.085, .125, .125}, .022)
			pen(b, .Under, F * 1.6, .45); lathe(b, {x + sx * .118, .43, z}, {sx, 0, 0}, {{.098, 0}, {.098, .014}, {.088, .022}, {.060, .026}, {.040, .040}, {0, .042}}, 24)
			for k in 0 ..< 6 { a := f32(k) * math.TAU / 6; screw(b, {x + sx * .134, .43 + math.cos(a) * .080, z + math.sin(a) * .080}, {sx, 0, 0}, .010, true) }
			pen(b, .Under, {.30, .27, .24}, .5); coil(b, {x + sx * .01, .555, z}, {x + sx * .01, .705, z}, .058, .013, 4, 7)
			pen(b, .Under, F, .5); lathe(b, {x + sx * .01, .545, z}, {0, 1, 0}, {{.082, 0}, {.082, .012}, {.04, .014}}, 18); lathe(b, {x + sx * .01, .70, z}, {0, 1, 0}, {{.082, 0}, {.082, .04}, {.05, .06}, {0, .062}}, 18)
			// brake shoe, hanger, rigging
			o: f32 = z > 0 ? 1 : -1
			pen(b, .Under, {.28, .25, .22}, .6); rbox(b, {sx * .545, .47, z - o * .46}, {.045, .13, .028}, .012); rbox(b, {sx * .60, .60, z - o * .485}, {.012, .17, .014}, .005)
			pen(b, .Plain, {.05, .05, .05}, .7); bend(b, {x + sx * .10, .40, z + o * .06}, {x + sx * .12, .22, z + o * .22}, {x, .30, z + o * .34}, .009, 6)
		}
		pen(b, .Under, {.30, .27, .24}, .5); for e in ([]f32{-.13, .13}) { coil(b, {x, .37, e}, {x, .635, e}, .072, .016, 4.5, 7); coil(b, {x, .37, e}, {x, .635, e}, .042, .010, 6, 6) }
		pen(b, .Under, F * 1.2, .5); lathe(b, {x + sx * .07, .40, 0}, {0, 1, 0}, {{.032, 0}, {.032, .15}, {.022, .152}, {.022, .26}, {0, .262}}, 14) // damper
		pen(b, .Under, {.33, .31, .28}, .5); rod(b, {sx * .66, .42, -.95}, {sx * .66, .42, .95}, .014, 7); for z in ([]f32{-1.05, 1.05}) { rbox(b, {sx * .60, .66, z}, {.10, .10, .055}, .012); pipe(b, {{sx * .60, .56, z}, {sx * .56, .35, z * .985}, {sx * .54, .12, z * .955}}, .014, 7) } // sand box and pipe
		pen(b, .Under, F, .5); rbox2(b, {x - .02, .13, 1.15 * sx - .015}, {x + .02, .62, 1.15 * sx + .015}, .005)
	}
	pen(b, .Under, F, .5); rbox2(b, {-.86, .46, -.13}, {.86, .60, .13}, .02); for z in ([]f32{-1.12, 1.12}) do rbox2(b, {-.80, .60, z - .035}, {.80, .70, z + .035}, .01)
	lathe(b, {0, .60, 0}, {0, 1, 0}, {{.24, 0}, {.24, .03}, {.16, .05}, {.16, .16}, {0, .162}}, 28)
	for o in ([]f32{-1, 1}) { // nose-suspended motors with gear cases
		z := o * .42
		pen(b, .Under, {.235, .225, .21}, .45); lathe(b, {-.30, .43, z}, {1, 0, 0}, {{0, 0}, {.12, .004}, {.185, .03}, {.200, .06}, {.200, .50}, {.185, .53}, {.12, .556}, {0, .56}}, 24); for k in 0 ..< 5 do lathe(b, {-.16 + f32(k) * .07, .43, z}, {1, 0, 0}, {{.198, 0}, {.212, .006}, {.212, .020}, {.198, .026}}, 24)
		pen(b, .Under, {.29, .27, .25}, .5); rbox(b, {.36, .42, o * .62}, {.055, .17, .30}, .04); pen(b, .Plain, {.05, .05, .05}, .6); for q in 0 ..< 3 do bend(b, {-.15 + f32(q) * .07, .60, z}, {-.12 + f32(q) * .07, .84, z * .6}, {-.05 + f32(q) * .07, .86, 0}, .014, 6)
	}
	append(&forge.bake_list, forge.Bake{b, v0, len(b.v), i0, len(b.i), .025, .03})
	mesh_end(b, &m, 1.7); M.bogie = m
	m = mesh_begin(b) // wheelset
	for sx in ([]f32{-1, 1}) {
		pen(b, .Brushed, {.70, .69, .67}, .22); lathe(b, {sx * .60, 0, 0}, {-sx, 0, 0}, {{.402, 0}, {.4035, .055}, {.406, .090}, {.412, .098}, {.430, .104}, {.432, .112}, {.426, .122}}, 48, false)
		pen(b, .Under, {.30, .27, .245}, .5); lathe(b, {sx * .60, 0, 0}, {sx, 0, 0}, {{.402, 0}, {.370, .003}, {.345, .002}, {.330, -.026}, {.150, -.040}, {.110, -.006}, {.098, .030}, {.082, .036}, {0, .037}}, 40, true)
		lathe(b, {sx * .482, 0, 0}, {-sx, 0, 0}, {{.426, 0}, {.350, .004}, {.330, -.020}, {.140, -.030}, {.110, .010}, {.065, .016}}, 36, true)
		for k in 0 ..< 6 { a := f32(k) * math.TAU / 6; pen(b, .Plain, {.03, .03, .03}, .9); lathe(b, {sx * .5665, math.cos(a) * .235, math.sin(a) * .235}, {sx, 0, 0}, {{.036, .004}, {0, .0045}}, 14) }
	}
	pen(b, .Under, {.33, .31, .29}, .4); lathe(b, {-.50, 0, 0}, {1, 0, 0}, {{.075, 0}, {.066, .10}, {.066, .90}, {.075, 1.0}}, 20); lathe(b, {.30, 0, 0}, {1, 0, 0}, {{.14, 0}, {.17, .01}, {.17, .10}, {.14, .11}}, 28)
	mesh_end(b, &m, .8); M.wheelset = m

	insulator :: proc(b: ^Builder, p: vec3, h: f32) { pen(b, .Plain, {.60, .30, .17}, .18); n := int(h / .032); for k in 0 ..< n do lathe(b, p + {0, f32(k) * .032, 0}, {0, 1, 0}, {{.026, 0}, {.050, .008}, {.050, .014}, {.028, .022}, {.026, .032}}, 16, true); pen(b, .Brushed, {.6, .6, .58}, .4); lathe(b, p + {0, f32(n) * .032, 0}, {0, 1, 0}, {{.030, 0}, {.030, .014}, {0, .016}}, 12) }
	head :: proc(b: ^Builder, y: f32) { // collector head: two carbon strips, horns, springs
		for z in ([]f32{-.15, .15}) { pen(b, .Plain, {.10, .10, .105}, .4); rbox(b, {0, y, z}, {.44, .010, .020}, .004); pen(b, .Brushed, {.72, .52, .34}, .35); rbox(b, {0, y - .016, z}, {.47, .008, .024}, .003); pen(b, .Brushed, {.64, .64, .62}, .35); for sx in ([]f32{-1, 1}) do pipe(b, {{sx * .45, y - .010, z}, {sx * .56, y - .018, z}, {sx * .68, y - .060, z}, {sx * .76, y - .130, z}, {sx * .775, y - .175, z}}, .011, 8) }
		pen(b, .Brushed, {.64, .64, .62}, .35); for x in ([]f32{-.34, .34}) { rbox(b, {x, y - .035, 0}, {.012, .010, .16}, .004); for z in ([]f32{-.10, .10}) do coil(b, {x, y - .075, z}, {x, y - .035, z}, .014, .003, 4, 5) }
	}
	BASE :: EAVE + .66
	top := WIRE_Y - .025
	{ // diamond pantograph
		m = mesh_begin(b)
		for sx in ([]f32{-1, 1}) do for z in ([]f32{-.66, .66}) do insulator(b, {sx * .50, BASE - .20, z}, .17)
		grey := vec3{.36, .38, .38}
		pen(b, .Under, grey, .4); for sx in ([]f32{-1, 1}) do rbox2(b, {sx * .50 - .022, BASE - .012, -.82}, {sx * .50 + .022, BASE + .022, .82}, .006); for z in ([]f32{-.80, -.24, .24, .80}) do rbox2(b, {-.50, BASE - .008, z - .018}, {.50, BASE + .016, z + .018}, .005)
		ky := math.lerp(BASE, top, f32(.47))
		for z in ([]f32{-1, 1}) {
			pen(b, .Brushed, {.58, .60, .60}, .4)
			rod(b, {-.56, BASE + .045, z * .24}, {.56, BASE + .045, z * .24}, .030, 12) // main shaft
			rod(b, {-.60, ky, z * .98}, {.60, ky, z * .98}, .012, 8)
			for sx in ([]f32{-1, 1}) { pipe(b, {{sx * .50, BASE + .045, z * .24}, {sx * .56, ky, z * .98}}, .020, 9); pipe(b, {{sx * .56, ky, z * .98}, {sx * .34, top - .075, z * .10}}, .014, 8); lathe(b, {sx * .545, ky, z * .98}, {sx, 0, 0}, {{.028, 0}, {.028, .035}, {.016, .040}, {0, .041}}, 12); pen(b, .Brushed, {.60, .58, .54}, .4); lathe(b, {sx * .47, BASE + .045, z * .24}, {sx, 0, 0}, {{.042, 0}, {.042, .05}, {0, .051}}, 14); pen(b, .Brushed, {.58, .60, .60}, .4) }
			pipe(b, {{-.56, ky, z * .98}, {.34, top - .075, z * .10}}, .006, 6); pipe(b, {{.56, ky, z * .98}, {-.34, top - .075, z * .10}}, .006, 6)
		}
		for sx in ([]f32{-1, 1}) { pen(b, .Brushed, {.55, .54, .50}, .4); coil(b, {sx * .28, BASE + .05, -.62}, {sx * .28, BASE + .05, -.05}, .030, .0055, 22, 6); rod(b, {sx * .28, BASE + .05, -.05}, {sx * .28, BASE + .07, .22}, .007, 6) }
		pen(b, .Under, {.30, .30, .29}, .5); lathe(b, {0, BASE + .04, -.70}, {0, 0, 1}, {{0, 0}, {.05, .004}, {.055, .02}, {.055, .30}, {.03, .32}, {0, .321}}, 16)
		pen(b, .Plain, {.05, .05, .05}, .6); bend(b, {.46, BASE + .02, .82}, {.42, BASE - .05, 1.0}, {.32, 3.62, .92}, .018, 7)
		head(b, top); mesh_end(b, &m, 2.6); M.panto_hi = m
	}
	{ // single-arm pantograph
		m = mesh_begin(b)
		for sx in ([]f32{-1, 1}) do for z in ([]f32{-.42, .42}) do insulator(b, {sx * .38, BASE - .20, z}, .17)
		pen(b, .Under, {.36, .38, .38}, .4); for sx in ([]f32{-1, 1}) do rbox2(b, {sx * .38 - .025, BASE - .012, -.55}, {sx * .38 + .025, BASE + .025, .55}, .006); for z in ([]f32{-.50, 0, .50}) do rbox2(b, {-.38, BASE - .010, z - .03}, {.38, BASE + .022, z + .03}, .006)
		knee := vec3{0, math.lerp(BASE, top, f32(.48)), .92}
		pen(b, .Brushed, {.58, .60, .60}, .4); rod(b, {-.30, BASE + .07, -.38}, {.30, BASE + .07, -.38}, .035, 12)
		pipe(b, {{0, BASE + .07, -.38}, knee}, .034, 12); pipe(b, {{.10, BASE + .05, -.10}, knee + {.05, -.05, .05}}, .012, 8); rod(b, knee - {.10, 0, 0}, knee + {.10, 0, 0}, .038, 12)
		for sx in ([]f32{-1, 1}) do pipe(b, {knee + {sx * .06, 0, 0}, {sx * .30, top - .075, .02}}, .015, 8); rod(b, {-.34, top - .075, .02}, {.34, top - .075, .02}, .012, 8)
		pen(b, .Brushed, {.55, .54, .50}, .4); for sx in ([]f32{-1, 1}) do coil(b, {sx * .20, BASE + .05, -.30}, {sx * .20, BASE + .05, .30}, .034, .006, 20, 6)
		pen(b, .Plain, {.05, .05, .05}, .6); bend(b, {.34, BASE, .5}, {.36, BASE - .05, .9}, {.32, 3.62, .92}, .018, 7)
		head(b, top); mesh_end(b, &m, 2.6); M.panto_z = m
	}
	{ // air conditioner: pressed case, side louvres, fan guards
		m = mesh_begin(b)
		v0, i0 = mark(b)
		c := vec3{.62, .63, .61}
		pen(b, .Enamel, c, .5, 1); rbox2(b, {-.74, EAVE + .36, -1.08}, {.74, EAVE + .70, 1.08}, .06); rbox2(b, {-.80, EAVE + .33, -1.12}, {.80, EAVE + .39, 1.12}, .01)
		for z in ([]f32{-.55, .55}) { pen(b, .Plain, {.045, .045, .045}, .9); lathe(b, {0, EAVE + .701, z}, {0, 1, 0}, {{.34, 0}, {0, .001}}, 36); pen(b, .Under, {.40, .40, .39}, .5); lathe(b, {0, EAVE + .70, z}, {0, 1, 0}, {{.38, 0}, {.37, .02}, {.34, .022}, {.33, 0}}, 36, true); for k in 0 ..< 5 { r := .06 + f32(k) * .065; pts: [30]vec3; for i in 0 ..< 30 { a := f32(i) / 30 * math.TAU; pts[i] = {math.cos(a) * r, EAVE + .725, z + math.sin(a) * r} }; pipe(b, pts[:], .004, 4, true) }; for k in 0 ..< 4 { a := f32(k) * math.PI / 4; d := vec3{math.cos(a), 0, math.sin(a)} * .35; rod(b, {-d.x, EAVE + .728, z - d.z}, {d.x, EAVE + .728, z + d.z}, .005, 5) }
			pen(b, .Plain, {.20, .21, .21}, .5); for k in 0 ..< 5 { b.xf = translate({0, EAVE + .690, z}) * rot_y(f32(k) * math.TAU / 5) * rot_x(.3); rbox(b, {.18, 0, 0}, {.12, .003, .055}, .002); b.xf = 1 } }
		for sx in ([]f32{-1, 1}) { pen(b, .Plain, {.05, .05, .05}, .9); rbox(b, {sx * .739, EAVE + .53, 0}, {.004, .105, .92}, .002); pen(b, .Enamel, c * .94, .5, 1); for k in 0 ..< 9 { b.xf = translate({sx * .746, EAVE + .445 + f32(k) * .022, 0}) * rot_z(sx * .6); rbox(b, 0, {.012, .002, .90}, .001); b.xf = 1 }; for z in ([]f32{-.46, 0, .46}) do rbox(b, {sx * .750, EAVE + .53, z}, {.006, .11, .012}, .003); for z in ([]f32{-1.0, 1.0}) do screw(b, {sx * .741, EAVE + .60, z}, {sx, 0, 0}, .010, true) }
		append(&forge.bake_list, forge.Bake{b, v0, len(b.v), i0, len(b.i), .03, -9})
		mesh_end(b, &m, 2.0); M.panto_lo = m
	}
	// ---- small moving parts, pivots at the origin
	m = mesh_begin(b) // controller handle, points towards the driver (-z)
	pen(b, .Brushed, {.74, .73, .70}, .42); lathe(b, 0, {0, 1, 0}, {{.034, .002}, {.034, .030}, {.026, .036}, {.018, .038}, {.016, .046}, {0, .048}}, 28, true)
	b.xf = 1; pipe(b, {{0, .022, -.02}, {0, .024, -.06}, {0, .034, -.10}, {0, .040, -.135}}, .0095, 12)
	pen(b, .Plain, {.022, .022, .024}, .14); lathe(b, {0, .038, -.142}, {0, 1, 0}, {{.010, -.006}, {.012, .008}, {.021, .020}, {.0245, .036}, {.021, .052}, {.010, .061}, {0, .063}}, 28, true)
	mesh_end(b, &m, .5); M.lever = m
	m = mesh_begin(b) // brass brake handle with a turned wooden grip
	pen(b, .Brushed, {.76, .75, .72}, .42); lathe(b, 0, {0, 1, 0}, {{.028, .002}, {.028, .034}, {.031, .038}, {.031, .050}, {.022, .056}, {.010, .058}, {0, .059}}, 28, true)
	pen(b, .Brushed, {.84, .64, .28}, .16); rbox(b, {0, .040, -.045}, {.012, .010, .042}, .006); pipe(b, {{0, .040, -.07}, {0, .043, -.10}, {0, .050, -.13}}, .0085, 12); lathe(b, {0, .050, -.128}, {0, .10, -1}, {{.012, 0}, {.013, .008}, {.010, .012}}, 18)
	pen(b, .Wood, {.33, .215, .135}, .2); lathe(b, {0, .051, -.140}, {0, .10, -1}, {{.010, 0}, {.0145, .012}, {.0165, .035}, {.0145, .065}, {.0155, .084}, {.010, .094}, {0, .096}}, 24, true)
	mesh_end(b, &m, .5); M.brake = m
	m = mesh_begin(b) // needle, unit length up +y, tinted
	pen(b, .Plain, {.05, .05, .05}, .35, 0, true); quad(b, {-.030, -.20, 0}, {.030, -.20, 0}, {.030, 0, .02}, {-.030, 0, .02}); quad(b, {-.030, 0, .02}, {.030, 0, .02}, {.007, .86, 0}, {-.007, .86, 0}); lathe(b, {0, -.20, -.01}, {0, 0, 1}, {{.055, 0}, {.055, .01}, {0, .011}}, 16)
	pen(b, .Plain, {.03, .03, .03}, .2); lathe(b, {0, 0, -.02}, {0, 0, 1}, {{.095, 0}, {.095, .06}, {.07, .10}, {0, .11}}, 24, true)
	mesh_end(b, &m, .5); M.needle = m
	m = mesh_begin(b) // lens of a pilot lamp, tinted
	pen(b, .Light, 1, .30, 2, true); lathe(b, 0, {0, 0, 1}, {{.0122, .003}, {.0118, .009}, {.0085, .0135}, {0, .0155}}, 20, true)
	mesh_end(b, &m, .1); M.pilot = m
	m = mesh_begin(b) // windscreen wiper: arm, spring, blade carrier, rubber
	pen(b, .Plain, {.05, .05, .052}, .35); rbox(b, {0, .02, .012}, {.012, .035, .010}, .005); pipe(b, {{0, .03, .014}, {0, .20, .020}, {0, .42, .012}}, .0055, 7); coil(b, {.010, .05, .018}, {.006, .16, .024}, .005, .0012, 14, 4); rbox(b, {0, .43, .004}, {.007, .25, .004}, .003); pen(b, .Plain, {.02, .02, .02}, .8); rbox(b, {0, .43, -.004}, {.003, .25, .005}, .002)
	mesh_end(b, &m, .8); M.wiper = m
	m = mesh_begin(b) // hand strap, pivot on its rail
	pen(b, .Plain, {.32, .24, .15}, .6); rbox(b, {0, -.010, 0}, {.022, .016, .016}, .008); rbox(b, {0, -.095, 0}, {.0035, .085, .013}, .002); pen(b, .Plain, {.93, .92, .87}, .25); { pts: [24]vec3; for i in 0 ..< 24 { a := f32(i) / 24 * math.TAU; pts[i] = {0, -.232 + math.cos(a) * .055, math.sin(a) * .055} }; pipe(b, pts[:], .0075, 8, true) }
	mesh_end(b, &m, .35); M.strap = m
	for &p, k in M.seated { // seated passengers, hips at the origin, facing +z
		m = mesh_begin(b)
		skirt := k % 2 == 1
		trousers := ([4]vec3{{.16, .18, .26}, {.24, .20, .19}, {.34, .33, .30}, {.12, .12, .13}})
		hairs := ([4]vec3{{.075, .06, .055}, {.12, .08, .06}, {.62, .62, .61}, {.05, .05, .05}})
		SKIN :: vec3{.86, .70, .60}
		for sx in ([]f32{-1, 1}) {
			x := sx * .085
			pen(b, .Cloth, trousers[k], .5, 1); bend(b, {x, .06, .02}, {x * 1.15, .13, .56}, {x * 1.1, -.36, .43}, skirt ? .078 : .066, 10, 9)
			pen(b, .Plain, skirt ? SKIN : trousers[k], .7); pipe(b, {{x * 1.1, -.22, .43}, {x * 1.1, -.41, .42}}, .040, 9)
			pen(b, .Plain, {.09, .08, .075}, .35); rbox(b, {x * 1.1, -.435, .47}, {.042, .030, .115}, .026)
			pen(b, .Cloth, 1, .5, 1, true); bend(b, {sx * .175, .50, -.01}, {sx * .29, .04, .02}, {sx * .125, .165, .30}, .040, 9, 8) // sleeve
			pen(b, .Plain, SKIN, .6); sphere(b, {sx * .125, .165, .335}, {.036, .028, .052}, 10, 7)
		}
		pen(b, .Cloth, 1, .5, 1, true); b.xf = translate({0, .02, -.01}) * rot_x(-.06) * scale_m({1.32, 1, .80}); lathe(b, 0, {0, 1, 0}, {{.125, 0}, {.135, .08}, {.128, .22}, {.146, .40}, {.140, .49}, {.095, .545}, {.048, .565}}, 22, true); b.xf = 1
		pen(b, .Plain, SKIN, .6); pipe(b, {{0, .55, -.03}, {0, .66, -.015}}, .042, 12); sphere(b, {0, .735, .010}, {.076, .108, .092}, 20, 14)
		sphere(b, {0, .722, .102}, {.012, .020, .014}, 8, 6); for sx in ([]f32{-1, 1}) { sphere(b, {sx * .076, .728, .0}, {.012, .026, .018}, 8, 6); pen(b, .Plain, {.05, .04, .04}, .2); sphere(b, {sx * .030, .748, .091}, {.012, .007, .007}, 8, 6); pen(b, .Plain, SKIN, .6) }
		pen(b, .Plain, hairs[k], .45); sphere(b, {0, .765, -.018}, {.088, .100, .098}, 18, 12); if skirt { rbox(b, {0, .66, -.075}, {.080, .115, .038}, .034) }
		if k == 0 { pen(b, .Plain, {.05, .05, .055}, .15); rbox(b, {0, .20, .38}, {.036, .007, .072}, .006) } else if k == 1 { pen(b, .Cloth, {.55, .42, .28}, .5); rbox(b, {0, .205, .28}, {.15, .10, .06}, .035) } else if k == 2 { pen(b, .Plain, {.90, .88, .82}, .7); rbox(b, {0, .24, .36}, {.075, .055, .010}, .003) }
		mesh_end(b, &m, 1); p = m
	}
}
