// Rolling stock, cab, road vehicles and people. Car space: +z towards the front, +x to the left, y = 0 at rail top.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"

CAR_L :: f32(12.2)
CAR_W :: f32(1.22)
FLOOR :: f32(1.05)
BOGIE_END :: f32(9.0) // distance from the articulation to the outer bogie

Livery :: struct {
	name, sub:           string,
	lower, belt, upper, line, roof: vec3,
	wide:                bool, // one-piece windscreen
	wood:                bool,
	no:                  [2]string,
	motor_pitch:         f32,
}
LIVERIES := [5]Livery{
	{"300形 305編成", "Series 300, 1960", {.13, .36, .25}, {.93, .84, .62}, {.13, .36, .25}, {.93, .84, .62}, {.45, .46, .45}, false, true, {"305", "355"}, 1.0},
	{"1000形", "Series 1000, 1979", {.12, .37, .27}, {.94, .88, .70}, {.94, .88, .70}, {.86, .30, .16}, {.62, .63, .62}, false, false, {"1001", "1051"}, 1.12},
	{"2000形", "Series 2000, 1990", {.11, .33, .24}, {.95, .90, .74}, {.95, .90, .74}, {.95, .90, .74}, {.60, .61, .60}, true, false, {"2001", "2051"}, 1.2},
	{"10形", "Series 10, 1997", {.17, .13, .33}, {.95, .89, .74}, {.17, .13, .33}, {.86, .67, .28}, {.55, .56, .57}, false, false, {"10", "60"}, 1.25},
	{"20形", "Series 20, 2002", {.10, .34, .25}, {.95, .90, .72}, {.10, .34, .25}, {.88, .70, .30}, {.60, .61, .60}, false, false, {"22", "62"}, 1.3},
}
Car_Model :: struct { body, door, roof_panto: Mesh }
Models :: struct {
	car:                                    [5]Car_Model,
	bogie, wheelset, panto_lo, panto_hi:    Mesh,
	lever, brake, needle, wiper, deadlight: Mesh,
	arm, xlamp, signal:                     Mesh,
	vehicle:                                [4]Mesh,
	person:                                 [4]Mesh,
	surfer, kite:                           Mesh,
}
models: Models

mesh_begin :: proc(b: ^Builder) -> (m: Mesh) { m.solid.first = u32(len(b.i)); m.glass.first = u32(len(b.g)); b.xf = 1; return }
mesh_end :: proc(b: ^Builder, m: ^Mesh, r: f32) { m.solid.count = u32(len(b.i)) - m.solid.first; m.glass.count = u32(len(b.g)) - m.glass.first; m.r = r }

DOOR_HW :: f32(.62)
SILL, HEAD :: f32(1.88), f32(2.86)
EAVE :: f32(3.12)

@(private = "file")
roof_pt :: proc(k, n: int) -> vec2 { // half-ellipse roof profile from left eave to right eave
	a := f32(k) / f32(n) * math.PI
	return {math.cos(a) * CAR_W, EAVE + math.pow(math.sin(a), 0.72) * .46}
}
@(private = "file")
PLAN := [6]vec2{{CAR_W, CAR_L - .55}, {1.12, CAR_L - .20}, {.56, CAR_L}, {-.56, CAR_L}, {-1.12, CAR_L - .20}, {-CAR_W, CAR_L - .55}}

// Car body from z = 0 (articulation) to z = CAR_L (driving end).
@(private = "file")
car_body :: proc(b: ^Builder, L: Livery, no: string) -> Mesh {
	m := mesh_begin(b)
	zb :: f32(.32)
	z1 := CAR_L - .55
	SK :: f32(.80)
	side_quad :: proc(b: ^Builder, sx, z0, z1, y0, y1: f32) {
		x := sx * CAR_W
		quad_n(b, {{x, y0, z0}, {x, y0, z1}, {x, y1, z1}, {x, y1, z0}}, vec3{sx, 0, 0}, {{z0, y0}, {z1, y0}, {z1, y1}, {z0, y1}})
		xi := sx * (CAR_W - .07) // inner lining
		om, oc := b.mat, b.col
		pen(b, .Interior, y1 <= SILL + .01 ? vec3{.80, .72, .56} : vec3{.92, .90, .82}, 0)
		quad_n(b, {{xi, max(y0, FLOOR), z0}, {xi, max(y0, FLOOR), z1}, {xi, y1, z1}, {xi, y1, z0}}, vec3{-sx, 0, 0}, 0)
		b.mat, b.col = om, oc
	}
	for sx in ([]f32{-1, 1}) {
		// split the side into solid pillars, windows and doorways
		zs := make([dynamic][3]f32, context.temp_allocator) // z0, z1, type 0 pillar 1 window 2 door
		d := [2][2]f32{{2.0, 3.24}, {8.55, 9.79}} // doorways
		cur := zb
		fillw :: proc(zs: ^[dynamic][3]f32, a, c: f32, n: int) { p: f32 = .13; w := (c - a - p * f32(n + 1)) / f32(n); z := a; for _ in 0 ..< n { append(zs, [3]f32{z, z + p, 0}, [3]f32{z + p, z + p + w, 1}); z += p + w }; append(zs, [3]f32{z, c, 0}) }
		fillw(&zs, cur, d[0][0], 1)
		append(&zs, [3]f32{d[0][0], d[0][1], 2})
		fillw(&zs, d[0][1], d[1][0], 5)
		append(&zs, [3]f32{d[1][0], d[1][1], 2})
		fillw(&zs, d[1][1], z1, 1)
		for z in zs {
			if z[2] != 2 {
				pen(b, .Enamel, L.lower); side_quad(b, sx, z[0], z[1], SK, SILL - .10)
				pen(b, .Enamel, L.line); side_quad(b, sx, z[0], z[1], SILL - .10, SILL)
			} else { pen(b, .Enamel, L.lower * .8); side_quad(b, sx, z[0], z[1], SK, FLOOR); pen(b, .Metal, {.7, .7, .7}, .4); box2(b, {min(sx * CAR_W, sx * (CAR_W + .05)), FLOOR - .05, z[0]}, {max(sx * CAR_W, sx * (CAR_W + .05)), FLOOR - .01, z[1]}) }
			pen(b, .Enamel, L.belt)
			if z[2] == 0 do side_quad(b, sx, z[0], z[1], SILL, HEAD)
			pen(b, .Enamel, L.upper); side_quad(b, sx, z[0], z[1], HEAD, EAVE)
			if z[2] == 1 {
				x := sx * (CAR_W - .035)
				fr := L.wood ? vec3{.45, .30, .18} : vec3{.62, .63, .62}
				pen(b, .Plain, fr, .4)
				for y in ([]f32{SILL, HEAD - .06, 2.36}) { hh: f32 = y > 2 && y < 2.5 ? .018 : .03; quad(b, {x, y, z[0]}, {x, y, z[1]}, {x, y + hh * 2, z[1]}, {x, y + hh * 2, z[0]}) }
				pen(b, .Glass, 1, 0); quad(b, {x, SILL, z[0]}, {x, SILL, z[1]}, {x, HEAD, z[1]}, {x, HEAD, z[0]})
			}
		}
		pen(b, .Plain, {.55, .56, .55}, .5); box_line(b, {sx * CAR_W, EAVE + .02, 0.32}, {sx * CAR_W, EAVE + .02, z1}, .03) // gutter
		pen(b, .Sign, 1, .1)
		q := sign_uv(fmt.tprintf("no%s", no))
		x := sx * (CAR_W + .006)
		n0, n1 := f32(6.1 - .28) , f32(6.1 + .28)
		if sx > 0 do n0, n1 = n1, n0
		quad(b, {x, 1.30, n0}, {x, 1.30, n1}, {x, 1.56, n1}, {x, 1.56, n0}, {q.x, q.w}, {q.z, q.y})
		e := sign_uv("emblem")
		quad(b, {x, 1.24, n0 + (n1 - n0) * 2.0}, {x, 1.24, n0 + (n1 - n0) * 2.75}, {x, 1.66, n0 + (n1 - n0) * 2.75}, {x, 1.66, n0 + (n1 - n0) * 2.0}, {e.x, e.w}, {e.z, e.y})
	}
	// roof
	N :: 14
	pen(b, .Plain, L.roof, .7)
	for k in 0 ..< N {
		p, q := roof_pt(k, N), roof_pt(k + 1, N)
		pn, qn := linalg.normalize(vec2{p.x / (CAR_W * CAR_W), (p.y - EAVE + .02) / .2}), linalg.normalize(vec2{q.x / (CAR_W * CAR_W), (q.y - EAVE + .02) / .2})
		quad_n(b, {{p.x, p.y, zb}, {p.x, p.y, z1}, {q.x, q.y, z1}, {q.x, q.y, zb}}, {{pn.x, pn.y, 0}, {pn.x, pn.y, 0}, {qn.x, qn.y, 0}, {qn.x, qn.y, 0}}, 0)
	}
	pen(b, .Interior, {.94, .93, .88}, 0)
	for k in 1 ..< N - 1 { p, q := roof_pt(k, N) * vec2{.95, .985}, roof_pt(k + 1, N) * vec2{.95, .985}; quad_n(b, {{p.x, p.y, zb}, {p.x, p.y, z1}, {q.x, q.y, z1}, {q.x, q.y, zb}}, vec3{0, -1, 0}, 0) }
	// roof dome to the front plan curve and rear wall
	for k in 0 ..< N {
		p, q := roof_pt(k, N), roof_pt(k + 1, N)
		front :: proc(p: vec2) -> vec3 { x := abs(p.x); z := x > 1.12 ? math.lerp(f32(CAR_L - .20), f32(CAR_L - .55), (x - 1.12) / (CAR_W - 1.12)) : x > .56 ? math.lerp(f32(CAR_L), f32(CAR_L - .20), (x - .56) / .56) : CAR_L; return {p.x, EAVE, z + .03} }
		pen(b, .Enamel, L.wide || !L.wood ? L.upper : L.roof)
		a, c := front(p), front(q)
		z0 := z1
		for h in 0 ..< 4 { t0, t1 := f32(h) / 4, f32(h + 1) / 4; f0, f1 := math.sin(t0 * math.PI / 2), math.sin(t1 * math.PI / 2); g0, g1 := 1 - math.cos(t0 * math.PI / 2), 1 - math.cos(t1 * math.PI / 2)
			P0, P1, Q0, Q1 := vec3{p.x, math.lerp(a.y, p.y, f0), math.lerp(a.z, z0, g0)}, vec3{p.x, math.lerp(a.y, p.y, f1), math.lerp(a.z, z0, g1)}, vec3{q.x, math.lerp(c.y, q.y, f0), math.lerp(c.z, z0, g0)}, vec3{q.x, math.lerp(c.y, q.y, f1), math.lerp(c.z, z0, g1)}
			nn := linalg.normalize(vec3{(p.x + q.x) * .4, f0 + .2, 1.1 - g0}); quad_n(b, {P0, Q0, Q1, P1}, nn, 0) }
		pen(b, .Plain, {.18, .19, .19}, .8); quad(b, {p.x, p.y, zb}, {q.x, q.y, zb}, {q.x, EAVE, zb}, {p.x, EAVE, zb})
	}
	pen(b, .Plain, {.17, .18, .18}, .8)
	for sx in ([]f32{-1, 1}) do quad(b, {sx * CAR_W, SK, zb}, {sx * .5, SK, zb}, {sx * .5, EAVE, zb}, {sx * CAR_W, EAVE, zb})
	quad(b, {-.5, 2.95, zb}, {.5, 2.95, zb}, {.5, EAVE, zb}, {-.5, EAVE, zb})
	for k in 0 ..< 4 { z := f32(k) * .085; pen(b, .Plain, k % 2 == 0 ? vec3{.12, .12, .12} : vec3{.22, .22, .21}, .9); w: f32 = k % 2 == 0 ? .66 : .60; for sx in ([]f32{-1, 1}) do box2(b, {min(sx * w, sx * (w - .06)), .95, z - .005}, {max(sx * w, sx * (w - .06)), 3.05, z + .08}); box2(b, {-w, 3.0, z - .005}, {w, 3.06, z + .08}) }
	pen(b, .Interior, {.42, .44, .42}, 0); box2(b, {-.6, FLOOR - .04, -.02}, {.6, FLOOR, zb})

	// ---- driving end
	n := len(PLAN)
	for i in 0 ..< n - 1 {
		p, q := PLAN[i], PLAN[i + 1]
		band :: proc(b: ^Builder, p, q: vec2, y0, y1: f32) { nn := linalg.normalize(vec3{q.y - p.y, 0, p.x - q.x}); if nn.z < 0 do nn = -nn; quad_n(b, {{p.x, y0, p.y}, {q.x, y0, q.y}, {q.x, y1, q.y}, {p.x, y1, p.y}}, nn, {{0, y0}, {1, y0}, {1, y1}, {0, y1}}) }
		lo_y: f32 = L.wide ? 1.74 : 1.92
		hi_y: f32 = L.wide ? 3.02 : 2.84
		pen(b, .Enamel, L.lower); band(b, p, q, SK - .05, lo_y - .10)
		pen(b, .Enamel, L.line); band(b, p, q, lo_y - .10, lo_y)
		pen(b, .Enamel, L.wide ? L.upper : L.wood ? L.belt : L.upper); band(b, p, q, hi_y, EAVE + .005)
		pen(b, .Interior, {.55, .60, .54}, 0); k: f32 = .06; band(b, p - {0, k}, q - {0, k}, FLOOR, lo_y)
		band(b, p - {0, k}, q - {0, k}, hi_y, EAVE)
		if i == 0 || i == 4 { pen(b, .Enamel, L.belt); if !L.wide do band(b, p, q, lo_y, hi_y) }
		pc: vec3 = L.wide ? {.10, .11, .11} : L.wood ? L.belt : {.16, .17, .17}
		pw: f32 = L.wide ? .035 : .055
		if i > 0 { pen(b, .Enamel, pc); box_line(b, {p.x, lo_y, p.y - .02}, {p.x, hi_y, p.y - .02}, pw) }
		if i > 0 && i < 4 || L.wide { pen(b, .Glass, 1, 0); b.mat.y = 3; band(b, p - {0, .02}, q - {0, .02}, lo_y, hi_y)
			pen(b, .Plain, pc, .4); box_line(b, {p.x, lo_y + .01, p.y}, {q.x, lo_y + .01, q.y}, .028); box_line(b, {p.x, hi_y - .01, p.y}, {q.x, hi_y - .01, q.y}, .028) }
	}
	// lamps, destination, number, coupler
	lamp_y: f32 = 1.52
	for sx in ([]f32{-1, 1}) {
		pen(b, .Metal, {.85, .85, .84}, .2); tube(b, {sx * .74, lamp_y, CAR_L - .12}, {sx * .74, lamp_y, CAR_L + .02}, .125, .125, 14)
		pen(b, .Light, {1, .93, .76}, 1, 2); tube(b, {sx * .74, lamp_y, CAR_L + .015}, {sx * .74, lamp_y, CAR_L + .035}, .10, .09, 14)
		pen(b, .Light, {1, .05, .02}, .5, 4); tube(b, {sx * .93, lamp_y - .28, CAR_L - .14}, {sx * .93, lamp_y - .28, CAR_L - .03}, .055, .05, 10)
	}
	if L.wood { pen(b, .Plain, {.4, .42, .4}, .5); tube(b, {0, 3.02, CAR_L - .02}, {0, 3.02, CAR_L + .05}, .10, .10, 12) }
	pen(b, .Sign, 1, .75)
	b.xf = 1
	nq := sign_uv(fmt.tprintf("no%s", no)); quad(b, {.24, 1.10, CAR_L + .008}, {-.24, 1.10, CAR_L + .008}, {-.24, 1.32, CAR_L + .008}, {.24, 1.32, CAR_L + .008}, {nq.z, nq.w}, {nq.x, nq.y})
	pen(b, .Plain, {.12, .13, .13}, .8)
	box2(b, {-1.05, .50, CAR_L - .52}, {1.05, SK, CAR_L - .16}); box2(b, {-.12, .56, CAR_L - .2}, {.12, .80, CAR_L + .32}); box2(b, {-.2, .54, CAR_L + .26}, {.2, .84, CAR_L + .42})
	pen(b, .Plain, {.55, .56, .54}, .6); quad(b, {-1.0, .22, CAR_L - .28}, {1.0, .22, CAR_L - .28}, {1.05, .56, CAR_L - .20}, {-1.05, .56, CAR_L - .20})
	for sx in ([]f32{-1, 1}) { pen(b, .Metal, {.7, .7, .7}, .4); rod(b, {sx * 1.13, 1.2, CAR_L - .15}, {sx * 1.13, 1.75, CAR_L - .15}, .015, 5); rod(b, {sx * .98, 2.5, CAR_L - .1}, {sx * 1.30, 2.62, CAR_L + .02}, .012, 5); pen(b, .Plain, {.1, .1, .1}, .4); box(b, {sx * 1.34, 2.5, CAR_L + .02}, {.07, .14, .03}) }

	// ---- floor, seats, straps, lights
	pen(b, .Interior, {.40, .36, .30}, 0); quad_n(b, {{-CAR_W, FLOOR, 0}, {CAR_W, FLOOR, 0}, {CAR_W, FLOOR, CAR_L - .3}, {-CAR_W, FLOOR, CAR_L - .3}}, vec3{0, 1, 0}, 0)
	seat := L.wood ? vec3{.16, .38, .24} : L.no[0] == "10" ? vec3{.50, .13, .15} : vec3{.18, .34, .50}
	for sx in ([]f32{-1, 1}) {
		for z in ([][2]f32{{3.4, 8.45}, {.45, 1.9}}) {
			pen(b, .Interior, seat, 0); box2(b, {min(sx * .72, sx * 1.14), FLOOR + .34, z[0]}, {max(sx * .72, sx * 1.14), FLOOR + .46, z[1]}); box2(b, {min(sx * 1.05, sx * 1.15), FLOOR + .46, z[0]}, {max(sx * 1.05, sx * 1.15), FLOOR + .84, z[1]})
			pen(b, .Interior, {.60, .52, .40}, 0); box2(b, {min(sx * .80, sx * 1.14), FLOOR, z[0]}, {max(sx * .80, sx * 1.14), FLOOR + .34, z[1]})
			pen(b, .Interior, {.80, .81, .80}, 0); rod(b, {sx * .72, FLOOR, z[0]}, {sx * .72, 3.2, z[0]}, .018, 6); rod(b, {sx * .72, FLOOR, z[1]}, {sx * .72, 3.2, z[1]}, .018, 6); rod(b, {sx * .70, 2.92, z[0]}, {sx * .70, 2.92, z[1]}, .014, 5)
			for q := z[0] + .25; q < z[1] - .1; q += .42 { pen(b, .Interior, {.90, .87, .78}, 0); rod(b, {sx * .70, 2.92, q}, {sx * .70, 2.72, q}, .008, 4); for a in 0 ..< 6 { u, v := f32(a) / 6 * math.TAU, f32(a + 1) / 6 * math.TAU; rod(b, {sx * .70 + math.cos(u) * .055, 2.665 + math.sin(u) * .055, q}, {sx * .70 + math.cos(v) * .055, 2.665 + math.sin(v) * .055, q}, .008, 4) } }
		}
	}
	for z := f32(1.4); z < 10; z += 2.1 { pen(b, .Light, {1, .96, .86}, .5, 3); box(b, {.36, 3.42, z}, {.05, .02, .55}); box(b, {-.36, 3.42, z}, {.05, .02, .55}) }
	// ---- cab: bulkhead, desk, driver's seat
	CZ := CAR_L - 1.72
	pen(b, .Interior, {.62, .68, .60}, 0)
	for x in ([][2]f32{{-1.15, -.42}, {.30, 1.15}}) do box2(b, {x[0], FLOOR, CZ - .03}, {x[1], 1.95, CZ})
	box2(b, {-1.15, 2.85, CZ - .03}, {1.15, 3.3, CZ})
	for x in ([]f32{-1.13, -.40, .30, 1.13}) do box2(b, {x - .03, 1.9, CZ - .035}, {x + .03, 2.9, CZ + .005})
	pen(b, .Glass, 1, 0); quad(b, {-1.12, 1.95, CZ}, {-.42, 1.95, CZ}, {-.42, 2.85, CZ}, {-1.12, 2.85, CZ}); quad(b, {.30, 1.95, CZ}, {1.12, 1.95, CZ}, {1.12, 2.85, CZ}, {.30, 2.85, CZ})
	pen(b, .Interior, {.34, .42, .37}, 0)
	box2(b, {-.02, FLOOR, CAR_L - .62}, {1.02, 1.66, CAR_L - .26}); box2(b, {-1.02, FLOOR, CAR_L - .45}, {-.32, 1.55, CAR_L - .26})
	pen(b, .Interior, {.24, .28, .26}, 0) // desk top and instrument hood
	quad(b, {-.04, 1.66, CAR_L - .66}, {1.04, 1.66, CAR_L - .66}, {1.04, 1.70, CAR_L - .40}, {-.04, 1.70, CAR_L - .40})
	quad(b, {-.04, 1.70, CAR_L - .40}, {1.04, 1.70, CAR_L - .40}, {1.04, 1.955, CAR_L - .31}, {-.04, 1.955, CAR_L - .31}); quad(b, {-.04, 1.955, CAR_L - .31}, {1.04, 1.955, CAR_L - .31}, {1.0, 1.955, CAR_L - .20}, {-.0, 1.955, CAR_L - .20})
	for g, i in GAUGES { key := i == 0 ? "speedo" : i == 1 ? "press" : i == 2 ? "press" : "amp"; gauge_face(b, g, key) }
	pen(b, .Sign, 1, .5, 1); a := sign_uv("ats"); gr, gu, _ := gauge_basis(); c := vec3{.10, 1.80, CAR_L - .372}; quad(b, c + gr * -.09 - gu * .045, c + gr * .09 - gu * .045, c + gr * .09 + gu * .045, c + gr * -.09 + gu * .045, {a.x, a.w}, {a.z, a.y})
	pen(b, .Metal, {.72, .70, .62}, .35); tube(b, LEVER_P - {0, .03, 0}, LEVER_P + {0, .03, 0}, .105, .10, 18); tube(b, BRAKE_P - {0, .03, 0}, BRAKE_P + {0, .03, 0}, .085, .08, 18)
	pen(b, .Interior, {.15, .16, .15}, 0); box2(b, {.34, FLOOR + .42, CAR_L - 1.48}, {.78, FLOOR + .52, CAR_L - 1.10}); box2(b, {.36, FLOOR + .55, CAR_L - 1.52}, {.76, FLOOR + 1.0, CAR_L - 1.45}); rod(b, {.56, FLOOR, CAR_L - 1.3}, {.56, FLOOR + .42, CAR_L - 1.3}, .04, 8)

	// ---- under floor
	pen(b, .Plain, {.20, .20, .20}, .85); box2(b, {-1.1, .82, .35}, {1.1, FLOOR - .02, CAR_L - .4})
	r := Rng{77}
	for z := f32(1.5); z < 7.2; { w := rr(&r, .5, 1.25); for sx in ([]f32{-1, 1}) { pen(b, .Plain, vec3(rr(&r, .24, .36)), .8); box2(b, {min(sx * .55, sx * 1.12), .36 + rnd(&r) * .14, z}, {max(sx * .55, sx * 1.12), .84, z + w}) }; z += w + .16 }
	mesh_end(b, &m, 8.5)
	m.r = 14
	return m
}
GAUGES := [4]vec3{{.52, 1.835, .105}, {.76, 1.82, .075}, {.945, 1.82, .075}, {.30, 1.82, .075}} // x, y, radius
LEVER_P := vec3{.86, 1.715, CAR_L - .555} // master controller, driver's left hand
BRAKE_P := vec3{.22, 1.715, CAR_L - .555} // brake valve, right hand
gauge_basis :: proc() -> (r, u, n: vec3) { r = {-1, 0, 0}; u = linalg.normalize(vec3{0, .255, .09}); n = linalg.normalize(vec3{0, .09, -.255}); return }
gauge_centre :: proc(g: vec3) -> vec3 { t := (g.y - 1.70) / .255; _, _, n := gauge_basis(); return vec3{g.x, g.y, CAR_L - .40 + .09 * t} + n * .012 }
@(private = "file")
gauge_face :: proc(b: ^Builder, g: vec3, key: string) {
	r, u, n := gauge_basis()
	c := gauge_centre(g)
	q := sign_uv(key)
	pen(b, .Sign, 1, .30, 1)
	quad(b, c - r * g.z - u * g.z, c + r * g.z - u * g.z, c + r * g.z + u * g.z, c - r * g.z + u * g.z, {q.x, q.w}, {q.z, q.y})
	pen(b, .Metal, {.55, .55, .52}, .3); for k in 0 ..< 20 { a0, a1 := f32(k) / 20 * math.TAU, f32(k + 1) / 20 * math.TAU; rod(b, c + (r * math.cos(a0) + u * math.sin(a0)) * g.z + n * .004, c + (r * math.cos(a1) + u * math.sin(a1)) * g.z + n * .004, .006, 5) }
}

models_build :: proc(b: ^Builder) {
	M := &models
	for L, i in LIVERIES {
		M.car[i].body = car_body(b, L, L.no[0])
		m := mesh_begin(b) // door leaf, local origin at its centre
		pen(b, .Enamel, L.lower); quad(b, {0, FLOOR, -DOOR_HW}, {0, FLOOR, DOOR_HW}, {0, SILL - .1, DOOR_HW}, {0, SILL - .1, -DOOR_HW})
		pen(b, .Enamel, L.belt); for z in ([]f32{-1, 1}) do quad(b, {0, SILL - .1, z * DOOR_HW}, {0, SILL - .1, z * (DOOR_HW - .16)}, {0, HEAD, z * (DOOR_HW - .16)}, {0, HEAD, z * DOOR_HW})
		quad(b, {0, SILL - .1, -DOOR_HW}, {0, SILL - .1, DOOR_HW}, {0, SILL + .02, DOOR_HW}, {0, SILL + .02, -DOOR_HW}); quad(b, {0, HEAD - .1, -DOOR_HW}, {0, HEAD - .1, DOOR_HW}, {0, HEAD, DOOR_HW}, {0, HEAD, -DOOR_HW})
		pen(b, .Glass, 1, 0); quad(b, {0, SILL, -DOOR_HW + .16}, {0, SILL, DOOR_HW - .16}, {0, HEAD - .1, DOOR_HW - .16}, {0, HEAD - .1, -DOOR_HW + .16})
		mesh_end(b, &m, 3.4); M.car[i].door = m
	}
	{ // bogie frame, origin at its pivot on rail level
		m := mesh_begin(b)
		pen(b, .Plain, {.17, .17, .17}, .8)
		for sx in ([]f32{-1, 1}) { box(b, {sx * .82, .52, 0}, {.07, .10, 1.12}); for z in ([]f32{-.82, .82}) { box(b, {sx * .86, .41, z}, {.09, .13, .15}); pen(b, .Metal, {.42, .42, .40}, .6); tube(b, {sx * .86, .54, z}, {sx * .86, .74, z}, .07, .07, 8); pen(b, .Plain, {.17, .17, .17}, .8) }; pen(b, .Metal, {.40, .40, .38}, .6); for z in ([]f32{-.16, .16}) do tube(b, {sx * .82, .40, z}, {sx * .82, .80, z}, .085, .085, 10); pen(b, .Plain, {.17, .17, .17}, .8) }
		box(b, {0, .55, 0}, {.82, .10, .18}); pen(b, .Plain, {.26, .26, .26}, .7); tube(b, {-.32, .44, .42}, {.32, .44, .42}, .19, .19, 12); tube(b, {-.32, .44, -.42}, {.32, .44, -.42}, .19, .19, 12)
		mesh_end(b, &m, 1.6); M.bogie = m
		m = mesh_begin(b) // wheelset, origin on the axle
		for sx in ([]f32{-1, 1}) { pen(b, .Metal, {.66, .65, .63}, .25); tube(b, {sx * .505, 0, 0}, {sx * .60, 0, 0}, .405, .400, 22); tube(b, {sx * .485, 0, 0}, {sx * .507, 0, 0}, .432, .432, 22); pen(b, .Plain, {.32, .24, .19}, .8); tube(b, {sx * .601, 0, 0}, {sx * .606, 0, 0}, .33, .33, 16); pen(b, .Plain, {.16, .13, .11}, .8); for a in 0 ..< 3 { t := f32(a) * 2.094; box(b, {sx * .607, math.cos(t) * .2, math.sin(t) * .2}, {.004, .045, .045}) } }
		pen(b, .Metal, {.4, .38, .36}, .6); tube(b, {-.5, 0, 0}, {.5, 0, 0}, .06, .06, 8)
		mesh_end(b, &m, .8); M.wheelset = m
		m = mesh_begin(b) // pantograph frame and roof gear, on the car roof
		pen(b, .Metal, {.42, .44, .43}, .5)
		base := EAVE + .60
		for sx in ([]f32{-1, 1}) { pen(b, .Plain, {.62, .34, .20}, .3); for z in ([]f32{-.6, .6}) do tube(b, {sx * .48, EAVE + .40, z}, {sx * .48, base, z}, .05, .035, 7); pen(b, .Metal, {.42, .44, .43}, .5); rod(b, {sx * .48, base, -.75}, {sx * .48, base, .75}, .025)
			for z in ([]f32{-1, 1}) { knee := vec3{sx * .52, (base + WIRE_Y) / 2, z * .92}; rod(b, {sx * .48, base, z * .28}, knee, .020); rod(b, knee, {sx * .30, WIRE_Y - .06, z * .14}, .015) } }
		for z in ([]f32{-.92, .92}) do rod(b, {-.52, (base + WIRE_Y) / 2, z}, {.52, (base + WIRE_Y) / 2, z}, .014)
		for z in ([]f32{-.14, .14}) { pen(b, .Metal, {.55, .50, .42}, .4); rod(b, {-.46, WIRE_Y - .02, z}, {.46, WIRE_Y - .02, z}, .022); for sx in ([]f32{-1, 1}) do rod(b, {sx * .46, WIRE_Y - .02, z}, {sx * .72, WIRE_Y - .16, z}, .016) }
		mesh_end(b, &m, 2.4); M.panto_hi = m
		m = mesh_begin(b) // air conditioner
		pen(b, .Plain, {.70, .71, .69}, .6); box2(b, {-.72, EAVE + .34, -1.05}, {.72, EAVE + .68, 1.05}); pen(b, .Plain, {.22, .23, .23}, .8); for z in 0 ..< 6 do box(b, {0, EAVE + .69, -.8 + f32(z) * .32}, {.55, .006, .08}); for sx in ([]f32{-1, 1}) do box(b, {sx * .722, EAVE + .52, 0}, {.004, .09, .85})
		mesh_end(b, &m, 2.0); M.panto_lo = m
	}
	{ // cab controls, pivots at the origin
		m := mesh_begin(b)
		pen(b, .Metal, {.74, .72, .64}, .3); tube(b, {0, .02, 0}, {0, .075, 0}, .035, .03, 12); rod(b, {0, .065, 0}, {0, .075, -.17}, .013, 8); pen(b, .Plain, {.10, .10, .10}, .3); sphere(b, {0, .10, -.175}, {.026, .036, .026}, 12, 8)
		mesh_end(b, &m, .5); M.lever = m
		m = mesh_begin(b)
		pen(b, .Metal, {.80, .68, .36}, .3); tube(b, {0, .02, 0}, {0, .07, 0}, .03, .026, 12); rod(b, {0, .06, 0}, {0, .075, -.19}, .011, 8); pen(b, .Wood, {.45, .24, .12}, .3); tube(b, {0, .075, -.13}, {0, .08, -.225}, .02, .018, 10)
		mesh_end(b, &m, .5); M.brake = m
		m = mesh_begin(b)
		pen(b, .Light, {.80, .10, .05}, .02, 1); r := vec3{-1, 0, 0}; _ = r
		quad(b, {-.035, -.14, 0}, {.035, -.14, 0}, {.012, .82, 0}, {-.012, .82, 0}); pen(b, .Plain, {.12, .12, .12}, .4); tube(b, {0, 0, -.02}, {0, 0, .03}, .07, .07, 12)
		mesh_end(b, &m, .5); M.needle = m
		m = mesh_begin(b)
		pen(b, .Plain, {.07, .07, .07}, .5); rod(b, 0, {0, .62, 0}, .008, 5); box(b, {0, .44, .008}, {.012, .27, .006})
		mesh_end(b, &m, .8); M.wiper = m
	}
	{ // crossing barrier (unit length along +z), lamp head, signal
		m := mesh_begin(b)
		for k in 0 ..< 10 { pen(b, .Plain, k % 2 == 0 ? vec3{.93, .75, .06} : vec3{.09, .09, .09}, .5); z := f32(k) / 10; tube(b, {0, 0, z}, {0, 0, z + .1}, .032, .032, 6, false) }
		pen(b, .Light, {1, .08, .04}, .5, 2); box(b, {0, .05, .5}, {.04, .03, .006}); box(b, {0, .05, .92}, {.04, .03, .006})
		mesh_end(b, &m, 8); M.arm = m
		m = mesh_begin(b)
		for sx in ([]f32{-1, 1}) { pen(b, .Plain, {.09, .09, .09}, .7); tube(b, {sx * .27, 0, -.05}, {sx * .27, 0, .02}, .17, .17, 16); rod(b, {sx * .1, 0, 0}, {0, 0, 0}, .03); pen(b, .Light, {1, .05, .03}, 1, sx < 0 ? 2 : 3); tube(b, {sx * .27, 0, .02}, {sx * .27, 0, .06}, .11, .10, 14) }
		mesh_end(b, &m, .6); M.xlamp = m
		m = mesh_begin(b)
		pen(b, .Plain, {.08, .08, .08}, .7); box2(b, {-.21, 2.5, -.08}, {.21, 3.65, .04}); pen(b, .Metal, {.6, .6, .6}, .5); tube(b, {0, -1.2, -.06}, {0, 3.9, -.06}, .055, .05, 8)
		for q, i in ([]vec3{{1, .06, .03}, {1, .62, .05}, {.10, 1, .55}}) { y := 2.75 + f32(i) * .32; pen(b, .Light, q, 1, u8(2 + i)); tube(b, {0, y, .04}, {0, y, .06}, .10, .10, 14); pen(b, .Plain, {.05, .05, .05}, .8); for k in 0 ..< 6 { a0, a1 := f32(k) / 6 * math.PI, f32(k + 1) / 6 * math.PI; quad(b, {math.cos(a0) * .125, y + math.sin(a0) * .125, .04}, {math.cos(a1) * .125, y + math.sin(a1) * .125, .04}, {math.cos(a1) * .125, y + math.sin(a1) * .125, .24}, {math.cos(a0) * .125, y + math.sin(a0) * .125, .24}) } }
		mesh_end(b, &m, 5); M.signal = m
	}
	for k in 0 ..< 4 { // kei van, hatchback, box truck, route bus
		m := mesh_begin(b)
		D := VEH[k] // half length, half width, height, bonnet
		hl, hw, h, bo := D[0], D[1], D[2], D[3]
		pen(b, .Car_Paint, 1, .2, 0, true)
		wy := k == 1 ? f32(.92) : k == 3 ? 1.35 : 1.05
		box2(b, {-hw, .30, -hl}, {hw, wy, hl})
		z0, z1 := -hl + (k == 1 ? .25 : .02), hl - bo
		rf := k == 1 ? f32(.55) : k == 3 ? .06 : .28
		top := [4]vec3{{-hw * .88, h, z0 + (k == 1 ? .3 : .05)}, {hw * .88, h, z0 + (k == 1 ? .3 : .05)}, {hw * .88, h, z1 - rf}, {-hw * .88, h, z1 - rf}}
		low := [4]vec3{{-hw, wy, z0}, {hw, wy, z0}, {hw, wy, z1}, {-hw, wy, z1}}
		quad(b, top[0], top[1], top[2], top[3])
		pen(b, .Car_Paint, {.06, .07, .08}, .1)
		if k == 2 do pen(b, .Plain, {.90, .90, .89}, .5)
		quad(b, low[1], low[2], top[2], top[1]); quad(b, low[0], low[3], top[3], top[0]); quad(b, low[0], low[1], top[1], top[0])
		pen(b, .Car_Paint, {.05, .06, .07}, .1); quad(b, low[3], low[2], top[2], top[3])
		pen(b, .Car_Paint, 1, .2, 0, true); for i in 0 ..< 4 do box_line(b, low[i], top[i], .045)
		if k != 2 { zc := (z0 + z1) / 2; for sx in ([]f32{-1, 1}) do box_line(b, {sx * hw, wy, zc}, {sx * hw * .89, h, zc}, .05) }
		for sx in ([]f32{-1, 1}) {
			for z in ([]f32{-hl * .62, hl * .62}) { R: f32 = k == 3 ? .46 : .30; pen(b, .Plain, {.07, .07, .07}, .9); tube(b, {sx * (hw - .18), R, z}, {sx * (hw + .015), R, z}, R, R, 14); pen(b, .Metal, {.7, .7, .7}, .4); tube(b, {sx * (hw + .012), R, z}, {sx * (hw + .022), R, z}, R * .6, R * .55, 10) }
			pen(b, .Light, {1, .95, .85}, .8); box(b, {sx * hw * .72, .72, hl + .005}, {.15, .07, .012}); pen(b, .Light, {1, .06, .03}, .35); box(b, {sx * hw * .80, .78, -hl - .005}, {.09, .10, .012})
		}
		pen(b, .Plain, {.95, .95, .92}, .5); box(b, {0, .48, hl + .01}, {.165, .083, .008}); box(b, {0, .58, -hl - .01}, {.165, .083, .008})
		mesh_end(b, &m, hl + 1.5); M.vehicle[k] = m
	}
	for k in 0 ..< 4 { // people: trousers / skirt, hair and bag variants
		m := mesh_begin(b)
		leg := P_LEG[k]
		hair := P_HAIR[k]
		skin := vec3{.88, .72, .60}
		if k == 1 || k == 3 { pen(b, .Plain, leg, .9); tube(b, {0, .48, 0}, {0, .95, 0}, .20, .13, 9); pen(b, .Plain, skin, .7); for sx in ([]f32{-.07, .07}) do tube(b, {sx, .05, 0}, {sx, .5, 0}, .038, .05, 6) } else { pen(b, .Plain, leg, .9); for sx in ([]f32{-.08, .08}) do tube(b, {sx, .05, 0}, {sx, .92, 0}, .052, .082, 7) }
		pen(b, .Plain, {.14, .12, .11}, .6); for sx in ([]f32{-.08, .08}) do box(b, {sx, .035, .035}, {.045, .035, .12})
		pen(b, .Plain, 1, .9, 0, true); tube(b, {0, .88, 0}, {0, 1.38, 0}, .145, .165, 10); sphere(b, {0, 1.38, 0}, {.185, .085, .11}, 10, 6)
		for sx in ([]f32{-1, 1}) { tube(b, {sx * .19, 1.37, 0}, {sx * .225, 1.08, .02}, .05, .042, 6); pen(b, .Plain, skin, .7); tube(b, {sx * .225, 1.08, .02}, {sx * .18, .86, .10}, .036, .03, 6); pen(b, .Plain, 1, .9, 0, true) }
		pen(b, .Plain, skin, .6); tube(b, {0, 1.42, 0}, {0, 1.52, 0}, .05, .05, 7, false); sphere(b, {0, 1.60, .01}, {.085, .115, .10}, 10, 8)
		pen(b, .Plain, hair, .6); sphere(b, {0, 1.64, -.02}, {.098, .105, .108}, 10, 8); if k == 1 do sphere(b, {0, 1.52, -.06}, {.09, .16, .06}, 8, 6)
		if k == 0 || k == 3 { pen(b, .Plain, k == 0 ? vec3{.12, .13, .15} : vec3{.55, .25, .18}, .8); sphere(b, {0, 1.18, -.19}, {.14, .20, .09}, 8, 6) }
		mesh_end(b, &m, 1.9); M.person[k] = m
	}
	{
		m := mesh_begin(b) // surfer sitting on a board
		pen(b, .Plain, {.95, .93, .85}, .3); sphere(b, {0, .04, 0}, {.27, .04, 1.25}, 12, 6); pen(b, .Plain, {.07, .08, .10}, .6); tube(b, {0, .06, -.2}, {0, .62, -.15}, .13, .17, 8); for sx in ([]f32{-1, 1}) { tube(b, {sx * .17, .58, -.15}, {sx * .24, .15, .15}, .05, .04, 6) }; pen(b, .Plain, {.12, .09, .08}, .7); sphere(b, {0, .80, -.13}, {.10, .13, .11}, 8, 6)
		mesh_end(b, &m, 1.5); M.surfer = m
		m = mesh_begin(b) // black kite (tombi), wings spread
		pen(b, .Plain, {.33, .24, .17}, .9); sphere(b, 0, {.07, .07, .28}, 8, 6)
		for sx in ([]f32{-1, 1}) { quad(b, {0, .02, .12}, {sx * .42, .10, .16}, {sx * .42, .10, -.12}, {0, .02, -.14}); quad(b, {sx * .42, .10, .16}, {sx * .80, .05, .02}, {sx * .74, .05, -.14}, {sx * .42, .10, -.12}) }
		quad(b, {-.05, 0, -.2}, {.05, 0, -.2}, {.13, 0, -.45}, {-.13, 0, -.45})
		mesh_end(b, &m, 1); M.kite = m
	}
	b.xf = 1
}
@(private = "file") P_LEG := [4]vec3{{.20, .23, .32}, {.16, .16, .18}, {.55, .50, .42}, {.18, .22, .38}}
@(private = "file") P_HAIR := [4]vec3{{.10, .08, .07}, {.12, .09, .08}, {.32, .22, .15}, {.62, .61, .60}}
@(private = "file") VEH := [4][4]f32{{1.70, .74, 1.86, .28}, {2.05, .84, 1.48, 1.0}, {2.6, .92, 2.6, .2}, {4.9, 1.18, 2.95, .1}} // half length, half width, height, bonnet
