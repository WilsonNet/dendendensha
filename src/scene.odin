// Per-frame scene: sky and light for the hour, cameras, and every moving object.
package enoden

import "core:math"
import "core:math/linalg"

Season :: enum { Spring, Summer, Autumn, Winter }
Weather :: enum { Clear, Cloudy, Rain, Mist }
SEASON_JA := [Season]string{.Spring = "春", .Summer = "夏", .Autumn = "秋", .Winter = "冬"}
SEASON_DAY := [Season]f32{.Spring = 95, .Summer = 205, .Autumn = 325, .Winter = 15}

Env :: struct {
	season:                        Season,
	weather:                       Weather,
	rain, wet, cloud, fog:         f32,
	hour_off:                      f64, // shifts the sun without touching the timetable
	time, exposure, night:         f32,
	sun_el:                        f32,
	lights_on:                     bool,
	dark:                          f32,
}
env: Env

sun_dir :: proc(hour, day: f32) -> vec3 {
	lat := f32(35.31) * math.RAD_PER_DEG
	b := math.TAU * (day - 81) / 364
	eot := (9.87 * math.sin(2 * b) - 7.53 * math.cos(b) - 1.5 * math.sin(b)) / 60
	ha := (hour + (139.52 - 135) / 15 + eot - 12) * 15 * math.RAD_PER_DEG
	dec := 23.45 * math.RAD_PER_DEG * math.sin(math.TAU * (284 + day) / 365)
	el := math.asin(math.sin(lat) * math.sin(dec) + math.cos(lat) * math.cos(dec) * math.cos(ha))
	az := math.atan2(-math.sin(ha), math.tan(dec) * math.cos(lat) - math.sin(lat) * math.cos(ha)) // from north, clockwise
	return {math.sin(az) * math.cos(el), math.sin(el), -math.cos(az) * math.cos(el)}
}

env_target :: proc(w: Weather) -> (rain, wet, cloud, fog: f32) {
	switch w {
	case .Clear: return 0, 0, .30, .000035
	case .Cloudy: return 0, 0, .72, .00008
	case .Rain: return .85, 1, .97, .00045
	case .Mist: return 0, .35, .80, .0022
	}
	return
}
env_snap :: proc() { env.rain, env.wet, env.cloud, env.fog = env_target(env.weather) }

env_step :: proc(f: ^Frame_U, dt: f32) {
	r, w, c, g := env_target(env.weather)
	env.rain = damp(env.rain, r, .25, dt); env.wet = damp(env.wet, w, .08, dt); env.cloud = damp(env.cloud, c, .2, dt); env.fog = damp(env.fog, g, .2, dt)
	hour := f32(math.mod((clock + env.hour_off) / 3600 + 24, 24))
	s := sun_dir(hour, SEASON_DAY[env.season])
	f.truesun = {s.x, s.y, s.z, f32(env.season)}
	el := math.asin(s.y)
	env.sun_el = el
	env.night = smooth(.06, -.14, s.y)
	overcast := smooth(.45, .98, env.cloud)
	if s.y > -.055 {
		deg := max(el * math.DEG_PER_RAD, -1)
		am := 1 / (max(s.y, 0) + .50572 * math.pow(deg + 6.07995, -1.6364))
		tau := vec3{.050, .112, .262} + vec3(.035 + env.fog * 60) + vec3{.013, .035, .002}
		k := vec3{math.exp(-tau.x * am), math.exp(-tau.y * am), math.exp(-tau.z * am)} * 7.2 * smooth(-.055, .015, s.y)
		k *= 1 - overcast * .93
		f.sun = {s.x, max(s.y, .02), s.z, 0}
		f.sun.xyz = linalg.normalize(f.sun.xyz)
		f.suncol = {k.x, k.y, k.z, env.night}
	} else {
		m := linalg.normalize(vec3{-s.x, max(-s.y * .8, .28), -s.z * .7 + .2})
		k := smooth(-.055, -.16, s.y) * (1 - overcast * .9) * .030
		f.sun = {m.x, m.y, m.z, 1}
		f.suncol = {k * .62, k * .78, k * 1.1, env.night}
	}
	// eye adaptation from the light that is available
	lum := .23 + 1.2 * max(s.y, 0) * (1 - overcast * .55) + .55 * smooth(-.12, .12, s.y) * (1 - overcast * .3)
	target := .88 / math.pow(lum, 1.05) * (1 + env.night * .55)
	target = math.lerp(target, 1.9, env.dark)
	if env.exposure == 0 do env.exposure = target
	env.exposure = damp(env.exposure, target, 1.6, dt)
	f.fwd.w = env.exposure
	f.wx = {env.rain, env.wet, env.cloud, env.fog}
	f.cam.w = env.time
	f.misc.w = el
	f.cabp = {view.cab ? 1 : 0, max(env.night, env.dark), view.cab ? 5 : 26, 0}
	env.lights_on = env.night > .12 || overcast > .8 || env.dark > .3
}

// ---------------------------------------------------------------- cameras
Cam_Mode :: enum { Cab, Chase, Trackside, Window, Drone, Bogie, Free }
CAM_NAMES := [Cam_Mode]string{.Cab = "Cab", .Chase = "Chase", .Trackside = "Lineside", .Window = "Passenger", .Drone = "Aerial", .Bogie = "Bogie", .Free = "Free"}
Cam :: struct {
	mode:        Cam_Mode,
	yaw, pitch:  f32,
	zoom:        f32,
	pos:         vec3, // free
	site:        vec3,
	site_s:      f32,
	have_site:   bool,
	sm_pos, sm_tgt: vec3,
	cut:         bool,
	side, retry: f32,
}
cam := Cam{zoom = 1, cut = true}

cam_set :: proc(m: Cam_Mode) {
	if m == .Free do cam.pos = view.pos
	if m == .Free { d := linalg.normalize(view.dir); cam.yaw = math.atan2(d.x, -d.z); cam.pitch = math.asin(d.y) } else { cam.yaw = 0; cam.pitch = 0 }
	cam.mode = m; cam.zoom = 1; cam.have_site = false; cam.cut = true
}
view: View

dir_of :: proc(yaw, pitch: f32) -> vec3 { return {math.sin(yaw) * math.cos(pitch), math.sin(pitch), -math.cos(yaw) * math.cos(pitch)} }

cam_step :: proc(dt: f32, move: vec3) {
	t := player
	b: [4]Body; bg: [6]mat4
	n, _ := train_bodies(t, &b, &bg)
	_ = n
	p := path_of(t)
	m := b[0].m
	X, Y, Z := m[0].xyz, m[1].xyz, m[2].xyz
	O := m[3].xyz
	view.up = {0, 1, 0}
	view.near = .08
	view.fov = 58 * math.RAD_PER_DEG / cam.zoom
	view.cab = false
	view.rain_glass = 0
	local :: proc(X, Y, Z: vec3, yaw, pitch: f32) -> vec3 { return linalg.normalize(Z * math.cos(yaw) * math.cos(pitch) - X * math.sin(yaw) * math.cos(pitch) + Y * math.sin(pitch)) }
	tt := env.time
	switch cam.mode {
	case .Cab:
		amp := min(t.v / 12, 1)
		bob := vec3{math.sin(tt * 7.3) * .004 + math.sin(tt * 2.1) * .006, (math.sin(tt * 11.7) + math.sin(tt * 17.1)) * .0028, 0} * amp
		view.pos = O + X * (CAB_X + bob.x) + Y * (2.42 + bob.y) + Z * (CAR_L - 1.36 - t.a * .03)
		look := cam.yaw
		if abs(cam.yaw) < .02 do look = -clamp(p.curv[idx(p, t.s + t.dir * 14)] * t.dir * 9, -.35, .35) * -1 // glance into curves
		view.dir = local(X, Y, Z, look, cam.pitch - .30)
		view.up = linalg.normalize(Y + X * bob.x * .4)
		view.fov = 70 * math.RAD_PER_DEG / cam.zoom
		view.cab = true
		view.near = .05
		view.rain_glass = env.rain
	case .Chase:
		mid := at(p, t.s - t.dir * train_len(t) * .45) + {0, 2.2, 0}
		base := tan_at(p, t.s - t.dir * 8) * t.dir
		fy := math.atan2(base.x, -base.z) + cam.yaw
		d := (train_len(t) * .62 + 7) / cam.zoom
		lift := vec3{0, 3.4 + d * math.tan(clamp(cam.pitch, -.1, 1.2)), 0}
		clear_from :: proc(q, mid, front: vec3) -> bool { return !blocked(q, mid) && !blocked(q, front) }
		front := at(p, t.s) + {0, 2.5, 0}
		cam.retry -= dt
		if cam.cut || cam.retry <= 0 { // choose the clearest quarter, keeping the present one when it works
			cam.retry = .7
			OFF := [6]f32{.42, -.42, .22, -.22, .75, -.75}
			if cam.cut || !clear_from(mid - dir_of(fy + cam.side, 0) * d + lift, mid, front) do for o in OFF do if clear_from(mid - dir_of(fy + o, 0) * d + lift, mid, front) { cam.side = o; break }
			if cam.side == 0 do cam.side = .22
		}
		want := mid - dir_of(fy + cam.side, 0) * d + lift
		want.y = max(want.y, ground(want.x, want.z) + 1.2)
		for _ in 0 ..< 9 { if !blocked(want, mid) && !blocked(want, at(p, t.s)+ {0, 2.5, 0}) do break; want.y += 2.4; want.xz = linalg.lerp(want.xz, mid.xz, .07) } // climb over roofs
		if cam.cut do cam.sm_pos = want
		cam.sm_pos = damp3(cam.sm_pos, want, blocked(cam.sm_pos, mid) ? 14 : 3.2, dt) // hurry out from behind a house
		cam.sm_pos.y = max(cam.sm_pos.y, ground(cam.sm_pos.x, cam.sm_pos.z) + .8)
		view.pos = cam.sm_pos
		view.dir = linalg.normalize(mid - view.pos)
		view.fov = 52 * math.RAD_PER_DEG
	case .Trackside:
		mid := at(p, t.s - t.dir * 8)
		if !cam.have_site || (t.s - cam.site_s) * t.dir > train_len(t) + 45 || abs(t.s - cam.site_s) > 230 {
			ahead := clamp(t.s + t.dir * (t.v > 1 ? 75 : 26), 5, p.len - 5)
			best := f32(-1e9)
			for k in 0 ..< 24 { // prefer open, slightly raised spots
				side: f32 = k % 2 == 0 ? 1 : -1
				s := clamp(ahead + f32(k / 2) * 6 * t.dir, 5, p.len - 5)
				q := off_at(p, s, side * (3.4 + hash1(k + int(ahead)) * 5.5))
				y := ground(q.x, q.z)
				_, occl := near_building(q.xz, 2.5)
				eye := vec3{q.x, max(y, at(p, s).y - 1) + 2.1, q.z}
				hid: f32
				for o in ([]f32{-55, -32, -14, 0, 14, 30}) do if blocked(eye, at(p, clamp(s + o * t.dir, 1, p.len - 1)) + {0, 2.2, 0}) do hid += o <= 0 ? 6 : 3
				sc := hash1(k * 3 + int(ahead)) * 2 - hid - (occl ? 60 : 0) + (at(p, s).y - y < 2 ? 3 : -8) + (s > 4100 && s < 6200 && side * -1 > 0 ? 5 : 0)
				if p.kind[idx(p, s)] == .Tunnel do sc -= 100
				if sc > best { best = sc; cam.site = {q.x, max(y, at(p, s).y - 1) + 1.5 + hash1(k + int(s)) * 1.4, q.z}; cam.site_s = s }
			}
			cam.have_site = true
			cam.sm_tgt = mid
		}
		view.pos = cam.site
		cam.sm_tgt = damp3(cam.sm_tgt, mid + {0, 1.9, 0}, 7, dt)
		view.dir = linalg.normalize(cam.sm_tgt - view.pos)
		view.fov = math.lerp(f32(54), 24, smooth(12, 110, linalg.length(mid - view.pos))) * math.RAD_PER_DEG / cam.zoom
	case .Window:
		// a seat on the seaward side
		sea := linalg.dot(X, vec3{0, 0, 1}) > 0 ? f32(1) : -1
		view.pos = O + X * (-sea * .35) + Y * (FLOOR + 1.32 + math.sin(tt * 9) * .002 * min(t.v, 8)) + Z * 5.9
		view.dir = local(X, Y, Z, -sea * -1 * (-1.25) + cam.yaw, cam.pitch - .04)
		view.fov = 64 * math.RAD_PER_DEG / cam.zoom
	case .Drone:
		mid := at(p, t.s - t.dir * train_len(t) * .5)
		yaw := tt * .045 + cam.yaw + 2.4
		d := 85 / cam.zoom
		view.pos = mid - dir_of(yaw, 0) * d + {0, 38 / cam.zoom + d * cam.pitch, 0}
		view.pos.y = max(view.pos.y, ground(view.pos.x, view.pos.z) + 9)
		high := view.pos
		for _ in 0 ..< 8 { if !blocked(high, mid + {0, 2.5, 0}) do break; high.y += 7 }
		if cam.cut do cam.sm_pos.y = high.y
		cam.sm_pos.y = damp(cam.sm_pos.y, high.y, 1.2, dt)
		view.pos.y = cam.sm_pos.y
		view.dir = linalg.normalize(mid + {0, 1, 0} - view.pos)
		view.fov = 46 * math.RAD_PER_DEG
	case .Bogie:
		view.pos = O + X * 1.75 + Y * .75 + Z * 6.4
		view.dir = local(X, Y, Z, -.13 - cam.yaw * -1, cam.pitch - .02)
	case .Free:
		view.dir = dir_of(cam.yaw, cam.pitch)
		r := linalg.normalize(linalg.cross(view.dir, vec3{0, 1, 0}))
		cam.pos += (view.dir * move.z + r * move.x + vec3{0, move.y, 0}) * dt
		cam.pos.y = max(cam.pos.y, max(ground(cam.pos.x, cam.pos.z), 0) + .5)
		view.pos = cam.pos
	}
	cam.cut = false
	d, r, ok := near_track(view.pos.x, view.pos.z)
	dark: f32 = 0
	if ok && d < 2.6 && r.path < 2 && path_ref(r.path).kind[r.i] == .Tunnel && view.pos.y < path_ref(r.path).p[r.i].y + 5 {
		q := path_ref(r.path)
		in_: f32 = 12
		for o in 1 ..= 12 do if q.kind[clamp(int(r.i) + o, 0, len(q.kind) - 1)] != .Tunnel || q.kind[clamp(int(r.i) - o, 0, len(q.kind) - 1)] != .Tunnel { in_ = f32(o); break }
		dark = in_ / 12
	}
	env.dark = damp(env.dark, dark, 4, dt)
}

// Is the sight line cut by a building or the ground?
// Every building around has to be asked: a low one may stand within the bounds of a tall one.
in_house :: proc(q: vec3) -> bool {
	if len(bld_grid) == 0 do near_building(q.xz, 0)
	k := [2]i32{i32(math.floor(q.x / 32)), i32(math.floor(q.z / 32))}
	for j in k.y - 1 ..= k.y + 1 do for i in k.x - 1 ..= k.x + 1 do for bi in bld_grid[{i, j}] {
		bd, e := &world.bld[bi], bld_box[bi]
		if q.y < (bd.y0 + bd.y1) / 2 + bd.h + 2.6 && q.x > e[0].x - .4 && q.x < e[1].x + .4 && q.z > e[0].y - .4 && q.z < e[1].y + .4 do return true
	}
	return false
}
blocked :: proc(a, b: vec3) -> bool {
	n := int(linalg.length(b - a) / 1.5) + 1
	for i in 0 ..< n {
		q := linalg.lerp(a, b, f32(i) / f32(n))
		if i > 1 && i < n - 2 && ground(q.x, q.z) > q.y do return true
		if in_house(q) do return true
	}
	return false
}

bld_grid: map[[2]i32][dynamic]int
bld_box: [][2]vec2
near_building :: proc(p: vec2, r: f32) -> (int, bool) {
	if len(bld_grid) == 0 { // filed under every cell a building touches: some blocks are longer than two cells
		bld_box = make([][2]vec2, len(world.bld))
		for &b, i in world.bld {
			lo, hi := b.pts[0], b.pts[0]
			for q in b.pts { lo = linalg.min(lo, q); hi = linalg.max(hi, q) }
			bld_box[i] = {lo, hi}
			for z in i32(math.floor(lo.y / 32)) ..= i32(math.floor(hi.y / 32)) do for x in i32(math.floor(lo.x / 32)) ..= i32(math.floor(hi.x / 32)) {
				if ([2]i32{x, z}) not_in bld_grid do bld_grid[{x, z}] = make([dynamic]int)
				append(&bld_grid[{x, z}], i)
			}
		}
	}
	k := [2]i32{i32(math.floor(p.x / 32)), i32(math.floor(p.y / 32))}
	for j in k.y - 1 ..= k.y + 1 do for i in k.x - 1 ..= k.x + 1 do for bi in bld_grid[{i, j}] {
		lo, hi := bld_box[bi][0], bld_box[bi][1]
		if p.x > lo.x - r && p.x < hi.x + r && p.y > lo.y - r && p.y < hi.y + r do return bi, true
	}
	return -1, false
}

// ---------------------------------------------------------------- moving things
scene_draw :: proc(f: ^Frame_U, dt: f32) {
	M := &models
	eye := view.pos
	lamp: f32 = env.lights_on ? 1 : .12
	for &t, ti in trains {
		b: [4]Body; bg: [6]mat4
		n, ng := train_bodies(&t, &b, &bg)
		if linalg.length(b[0].m[3].xyz - eye) > 1500 do continue
		gap := linalg.length(b[0].m[3].xyz - eye)
		cm := &M.car[t.liv]
		single := LIVERIES[t.liv].style == 3
		near := false
		for k in 0 ..< n {
			head := k == 0
			tail := k == n - 1
			mid := (b[k].m * vec4{0, 2, CAR_L / 2, 1}).xyz
			close := linalg.length(mid - eye) < 60
			if head do near = close
			own := head && t.player && view.cab // sunlight falls through the real windows
			par := vec4{head ? (env.lights_on || t.player ? 1 : .55) : 0, lamp + 2, tail ? 1 : 0, t.doors > .02 ? 1 : 0}
			plain := vec4{par.x, lamp, par.z, par.w}
			push_draw(close ? cm.body : cm.far, b[k].m, 1, par, own || !close)
			if close && !own do push_caster(cm.far, b[k].m)
			if k % 2 == 0 do push_draw(single ? M.panto_z : M.panto_hi, b[k].m * translate({0, 0, 7.4}), 1, plain)
			if !LIVERIES[t.liv].wood || k % 2 == 1 do push_draw(M.panto_lo, b[k].m * translate({0, 0, k % 2 == 0 ? 3.4 : 5.6}), 1, plain, false)
			left := t.side * t.dir > 0 ? f32(-1) : 1
			if b[k].flip do left = -left
			for sx in ([]f32{-1, 1}) do for z in ([]f32{2.62, 9.17}) do for hand, hi in ([]f32{1, -1}) {
				o := sx == left ? smooth(0, 1, t.doors) * .585 : 0
				push_draw(cm.door[hi], b[k].m * translate({sx * (CAR_W - .0375), 0, z - sx * hand * (.311 + o)}) * rot_y(sx > 0 ? 0 : math.PI), 1, plain, false)
			}
			if close do for sx in ([]f32{-1, 1}) do for i in 0 ..< 11 { // straps swing with the ride
				z := i < 9 ? 3.75 + f32(i) * .54 : .75 + f32(i - 9) * .6
				h := hash1(i * 5 + k * 41 + int(sx))
				sway := math.sin(env.time * (3.1 + h) + h * 20) * .05 * min(t.v / 8, 1)
				push_draw(M.strap, b[k].m * translate({sx * .70, 2.92, z}) * rot_x(clamp(t.a * .09, -.2, .2) + sway) * rot_z(sway * 1.3), 1, plain, false)
			}
		}
		for k in 0 ..< ng {
			push_draw(M.bogie, bg[k], 1)
			for z in ([]f32{-.82, .82}) do push_draw(M.wheelset, bg[k] * translate({0, .43, z}) * rot_x(t.wheel), 1)
		}
		if t.player {
			m := b[0].m
			par := vec4{0, lamp, 0, 0}
			incab := view.cab
			cab_rig_step(&t, dt)
			if incab || near do cab_rig_draw(m, lamp, incab)
			wv := front_windows(LIVERIES[t.liv].style)[0].v0 - .035
			push_draw(M.wiper, m * translate({0, wv, CAR_L + .032 - LIVERIES[t.liv].rake * (wv - 1.9)}) * rot_x(-LIVERIES[t.liv].rake) * rot_z(-view.wiper * .8), 1, par, incab)
			// headlights
			o := b[0].m * vec4{0, 1.55, CAR_L + .2, 1}
			fr := o.xyz - eye
			d := linalg.normalize(b[0].m[2].xyz - {0, .035, 0})
			f.headp = {fr.x, fr.y, fr.z, (env.lights_on ? 4.5 : 0) * (.35 + .65 * max(env.night, env.dark))}
			f.headd = {d.x, d.y, d.z, env.dark}
		}
	}
	blink := math.mod(env.time, 1.0) < .5
	for x in xheads {
		if linalg.length(x.pos - eye) > 500 do continue
		c := &world.cross[x.x]
		push_draw(M.xlamp, frame_mat(x.pos, x.face, {0, 1, 0}), 1, {c.ring && blink ? 1 : 0, c.ring && !blink ? 1 : 0, 0, 0})
	}
	for g in gates {
		if linalg.length(g.base - eye) > 600 do continue
		c := &world.cross[g.x]
		o := smooth(0, 1, clamp(c.open, 0, 1)) * 1.45
		push_draw(M.arm, frame_mat(g.base, g.dir * math.cos(o) + vec3{0, math.sin(o), 0}, abs(math.cos(o)) > .1 ? vec3{0, 1, 0} : -g.dir) * scale_m({1, 1, g.len}), 1, {c.ring && blink ? 1 : 0, 0, 0, 0})
	}
	for s in signals {
		if linalg.length(s.pos - eye) > 700 do continue
		a := signal_aspect(s)
		push_draw(M.signal, frame_mat(s.pos, s.face, {0, 1, 0}), 1, {a == 0 ? 1 : 0, a == 1 ? 1 : 0, a == 2 ? 1 : 0, 0})
	}
	place :: proc(k: Vehicle, pos, fwd: vec3) -> mat4 { // standing on both axles
		v := &models.vehicle[k]
		p, q := pos + fwd * v.axle[0], pos + fwd * v.axle[1]
		p.y, q.y = ground(p.x, p.z), ground(q.x, q.z)
		d := p - q
		d.y = clamp(d.y, -.25 * abs(v.axle[0] - v.axle[1]), .25 * abs(v.axle[0] - v.axle[1]))
		side := linalg.normalize(linalg.cross(vec3{0, 1, 0}, fwd)) * v.track * .5
		l, r := pos + side, pos - side
		yl, yr := ground(l.x, l.z), ground(r.x, r.z)
		up := linalg.normalize(vec3{0, 1, 0} - side * (clamp(yl - yr, -.25, .25) / (2 * linalg.dot(side, side))))
		return frame_mat({pos.x, max((yl + yr) / 2, q.y + (p.y - q.y) * -v.axle[1] / (v.axle[0] - v.axle[1])), pos.z}, d, up)
	}
	if opts.lineup % 10 == 9 do vehicle_lineup(eye)
	for &c, i in cars do if c.alive && linalg.length(c.pos - eye) < 520 {
		m := place(c.kind, c.pos, c.fwd)
		dark: f32 = env.lights_on ? 1 : 0
		vehicle_draw(c.kind, m, eye, c.tint, c.flake, dark, c.brake, i, c.roll, c.steer)
		if dark > 0 && env.night > .2 do push_draw(M.beam, m * translate({0, 0, M.vehicle[c.kind].len / 2}), 1, {env.night, 0, 0, 0}, false)
	}
	for &c, i in parked do if abs(c.pos.x - eye.x) < 330 && abs(c.pos.z - eye.z) < 330 {
		m := place(c.kind, c.pos, c.fwd)
		vehicle_draw(c.kind, m, eye, c.tint, c.flake, -1, false, i * 5)
		if (c.kind == .HiAce || c.kind == .Every || c.kind == .Jimny) && i % 3 == 0 && linalg.length(c.pos - eye) < 120 { // off to the waves
			h := hash1(i + 77)
			push_draw(M.board, m * translate({.18, M.vehicle[c.kind].h + .07, -.1}), h < .6 ? vec3{.93, .92, .87} : h < .8 ? {.90, .72, .30} : {.35, .62, .70})
		}
	}
	crowd_gather(eye, lamp)
	for i in 0 ..< 34 { // surfers waiting for a set off Shichirigahama and Koshigoe
		h, g := hash1(i * 2 + 900), hash1(i * 2 + 901)
		s := 4150 + h * 2100
		q := off_at(&world.down, s, 0)
		z := q.z + 60
		for dem(q.x, z) > -1.3 && z < q.z + 400 do z += 8
		p := vec3{q.x, .12 + math.sin(env.time * .8 + h * 40) * .22, z + 10 + g * 45}
		if linalg.length(p - eye) < 900 && env.night < .5 do push_draw(M.surfer, translate(p) * rot_y(h * 2 - 1 + math.PI) * rot_x(math.sin(env.time * .8 + h * 40 + 1) * .12), 1, 0, false)
	}
	if env.night < .3 do for i in 0 ..< 9 { // black kites circling over the bay
		h := hash1(i + 50)
		c := at(&world.down, 4300 + f32(i) * 240) + {0, 26 + h * 26, 40 + h * 60}
		a := env.time * (.16 + h * .12) + h * 9
		R := 22 + h * 24
		p := c + {math.cos(a) * R, math.sin(a * 1.7) * 3, math.sin(a) * R}
		if linalg.length(p - eye) < 700 do push_draw(M.kite, frame_mat(p, {-math.sin(a), 0, math.cos(a)}, linalg.normalize(vec3{-math.cos(a) * .5, 1, -math.sin(a) * .5})), 1, 0, false)
	}
	lights_pick(f, eye)
}

signal_aspect :: proc(s: Signal) -> int { // 0 stop, 1 caution, 2 clear
	bit := s.dir > 0 ? 0 : 1
	k := s.dir > 0 ? s.block : s.block - 1
	if k < 0 || k > 5 do return 0
	id := section[k]
	if id >= 0 && trains[id].dir == s.dir { t := &trains[id]; if (start_sig(s.block, s.dir) - t.s) * s.dir > -2 do return 2; return 0 }
	dest := s.dir > 0 ? k + 1 : k
	if id < 0 && berth[dest][bit] < 0 do return 1
	return 0
}
signals_init :: proc() {
	for n in 0 ..= 6 do for d in ([]f32{1, -1}) {
		if (n == 0 && d < 0) || (n == 6 && d > 0) do continue
		s := start_sig(n, d)
		p := d > 0 ? &world.down : &world.up
		t := tan_at(p, s) * d
		q := at(p, s) - right_of(t) * 2.35 // left of the driver
		append(&signals, Signal{d > 0 ? 0 : 1, s, d, n, q, -t})
	}
}

lights_pick :: proc(f: ^Frame_U, eye: vec3) {
	n := 0
	best: [16]struct { d: f32, i: int }
	on := env.night > .15 || env.cloud > .95
	fw := linalg.normalize(view.dir)
	for l, i in lamps {
		if !on && !l.always do continue
		e := l.pos - eye
		if abs(e.x) > 130 || abs(e.z) > 130 do continue
		d := linalg.length(e) + (linalg.dot(e, fw) < -l.r ? 200 : 0)
		if d > 130 do continue
		j := n
		if n < 16 do n += 1
		else if best[15].d <= d do continue
		else do j = 15
		for j > 0 && best[j - 1].d > d { best[j] = best[j - 1]; j -= 1 }
		best[j] = {d, i}
	}
	for k in 0 ..< n {
		l := lamps[best[k].i]
		e := l.pos - eye
		g := 1.5 * smooth(130, 95, best[k].d)
		f.lights[k * 2] = {e.x, e.y, e.z, l.r}
		f.lights[k * 2 + 1] = {l.col.x * g, l.col.y * g, l.col.z * g, 0}
	}
	f.misc.z = f32(n)
}
