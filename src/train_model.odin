// Rolling stock, cab, road vehicles and people. Car space: +z towards the front, +x to the left, y = 0 at rail top.
package enoden

import "../forge"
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
	style:               int, // front: 0 three windows, 1 framed panorama, 2 full-width, 3 panorama with centre lamp
	rake:                f32,
}
LIVERIES := [5]Livery{
	{"300形 305編成", "Series 300, 1960", {.225, .43, .315}, {.92, .83, .59}, {.225, .43, .315}, {.92, .83, .59}, {.36, .37, .36}, false, true, {"305", "355"}, 1.0, 0, 0},
	{"1000形", "Series 1000, 1979", {.205, .455, .36}, {.94, .90, .78}, {.94, .90, .78}, {.94, .90, .78}, {.50, .52, .51}, false, false, {"1001", "1051"}, 1.12, 1, .06},
	{"2000形", "Series 2000, 1990", {.18, .41, .325}, {.94, .90, .77}, {.94, .90, .77}, {.94, .90, .77}, {.50, .52, .51}, true, false, {"2001", "2051"}, 1.2, 2, .09},
	{"10形", "Series 10, 1997", {.165, .185, .37}, {.94, .88, .72}, {.165, .185, .37}, {.84, .67, .30}, {.40, .42, .44}, false, false, {"10", "60"}, 1.25, 3, .02},
	{"20形", "Series 20, 2002", {.185, .43, .335}, {.94, .89, .73}, {.185, .43, .335}, {.86, .69, .32}, {.42, .44, .43}, false, false, {"22", "62"}, 1.3, 3, .02},
}
Car_Model :: struct { body, far: Mesh, door: [2]Mesh } // far: light version beyond 60 m, also the shadow caster
Models :: struct {
	car:                                    [5]Car_Model,
	bogie, wheelset, panto_lo, panto_hi, panto_z: Mesh,
	lever, brake, needle, wiper, pilot, strap: Mesh,
	arm, xlamp, signal:                     Mesh,
	vehicle:                                [4]Mesh,
	person, seated:                         [4]Mesh,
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
	// ---- under floor
	pen(b, .Plain, {.20, .20, .20}, .85); box2(b, {-1.1, .82, .35}, {1.1, FLOOR - .02, CAR_L - .4})
	r := Rng{77}
	for z := f32(1.5); z < 7.2; { w := rr(&r, .5, 1.25); for sx in ([]f32{-1, 1}) { pen(b, .Plain, vec3(rr(&r, .24, .36)), .8); box2(b, {min(sx * .55, sx * 1.12), .36 + rnd(&r) * .14, z}, {max(sx * .55, sx * 1.12), .84, z + w}) }; z += w + .16 }
	mesh_end(b, &m, 8.5)
	m.r = 14
	return m
}

models_build :: proc(b: ^Builder) {
	M := &models
	for L, i in LIVERIES {
		v0, i0 := len(b.v), len(b.i)
		M.car[i].far = car_body(b, L, L.no[0])
		append(&forge.bake_list, forge.Bake{b, v0, len(b.v), i0, len(b.i), .05, .03})
		M.car[i].body = car_detail(b, L, L.no[0])
		for &d, k in M.car[i].door do d = door_leaf(b, L, k == 0 ? 1 : -1)
	}
	gear_build(b)
	forge.bake_all()
	cab_rig_build()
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
