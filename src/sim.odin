// Train dynamics, single-line working between the five passing places, timetable, crossings, traffic and passengers.
package enoden

import "core:math"
import "core:math/linalg"

SET_L :: f32(24.9)
DOWN_ARR := [15]f32{0, 78, 168, 272, 428, 535, 808, 958, 1130, 1330, 1660, 1780, 2045, 2120, 2235}
DOWN_DEP := [15]f32{0, 98, 188, 300, 448, 695, 828, 978, 1155, 1535, 1680, 1955, 2065, 2140, 2550}
UP_ARR := [15]f32{2205, 2115, 2015, 1745, 1598, 1435, 1315, 1085, 865, 535, 385, 260, 160, 95, 0}
UP_DEP := [15]f32{2490, 2135, 2035, 1925, 1618, 1505, 1335, 1175, 885, 665, 405, 280, 180, 115, 0}
UP_LAG :: f32(2550)  // an up service leaves Kamakura this long after its down service left Fujisawa
CYCLE :: f32(5040)   // six trains, one every 14 minutes
NOTCHES :: 5
NOTCH_F := [6]f32{0, .42, .72, 1, 1, 1}        // share of starting effort
NOTCH_V := [6]f32{0, 2.8, 5.8, 9.2, 12.0, 15.0} // balancing speed, m/s
BRAKES :: 8          // 1..7 service, 8 emergency

Train :: struct {
	liv, sets:                    int,
	dir:                          f32,  // +1 towards Kamakura
	s, v, a:                      f32,  // front of the train on its own path
	notch, brake:                 int,
	bc, mr, amps:                 f32,  // brake cylinder and main reservoir kPa, motor current
	doors:                        f32,  // 0 shut .. 1 open
	door_cmd:                     bool,
	side:                         f32,  // open side, along increasing chainage
	next:                         int,  // station index
	t0:                           f64,  // departure of this service from its terminus
	dwell:                        f32,
	node, going:                  int,  // place it stands in / section it holds (-1 none)
	wheel:                        f32,
	player, ats, emg:             bool,
	odo:                          f32,
	jerk, last_a:                 f32,
	slip:                         f32,
}
trains: [6]Train
player: ^Train
clock: f64 // seconds since midnight
section: [6]int // holder of the single line k..k+1, -1 free
berth: [7][2]int // holder of a passing place: [down, up]

Result :: struct { st: int, err, late: f32, pts: int }
Duty :: struct {
	results:    [dynamic]Result,
	score:      int,
	msg:        string,
	msg_t:      f32,
	jolts:      int,
	over_t:     f32,
	finished:   bool,
	served:     int, // station whose doors were opened last
}
duty: Duty

train_len :: proc(t: ^Train) -> f32 { return f32(t.sets) * SET_L }
path_of :: proc(t: ^Train) -> ^Path { return t.dir > 0 ? &world.down : &world.up }
down_s :: proc(t: ^Train, s: f32) -> f32 { return t.dir > 0 ? s : world.u2d[idx(&world.up, s)] }
to_path :: proc(dir, sd: f32) -> f32 { return dir > 0 ? sd : world.d2u[idx(&world.down, sd)] }
stop_target :: proc(t: ^Train, st: int) -> f32 { // front position when berthed centrally
	c := to_path(t.dir, (stops[st].s0 + stops[st].s1) / 2)
	f := c + t.dir * train_len(t) / 2
	if st == 0 do f = t.dir > 0 ? 3 + train_len(t) : 3
	if st == 14 { e := path_of(t).len; f = t.dir > 0 ? e - 3 : e - 3 - train_len(t) }
	return f
}
// Where the starting signal of a passing place stands for a direction (own chainage).
start_sig :: proc(node: int, dir: f32) -> f32 {
	if node == 0 do return dir > 0 ? 64 : 0
	if node == 6 do return dir > 0 ? world.down.len : world.up.len - 64
	l := world.loops[node - 1]
	return dir > 0 ? l.b - 4 : l.ua + 4
}
place_of :: proc(sd: f32) -> (node: int, inside: bool) { // passing place at or before a down chainage
	if sd < 66 do return 0, true
	for l, i in world.loops { if sd < l.a do return i, false; if sd <= l.b do return i + 1, true }
	if sd > world.down.len - 66 do return 6, true
	return 5, false
}
sched :: proc(t: ^Train, st: int) -> (arr, dep: f64) {
	if t.dir > 0 do return t.t0 + f64(DOWN_ARR[st]), t.t0 + f64(st == 14 ? UP_LAG : DOWN_DEP[st])
	return t.t0 + f64(UP_ARR[st]), t.t0 + f64(st == 0 ? CYCLE - UP_LAG : UP_DEP[st])
}

// Lay out all six trains by the timetable; the player's service is about to leave station `st`.
sim_start :: proc(st: int, dir: f32, hour: f64, liv, sets: int) {
	first := math.floor(hour * 3600 / 840) * 840
	clock = first
	off := dir > 0 ? f64(DOWN_DEP[st]) : f64(UP_LAG + UP_DEP[st])
	if (st == 14 && dir > 0) || (st == 0 && dir < 0) do off = 0
	clock = first - 35
	base := first - off // down departure of the player's circuit
	for &k in section do k = -1
	for &k in berth do k = {-1, -1}
	for i in 0 ..< 6 {
		t := &trains[i]
		t^ = Train{liv = i == 0 ? liv : (i * 2 + 1) % 5, sets = i == 0 ? sets : 2, mr = 780, bc = 300, brake = 6, going = -1}
		b := base + f64(i) * 840
		ph := math.mod(clock - b + f64(CYCLE) * 4, f64(CYCLE))
		t.t0 = clock - ph
		if ph >= f64(UP_LAG) - 60 { t.dir = -1; t.t0 += f64(UP_LAG) } else do t.dir = 1
		if i == 0 { t.dir = dir; t.t0 = dir > 0 ? base : base + f64(UP_LAG); t.player = true }
		place(t, i, i == 0 ? st : -1)
	}
	player = &trains[0]
	player.door_cmd = true
	player.doors = 1
	player.side = dir > 0 ? stops[st].side_down : stops[st].side_up
	player.next = st
	clear(&duty.results)
	duty = Duty{results = duty.results, served = st}
	for &c in world.cross { c.ring = false; c.open = 1 }
	people_reset()
}

@(private = "file")
place :: proc(t: ^Train, id, at_st: int) {
	n := t.dir > 0 ? 1 : -1
	st := t.dir > 0 ? 0 : 14
	stand := at_st
	if at_st < 0 {
		for st >= 0 && st < 15 {
			_, dep := sched(t, st)
			if clock < dep do break
			st += n
		}
		st = clamp(st, 0, 14)
		arr, _ := sched(t, st)
		if clock >= arr - 5 || (st == 0 && t.dir > 0) || (st == 14 && t.dir < 0) do stand = st
	} else do st = at_st
	t.next = st
	target := stop_target(t, st)
	t.s = target
	if stand < 0 { // between stations: interpolate, but only inside passing places or clear line
		_, dep := sched(t, st - n)
		arr, _ := sched(t, st)
		u := f32((clock - dep) / max(arr - dep, 1))
		t.s = math.lerp(stop_target(t, st - n), target, clamp(u, 0.05, 0.95))
		t.v = 5
		t.brake = 0
		t.bc = 0
	} else { t.door_cmd = false; t.dwell = 0 }
	node, in_ := place_of(down_s(t, t.s))
	bit := t.dir > 0 ? 0 : 1
	if in_ && berth[node][bit] < 0 { t.node = node; claim(node, bit, id) } else {
		if in_ do node = t.dir > 0 ? node - 1 : node
		k := clamp(node, 0, 5)
		for section[k] >= 0 || berth[t.dir > 0 ? k + 1 : k][bit] >= 0 { // fall back to the previous free passing place
			k -= n
			if k < 0 || k > 5 do break
		}
		k = clamp(k, 0, 5)
		section[k] = id
		dest := t.dir > 0 ? k + 1 : k
		claim(dest, bit, id)
		t.node = t.dir > 0 ? k : k + 1
		t.going = k
		if k != node { l := start_sig(t.node, t.dir); t.s = l + t.dir * 30; for t.next > 0 && t.next < 14 && (stop_target(t, t.next) - t.s) * t.dir < 0 do t.next += n }
	}
}
@(private = "file")
claim :: proc(node, bit, id: int) { berth[node][bit] = id; if node == 0 || node == 6 do berth[node][1 - bit] = id }
@(private = "file")
release :: proc(node, id: int) { for &b in berth[node] do if b == id do b = -1 }

// Farthest point the train may run to; claims the next section when it is ready to go.
authority :: proc(t: ^Train, id: int, want: bool) -> f32 {
	bit := t.dir > 0 ? 0 : 1
	if t.going < 0 {
		k := t.dir > 0 ? t.node : t.node - 1
		sig := start_sig(t.node, t.dir)
		if k < 0 || k > 5 do return sig
		dest := t.dir > 0 ? k + 1 : k
		if want && abs(sig - t.s) < 200 && section[k] < 0 && berth[dest][bit] < 0 {
			section[k] = id
			claim(dest, bit, id)
			t.going = k
		} else do return sig
	}
	dest := t.dir > 0 ? t.going + 1 : t.going
	lim := start_sig(dest, t.dir)
	tail := t.s - t.dir * train_len(t)
	out := start_sig(t.node, t.dir)
	if (tail - out) * t.dir > 6 do release(t.node, id)
	enter: f32
	if dest == 0 do enter = 66
	else if dest == 6 do enter = world.down.len - 66
	else { l := world.loops[dest - 1]; enter = t.dir > 0 ? l.a + 2 : l.ub - 2 }
	if (tail - enter) * t.dir > 0 { section[t.going] = -1; t.node = dest; t.going = -1 }
	return lim
}

grade_at :: proc(p: ^Path, s: f32) -> f32 { a, b := at(p, s - 12), at(p, s + 12); return (b.y - a.y) / 24 }
limit_at :: proc(t: ^Train) -> f32 { // the whole train must respect the board
	p := path_of(t)
	m: f32 = 99
	for o: f32 = 0; o <= train_len(t); o += 6 do m = min(m, p.lim[idx(p, t.s - t.dir * o)])
	return m
}
limit_ahead :: proc(t: ^Train, dist: f32) -> (v, d: f32) {
	p := path_of(t)
	c := limit_at(t)
	for o: f32 = 0; o < dist; o += 4 { l := p.lim[idx(p, t.s + t.dir * o)]; if l < c - .1 do return l, o }
	return c, dist
}

@(private = "file")
step_player :: proc(t: ^Train, dt, rain: f32) {
	if t.emg do t.brake = BRAKES
	n := t.brake > 0 || t.doors > .02 ? 0 : t.notch
	mass: f32 = 44000
	fmax: f32 = 31000
	frac := NOTCH_F[n]
	f := n > 0 ? min(fmax * frac * clamp((NOTCH_V[n] - t.v) / (NOTCH_V[n] * .28), 0, 1), 205000 / max(t.v, .5)) : 0
	grip := math.lerp(f32(9), 1.15, rain) // wheelslip on wet rail with full power
	t.slip = damp(t.slip, n >= 4 && t.v < 4 && rain > .4 && f / mass > grip * .55 ? 1 : 0, 3, dt)
	f *= 1 - t.slip * .55
	t.amps = damp(t.amps, n > 0 ? 90 + f / fmax * 380 : 0, 5, dt)
	want := t.brake == BRAKES ? f32(440) : f32(t.brake) * 52
	t.bc += clamp(want - t.bc, -230 * dt, 330 * dt)
	t.mr = clamp(t.mr - max(want - t.bc, 0) * dt * .05 + (t.mr < 700 ? 14 : 4) * dt, 300, 800)
	kmh := t.v * 3.6
	p := path_of(t)
	mid := t.s - t.dir * train_len(t) / 2
	curve := abs(p.curv[idx(p, mid)])
	res := (2.0 + .035 * kmh + .0009 * kmh * kmh) * .00981 + curve * 600 * .00981 * .9
	slope := -9.81 * grade_at(p, mid) * t.dir
	brk := t.bc / 364 * math.lerp(f32(1.02), .86, rain)
	a := f / mass + slope
	drag := res + brk
	if t.v > .02 do a -= drag
	else if abs(a) <= drag { a = 0; t.v = 0 } else do a -= math.sign(a) * drag
	t.v += a * dt
	if t.v < 0 { t.v = 0; if slope < 0 && brk < .05 do t.v = 0 }
	t.jerk = damp(t.jerk, abs(a - t.last_a) / max(dt, .001), 4, dt)
	if t.v == 0 && abs(t.last_a) > .62 && t.odo > 5 && t.brake > 3 { duty.jolts += 1; say("Hard stop: ease off before standstill", 3) }
	t.last_a = a
	t.a = damp(t.a, a, 6, dt)
}

say :: proc(m: string, t: f32) { duty.msg = m; duty.msg_t = t }

@(private = "file")
step_auto :: proc(t: ^Train, lim, target, dt: f32) {
	d := min((lim - t.s) * t.dir - 1.5, (target - t.s) * t.dir)
	vt := min(limit_at(t), 11.4)
	p := path_of(t)
	for o: f32 = 0; o < 130; o += 6 { l := p.lim[idx(p, t.s + t.dir * o)]; vt = min(vt, math.sqrt(l * l + 2 * .55 * o)) }
	vt = min(vt, math.sqrt(max(2 * .58 * (d - .15), 0)))
	if d < .25 { vt = 0; if t.v < .3 do t.v = 0 }
	a := clamp((vt - t.v) * 1.4, -1.1, .58 * (1 - t.v / 16))
	t.v = max(t.v + a * dt, 0)
	if vt > .4 && t.v < .3 do t.v = .3
	t.a = damp(t.a, a, 5, dt)
	t.amps = a > .05 ? 300 : 0
	t.bc = a < -.1 ? -a * 300 : t.v == 0 ? 250 : 0
}

autopilot: bool

sim_step :: proc(dt, rain: f32) {
	clock += f64(dt)
	duty.msg_t -= dt
	for &t, id in trains {
		n := t.dir > 0 ? 1 : -1
		arr, dep := sched(&t, t.next)
		target := stop_target(&t, t.next)
		stopped := t.v < .02
		berthed := stopped && abs(t.s - target) < (t.player && !autopilot ? 3.6 : .6)
		last := (t.dir > 0 && t.next == 14) || (t.dir < 0 && t.next == 0)
		drive := t.player && !autopilot
		ready := !t.door_cmd && t.doors < .02
		lim := authority(&t, id, drive ? true : (!berthed || (clock >= dep && ready)))
		if drive {
			ats_check(&t, lim, dt)
			step_player(&t, dt, rain)
			if berthed && t.door_cmd && duty.served != t.next { // doors opened at a new stop
				duty.served = t.next
				late := f32(clock - arr)
				err := (t.s - target) * t.dir
				pts := int(clamp(60 - abs(err) * 22, 0, 60)) + int(clamp(30 - max(late - 15, 0) * .25, 0, 30)) + max(10 - duty.jolts * 5, 0)
				append(&duty.results, Result{t.next, err, late, pts})
				duty.score += pts
				duty.jolts = 0
				say(abs(err) < .35 ? "Perfect stop" : abs(err) < 1.2 ? "Good stop" : "Stopped off the mark", 4)
				if last do duty.finished = true
			}
			if duty.served == t.next && !last && ready && (t.s - target) * t.dir > 6 do t.next += n
			if !t.door_cmd && duty.served != t.next && (t.s - target) * t.dir > 14 && !last { say("Station overrun", 4); append(&duty.results, Result{t.next, 99, 0, 0}); duty.served = t.next; t.next += n }
		} else {
			step_auto(&t, lim, target, dt)
			t.notch = t.amps > 0 ? 4 : 0
			t.brake = t.bc > 0 ? 3 : 0
			if berthed {
				t.dwell += dt
				if last && t.dwell > 40 && !t.player { turn(&t); continue }
				if t.player && duty.served != t.next { duty.served = t.next; append(&duty.results, Result{t.next, (t.s - target) * t.dir, f32(clock - arr), 0}) }
				t.door_cmd = t.dwell > .8 && (clock < dep - 7 || t.dwell < 14) && !(t.dwell > 14 && clock > dep - 7)
				if last do t.door_cmd = t.dwell > .8
				t.side = t.dir > 0 ? stops[t.next].side_down : stops[t.next].side_up
				if clock >= dep && t.dwell > 20 && t.doors < .02 && !last && t.going >= 0 { t.next += n; t.dwell = 0 }
				else if clock >= dep && t.dwell > 20 && t.doors < .02 && !last { // mid-section stop already owns the road
					k, in_ := place_of(down_s(&t, t.s)); _ = k
					if !in_ { t.next += n; t.dwell = 0 }
				}
			}
			if t.player && last && berthed do duty.finished = true
		}
		t.s += t.v * t.dir * dt
		t.odo += t.v * dt
		t.wheel += t.v * dt / .43
		t.doors = clamp(t.doors + (t.door_cmd ? dt : -dt) / 1.5, 0, 1)
		end := path_of(&t).len
		if t.dir > 0 && t.s > end - .9 { t.s = end - .9; t.v = 0 }
		if t.dir < 0 && t.s < .9 { t.s = .9; t.v = 0 }
	}
	crossings_step(dt)
}

@(private = "file")
turn :: proc(t: ^Train) { // change ends at a terminus
	old := down_s(t, t.s - t.dir * train_len(t))
	if t.dir > 0 do t.t0 += f64(UP_LAG)
	else do t.t0 += f64(CYCLE - UP_LAG)
	t.dir = -t.dir
	t.s = to_path(t.dir, old)
	t.next = t.dir > 0 ? 0 : 14
	t.s = stop_target(t, t.next)
	t.node = t.dir > 0 ? 0 : 6
	t.going = -1
	t.dwell = 0
	t.v = 0
}
player_turn :: proc() { turn(player); duty.served = player.next; duty.finished = false; player.door_cmd = true; player.side = player.dir > 0 ? stops[0].side_down : stops[14].side_up; clear(&duty.results); duty.score = 0 }

@(private = "file")
ats_check :: proc(t: ^Train, lim, dt: f32) {
	d := (lim - t.s) * t.dir
	vmax := limit_at(t) + 1.6
	was := t.ats
	red := d < 400 && t.v > math.sqrt(max(2 * .80 * (d - 2), 0)) + .4
	over := t.v > vmax
	t.ats = red || over || (t.ats && t.v > vmax - 1.4 && t.v > .5)
	if t.v > limit_at(t) + .6 do duty.over_t += dt
	if t.ats {
		if !was do say(red ? "ATS: signal at stop" : "ATS: over the speed limit", 3)
		t.notch = 0
		t.brake = max(t.brake, red ? BRAKES : 5)
	} else if was && !t.emg do t.brake = min(t.brake, 5)
	if d < -1 && t.going < 0 do t.emg = true
	if t.emg && t.v == 0 { t.emg = false; t.brake = 7 }
}

door_toggle :: proc() {
	t := player
	if t.v > .05 { say("Doors are locked while moving", 2); return }
	if t.door_cmd {
		_, dep := sched(t, t.next)
		if clock < dep - 12 && !duty.finished && !lesson.on { say("Wait for departure time (hold T to pass time)", 3); return }
		t.door_cmd = false
		return
	}
	target := stop_target(t, t.next)
	if abs(t.s - target) > 3.6 {
		say((target - t.s) * t.dir > 0 ? "Short of the stop marker" : "Past the stop marker", 3)
		return
	}
	t.side = t.dir > 0 ? stops[t.next].side_down : stops[t.next].side_up
	t.door_cmd = true
}

@(private = "file")
crossings_step :: proc(dt: f32) {
	for &c in world.cross {
		ring := false
		for &t in trains {
			sd := down_s(&t, t.s)
			d := (c.s - sd) * t.dir
			clear_ := d < -(train_len(&t) + 3)
			if clear_ do continue
			if d < 3 { ring = true; break }
			moving := t.v > .4 || (t.doors < .02 && !t.door_cmd && t.brake == 0 && t.player)
			// a train that will stop before the crossing does not close it yet
			stop_d := (stop_target(&t, t.next) - t.s) * t.dir
			if stop_d > -1 && stop_d < d - 4 && (t.v < 5 || stop_d < 60) && d > 25 do continue
			if t.going < 0 { sg := (start_sig(t.node, t.dir) - t.s) * t.dir; if sg > 0 && sg < d - 2 do continue }
			if moving && d < max(70, t.v * 17) { ring = true; break }
		}
		c.ring = ring
		c.open = clamp(c.open + (ring ? -dt / 5 : dt / 3.5), -.25, 1)
	}
}
crossing_down :: proc(c: ^Crossing) -> bool { return c.ring || c.open < .7 }

// ---- car placement: bodies ride on the outer bogie and the shared articulation bogie
Body :: struct { m: mat4, flip: bool }
train_bodies :: proc(t: ^Train, out: ^[4]Body, bogies: ^[6]mat4) -> (nb, ng: int) {
	p := path_of(t)
	for k in 0 ..< t.sets {
		front := t.s - t.dir * (f32(k) * SET_L + .25)
		joint := front - t.dir * CAR_L
		b0, b1 := front - t.dir * (CAR_L - BOGIE_END), joint - t.dir * BOGIE_END
		P0, PJ, P1 := at(p, b0), at(p, joint), at(p, b1)
		out[nb] = {frame_mat(PJ, P0 - PJ, {0, 1, 0}), false}
		out[nb + 1] = {frame_mat(PJ, P1 - PJ, {0, 1, 0}), true}
		nb += 2
		for s in ([]f32{b0, joint, b1}) { bogies[ng] = frame_mat(at(p, s), tan_at(p, s) * t.dir, {0, 1, 0}); ng += 1 }
	}
	return
}

// ---- road traffic
Car :: struct { road: int, s, v, dir: f32, kind: int, tint, pos, fwd: vec3, alive: bool, pull: f32 }
cars: [70]Car
road_len: []f32
road_ends: map[[2]i32][dynamic]int
@(private = "file") tr_rng := Rng{31337}
TINTS := [?]vec3{{.95, .95, .95}, {.93, .93, .94}, {.14, .15, .16}, {.62, .64, .66}, {.80, .81, .82}, {.55, .10, .10}, {.14, .24, .42}, {.70, .78, .76}, {.86, .80, .68}}
@(private = "file") ekey :: proc(p: vec2) -> [2]i32 { return {i32(math.round(p.x * 2)), i32(math.round(p.y * 2))} }

traffic_init :: proc() {
	road_len = make([]f32, len(world.roads))
	for &r, i in world.roads {
		for k in 0 ..< len(r.pts) - 1 do road_len[i] += linalg.length(r.pts[k + 1] - r.pts[k])
		if r.bridge || r.class == 1 && false do continue
		for q in ([]vec2{r.pts[0], r.pts[len(r.pts) - 1]}) { k := ekey(q); if k not_in road_ends do road_ends[k] = make([dynamic]int); append(&road_ends[k], i) }
	}
}
road_at :: proc(i: int, s: f32) -> (p, d: vec2) {
	r := &world.roads[i]
	s := s
	for k in 0 ..< len(r.pts) - 1 {
		e := r.pts[k + 1] - r.pts[k]
		l := linalg.length(e)
		if s <= l || k == len(r.pts) - 2 { d = e / max(l, .01); return r.pts[k] + d * s, d }
		s -= l
	}
	return r.pts[0], {1, 0}
}
traffic_step :: proc(dt: f32, eye: vec3, density: f32) {
	g := &tr_rng
	for &c, ci in cars {
		if !c.alive || linalg.length(c.pos.xz - eye.xz) > 520 {
			c.alive = false
			if f32(ci) > density * f32(len(cars)) do continue
			i := int(rnd(g) * f32(len(world.roads)))
			r := &world.roads[i]
			if r.bridge || road_len[i] < 12 || (r.class > 1 && rnd(g) < .45) do continue
			s := rnd(g) * road_len[i]
			p, _ := road_at(i, s)
			d := linalg.length(p - eye.xz)
			if d > 480 || (d < 130 && clock > 0 && c.pos != 0) do continue
			c = Car{road = i, s = s, dir = r.oneway || rnd(g) < .5 ? 1 : -1, v = 6, kind = rnd(g) < .04 ? 3 : int(rnd(g) * 2.6), tint = TINTS[int(rnd(g) * f32(len(TINTS)))], alive = true, pos = {p.x, 0, p.y}}
			if c.kind == 3 do c.tint = {.92, .86, .66}
		}
		r := &world.roads[c.road]
		p, d := road_at(c.road, c.s)
		d *= c.dir
		want: f32 = r.class == 0 ? 13 : r.class == 1 ? 11 : 7.5
		f := vec3{d.x, 0, d.y}
		pull: f32 = 0
		for &x in world.cross { // stop short of a closed crossing
			e := x.pos.xz - p
			if abs(e.x) > 16 || abs(e.y) > 16 do continue
			a := linalg.dot(e, d)
			if crossing_down(&x) && a > 3.4 && a < 15 && abs(e.x * d.y - e.y * d.x) < 5 do want = min(want, a < 6.5 ? 0 : (a - 6) * .9)
		}
		for &t in trains { // give way where the line runs in the street
			q := at(path_of(&t), t.s)
			m := at(path_of(&t), t.s - t.dir * 25)
			dd := min(linalg.length(q.xz - c.pos.xz), linalg.length(m.xz - c.pos.xz) - 18)
			if dd < 42 { if td, tr, ok := near_track(c.pos.x, c.pos.z); ok && td < 3.6 && tr.path < 2 && path_ref(tr.path).kind[tr.i] == .Street { pull = 1; want = dd < 26 ? 0 : 3 } }
		}
		for &o, oi in cars do if oi != ci && o.alive { // keep a gap
			e := o.pos.xz - c.pos.xz
			a := linalg.dot(e, d)
			if a > 0 && a < 14 && abs(e.x * d.y - e.y * d.x) < 1.3 && linalg.dot(o.fwd.xz, d) > .2 do want = min(want, max(o.v * .9 - (7 - a) * .8, 0))
		}
		c.v += clamp(want - c.v, -5.5 * dt, 1.9 * dt)
		c.v = max(c.v, 0)
		c.pull = damp(c.pull, pull, 1.6, dt)
		c.s += c.v * c.dir * dt
		if c.s < 0 || c.s > road_len[c.road] {
			end := c.s < 0 ? r.pts[0] : r.pts[len(r.pts) - 1]
			l := road_ends[ekey(end)]
			found := false
			for _ in 0 ..< 5 {
				if len(l) < 2 do break
				n := l[int(rnd(g) * f32(len(l)))]
				if n == c.road do continue
				from0 := linalg.length(world.roads[n].pts[0] - end) < 1
				if !from0 && world.roads[n].oneway do continue
				c.road, c.dir, c.s = n, from0 ? 1 : -1, from0 ? 0.01 : road_len[n] - .01
				found = true
				break
			}
			if !found { c.alive = false; c.pos = {1e6, 0, 0}; continue }
			p, d = road_at(c.road, c.s)
			d *= c.dir
			f = {d.x, 0, d.y}
			r = &world.roads[c.road]
		}
		off := (r.oneway ? 0 : r.w * .25) + c.pull * 1.3
		q := vec3{p.x, 0, p.y} - right_of(f) * off
		q.y = ground(q.x, q.z)
		if len(world.cross) > 0 do if td, tr, ok := near_track(q.x, q.z); ok && td < 2.2 do q.y = max(q.y, path_ref(tr.path).p[tr.i].y - .02)
		c.fwd = linalg.normalize(damp3(c.fwd == 0 ? f : c.fwd, f, 5, dt))
		c.pos = c.pos.y == 0 || linalg.length(c.pos.xz - q.xz) > 9 ? q : {damp(c.pos.x, q.x, 9, dt), damp(c.pos.y, q.y, 9, dt), damp(c.pos.z, q.z, 9, dt)}
	}
}
damp3 :: proc(a, b: vec3, k, dt: f32) -> vec3 { return b + (a - b) * math.exp(-k * dt) }

// ---- passengers
Walker :: struct { pos, to, face: vec3, t, speed: f32, kind: int, tint: vec3, alive: bool }
spot_full: []f32 // seconds until the spot is occupied again; 0 = someone waits here
walkers: [90]Walker
@(private = "file") was_open: [6]bool
CLOTH := [?]vec3{{.92, .92, .90}, {.20, .26, .42}, {.72, .20, .20}, {.88, .74, .34}, {.36, .48, .38}, {.62, .72, .82}, {.86, .62, .62}, {.16, .16, .18}, {.55, .42, .55}}

people_reset :: proc() {
	if spot_full == nil do spot_full = make([]f32, len(wait_spots))
	for &s, i in spot_full do s = hash1(i * 3) < .6 ? 0 : hash1(i * 5) * 200
	walkers = {}
	was_open = {}
}
door_world :: proc(t: ^Train, k: int) -> (p: vec3) { // k-th doorway on the open side
	b: [4]Body; g: [6]mat4
	train_bodies(t, &b, &g)
	i := (k / 2) %% (t.sets * 2)
	z: f32 = k % 2 == 0 ? 2.62 : 9.17
	left := t.side * t.dir > 0 ? f32(-1) : 1 // +x is the left of travel
	if b[i].flip do left = -left
	q := b[i].m * vec4{left * 1.5, FLOOR, z, 1}
	return q.xyz
}
people_step :: proc(dt: f32) {
	for &s in spot_full do s = max(s - dt, 0)
	for &t, ti in trains {
		open := t.doors > .85
		if open && !was_open[ti] {
			for w, i in wait_spots {
				if w.st != t.next || spot_full[i] > 0 do continue
				if w.up != (t.dir < 0) && len(plats) > 0 && (w.st == 3 || w.st == 5 || w.st == 9 || w.st == 11) do continue
				best := vec3{}
				bd: f32 = 1e9
				for k in 0 ..< t.sets * 4 { q := door_world(&t, k); d := linalg.length(q.xz - w.pos.xz); if d < bd { bd = d; best = q } }
				if bd > 9 do continue
				spot_full[i] = 60 + hash1(i + int(clock)) * 500
				spawn_walker(w.pos, best, i, .5 + hash1(i) * 2.5)
			}
			for k in 0 ..< t.sets * 4 do for j in 0 ..< 2 { // alighting
				q := door_world(&t, k)
				if hash1(k * 7 + j + int(clock)) < .35 do continue
				o := q + linalg.normalize(vec3{q.x - at(path_of(&t), t.s).x, 0, 0} + {0, 0, .01}) * 0
				p := path_of(&t)
				_ = p
				out := o - tan_at(path_of(&t), t.s) * (6 + hash1(k + j * 3) * 14) + right_of(tan_at(path_of(&t), t.s)) * t.side * 1.1
				spawn_walker(o, out, k * 5 + j + int(clock) % 100, hash1(k * 3 + j) * 1.5)
			}
		}
		was_open[ti] = open
	}
	for &w in walkers do if w.alive {
		w.t -= dt
		if w.t > 0 do continue
		d := w.to - w.pos
		d.y = 0
		l := linalg.length(d)
		if l < .15 { w.alive = false; continue }
		w.face = d / l
		w.pos += w.face * min(w.speed * dt, l)
	}
}
@(private = "file")
spawn_walker :: proc(a, b: vec3, seed: int, delay: f32) {
	for &w in walkers do if !w.alive { w = {a, {b.x, a.y, b.z}, linalg.normalize(b - a + .001), delay, 1.1 + hash1(seed) * .4, seed % 4, CLOTH[seed * 7 % len(CLOTH)], true}; return }
}
