// The crowd. Every person is an agent with a brain of their own: they see trains, the weather, each other and
// where they want to go, weigh what they feel like doing, and steer round one another. forge's Actor turns those
// wishes into motion. Agents live on platforms, at level crossings and, in the car's own space, on board.
// Only what is near the camera is simulated; the rest is filled in when it comes near.
package enoden

import "../forge"
import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:mem"
import sdl "vendor:sdl3"

Place :: enum u8 { None, Wait, Queue, Board, Aboard, Leave, Crossing, Crew }
Gaze :: enum u8 { Wander, Ahead, Down, Train, Friend, Shut, Window }
Agent :: struct {
	using body:             Actor,
	who:                    Person,
	place:                  Place,
	st, plat, spot:         int,
	train, car, slot, door: int, // car: body 0..3 from the front of the train
	dest, friend:           int,
	ticket:                 int,
	side:                   f32, // which side of the doorway to queue on
	ps:                     f32, // chainage on the platform
	goal:                   vec2,
	pace, mood_t:           f32,
	gaze:                   Gaze,
	fade:                   f32,
	going, rising:          bool, // fading out; on the way to a door
	patience:               f32,
}
AGENTS :: 720
NEAR_IN :: f32(330)
NEAR_OUT :: f32(400)
SEATS :: 42 // 0..25 seats, 26..37 straps, 38..41 by the doors
crowd_on: bool // false in the simulation tests
agents: [AGENTS]Agent
@(private = "file") st_on: [15]bool
@(private = "file") tr_on: [6]bool
@(private = "file") tr_dir: [6]f32
@(private = "file") seats: [6][4][SEATS]bool
@(private = "file") spot_used: [dynamic]bool
@(private = "file") arrive_t: [15]f32
@(private = "file") door_t: [6][8]f32
@(private = "file") bodies: [6][4]Body
@(private = "file") nbody: [6]int
@(private = "file") rng := Rng{90210}
@(private = "file") tickets, seed_n, cursor: int
@(private = "file") Sight :: struct { train: int, d: f32, open: bool }
@(private = "file") sight: [32]Sight // per platform: the train that is coming or standing
@(private = "file") space: map[int][dynamic]int

crowd_reset :: proc() {
	agents = {}
	st_on, tr_on, tr_dir, seats, door_t = {}, {}, {}, {}, {}
	doorway = {}
	resize(&spot_used, len(wait_spots))
	for &s in spot_used do s = false
}

@(private = "file")
chance :: proc(p: f32) -> bool { return rnd(&rng) < p }
@(private = "file")
busy :: proc(st: int) -> f32 { // how full the line is, 0..1, by the clock and the place
	h := f32(math.mod(clock / 3600, 24))
	rush := math.exp(-math.pow((h - 7.8) / 1.0, 2)) + .75 * math.exp(-math.pow((h - 17.3) / 1.6, 2))
	day := smooth(6, 10, h) * smooth(20.5, 16.5, h)
	sights: f32 = st == 5 || st == 7 || st == 11 || st == 14 || st == 0 ? 1 : .62
	return clamp((.22 + .55 * day * sights + .5 * rush) * (1 - .35 * env.rain), .12, .95)
}
@(private = "file")
folk_for :: proc(st: int) -> Folk {
	h := f32(math.mod(clock / 3600, 24))
	morning, evening := math.exp(-math.pow((h - 7.7) / 1.0, 2)), math.exp(-math.pow((h - 17.5) / 1.8, 2))
	day := smooth(8.5, 10.5, h) * smooth(18.5, 16, h)
	school := math.exp(-math.pow((h - 15.9) / 1.0, 2)) + morning
	w := [Folk]f32{
		.Office = .2 + 2.2 * morning + 1.6 * evening, .Student = .15 + (st == 7 || st == 8 || st == 9 ? 3.4 : 1.2) * school, .Child = .22 + .6 * school + .2 * day,
		.Local = 1.5, .Visitor = .1 + 1.5 * day * (st == 5 || st == 7 || st >= 11 || st == 0 ? 1.5 : .6), .Kimono = day * (st >= 9 ? .85 : .12), .Elder = .25 + .45 * day, .Railfan = .16 * day, .Staff = 0,
	}
	t: f32
	for x in w do t += x
	r := rnd(&rng) * t
	for x, k in w { r -= x; if r <= 0 do return k }
	return .Local
}
@(private = "file")
agent_new :: proc(kind: Folk) -> int {
	for n in 0 ..< AGENTS {
		i := (cursor + n) % AGENTS
		if agents[i].place != .None do continue
		cursor = i + 1
		seed_n += 1
		p := person_make(seed_n * 37 + int(clock) % 5000, kind, env.season, env.rain > .1)
		agents[i] = {who = p, friend = -1, spot = -1, slot = -1, train = -1, fade = 1, pace = rr(&rng, 1.12, 1.48) * math.sqrt(p.shape.size * p.shape.leg) * (kind == .Elder ? .66 : kind == .Student ? 1.08 : kind == .Kimono ? .66 : kind == .Visitor ? .84 : 1), patience = rr(&rng, 0, 1)}
		a := &agents[i]
		a.shape, a.style, a.seed, a.t = p.shape, p.style, p.seed, rnd(&rng) * 100
		a.look_at = 0
		return i
	}
	return -1
}
@(private = "file")
agent_free :: proc(a: ^Agent) {
	if a.spot >= 0 do spot_used[a.spot] = false
	if a.slot >= 0 && a.train >= 0 do seats[a.train][a.car][a.slot] = false
	if a.friend >= 0 do agents[a.friend].friend = -1
	a^ = {}
}
@(private = "file")
exit_of :: proc(p: Plat) -> vec3 { // the ticket gate end; islands taper, so go in until there is room
	s := p.s0 + 1.4
	if p.kind == .Island do for s < p.s1 - 8 && linalg.length(plat_pos(p, s, 1) - plat_pos(p, s, 0)) < 1.9 do s += 1
	return plat_pos(p, s, p.kind == .Island ? .5 : .36) + {0, PLAT_H, 0}
}
@(private = "file")
dest_ahead :: proc(next: int, dir: f32) -> int { return clamp(next + int(dir) * int(rnd(&rng) * rnd(&rng) * 11), 0, 14) }

seat_at :: proc(i: int) -> (p: vec2, face: f32, sit: bool) { // car space
	sx: f32 = i % 2 == 0 ? 1 : -1
	switch {
	case i < 20: return {sx * .87, 3.68 + f32(i / 2) * .50}, -sx * math.PI / 2, true
	case i < 26: return {sx * .87, .70 + f32((i - 20) / 2) * .47}, -sx * math.PI / 2, true
	case i < 38: return {sx * .28, 3.75 + .54 * f32((i - 26) / 2 * 8 / 5) + sx * .10}, sx * math.PI / 2, false // under a strap
	}
	return {sx * .52, i < 40 ? 2.20 : 9.62}, sx * 2.0, false
}
@(private = "file")
seat_take :: proc(ti, car: int) -> int {
	z: [SEATS]int; n := 0
	for i in 0 ..< 26 do if !seats[ti][car][i] { z[n] = i; n += 1 }
	if n == 0 || (n < 5 && chance(.3)) do for i in 26 ..< SEATS do if !seats[ti][car][i] { z[n] = i; n += 1 }
	if n == 0 do return -1
	k := z[min(int(rnd(&rng) * f32(n)), n - 1)]
	seats[ti][car][k] = true
	return k
}
@(private = "file")
open_side :: proc(t: ^Train, car: int) -> f32 { left: f32 = t.side * t.dir > 0 ? -1 : 1; return car % 2 == 1 ? -left : left } // car space
@(private = "file")
door_z :: proc(k: int) -> f32 { return k % 2 == 0 ? 2.62 : 9.17 }
@(private = "file")
door_at :: proc(ti, k: int, off, along: f32) -> vec2 { b := bodies[ti][k / 2].m; return (b * vec4{open_side(&trains[ti], k / 2) * off, 0, door_z(k) + along, 1}).xz }
@(private = "file")
serves :: proc(t: ^Train, w: Plat) -> bool {
	if t.next != w.st do return false
	switch w.kind {
	case .Side_Up: return t.dir < 0
	case .Island: return true
	case .Side_Down:
		if w.st == 5 || w.st == 11 do return t.dir > 0
		return t.side == 0 || t.side * w.side > 0
	}
	return true
}

// ---------------------------------------------------------------- filling the stage
@(private = "file")
spot_fill :: proc(i: int, walk_in: bool) {
	w := wait_spots[i]
	kind := folk_for(w.st)
	k := agent_new(kind)
	if k < 0 do return
	a := &agents[k]
	spot_used[i] = true
	a.place, a.st, a.plat, a.spot = .Wait, w.st, w.plat, i
	a.dest = clamp(w.st + (w.up ? -1 : 1) * (1 + int(rnd(&rng) * 6)), 0, 14)
	a.y = w.pos.y
	a.goal = w.pos.xz
	yaw := math.atan2(w.face.x, w.face.z)
	if walk_in {
		e := exit_of(plats[w.plat])
		forge.actor_place(a, e.xz + {rr(&rng, -.4, .4), rr(&rng, -.4, .4)}, yaw, e.y)
		a.ps = plats[w.plat].s0 + 1.4
		a.fade = 0
	} else {
		forge.actor_place(a, a.goal, yaw + (w.sit ? 0 : rr(&rng, -.6, .6)), w.pos.y)
		a.ps = (plats[w.plat].s0 + plats[w.plat].s1) / 2
		if w.sit { a.sit_want, a.seat = 1, .46 }
	}
	// friends stand together and talk
	if !w.sit && i + 1 < len(wait_spots) && !spot_used[i + 1] && !wait_spots[i + 1].sit && wait_spots[i + 1].plat == w.plat && linalg.length(wait_spots[i + 1].pos - w.pos) < 3.4 && chance(kind == .Student || kind == .Kimono || kind == .Visitor ? .62 : kind == .Child ? .5 : .2) {
		m := agent_new(kind == .Child ? .Local : kind)
		if m >= 0 {
			f := &agents[m]
			spot_used[i + 1] = true
			f.place, f.st, f.plat, f.spot, f.dest, f.y, f.ps = .Wait, w.st, w.plat, i + 1, a.dest, w.pos.y, a.ps
			t := linalg.normalize0(vec2{w.face.z, -w.face.x})
			f.goal = a.goal + t * rr(&rng, .68, .85) + w.face.xz * rr(&rng, -.10, .15)
			f.pace = a.pace
			forge.actor_place(f, walk_in ? a.pos + {.4, .3} : f.goal, yaw, a.y)
			f.fade = a.fade
			a.friend, f.friend = m, k
		}
	}
}
@(private = "file")
STAFFED := [?]int{0, 5, 8, 11, 14}
@(private = "file")
station_fill :: proc(st: int) {
	n := busy(st)
	for w, i in wait_spots do if w.st == st && !spot_used[i] && chance(n) do spot_fill(i, false)
	for s in STAFFED do if s == st do for p, pi in plats do if p.st == st {
		k := agent_new(.Staff)
		if k < 0 do return
		a := &agents[k]
		s := (p.s0 + p.s1) / 2 + 9
		q := plat_pos(p, s, p.kind == .Island ? .5 : .42) + {0, PLAT_H, 0}
		f := plat_pos(p, s, 0) - plat_pos(p, s, 1)
		a.place, a.st, a.plat, a.dest, a.ps, a.y, a.goal = .Wait, st, pi, -1, s, q.y, q.xz
		forge.actor_place(a, q.xz, math.atan2(f.x, f.z), q.y)
	}
}
@(private = "file")
train_fill :: proc(ti: int) {
	t := &trains[ti]
	n := busy(t.next) * .95
	for c in 0 ..< nbody[ti] do for i in 0 ..< SEATS {
		if !chance(i < 26 ? n : n * n * .8) do continue
		k := agent_new(folk_for(t.next))
		if k < 0 do return
		a := &agents[k]
		p, f, sit := seat_at(i)
		seats[ti][c][i] = true
		a.place, a.train, a.car, a.slot, a.dest, a.y = .Aboard, ti, c, i, dest_ahead(t.next, t.dir), FLOOR
		forge.actor_place(a, p, f, FLOOR)
		if sit { a.sit_want, a.seat = 1, .46 }
		if i > 0 && i % 2 == 0 && i >= 2 && chance(.25) { for &o, j in agents do if o.place == .Aboard && o.train == ti && o.car == c && o.slot == i - 2 && o.friend < 0 { o.friend = k; a.friend = j; o.dest = a.dest; break } }
	}
	for c in ([]int{0, nbody[ti] - 1}) { // driver in front, conductor at the back
		k := agent_new(.Staff)
		if k < 0 do return
		a := &agents[k]
		a.place, a.train, a.car = .Crew, ti, c
		forge.actor_place(a, c == 0 ? vec2{CAB_X, CAR_L - 1.36} : vec2{-.35, CAR_L - 1.15}, 0, FLOOR)
		if c == 0 { a.sit_want, a.seat = 1, .515 }
	}
}

// ---------------------------------------------------------------- brains
@(private = "file")
Wish :: struct { l, r: Act, gaze: Gaze, u: f32 }
@(private = "file")
fuzzy :: proc(x, zero, one: f32) -> f32 { return zero < one ? smooth(zero, one, x) : 1 - smooth(one, zero, x) }

// Weighs every pastime against the moment and takes the most wanted one, with some whim.
@(private = "file")
think :: proc(a: ^Agent) {
	kid, old, fan := a.who.kind == .Child, a.who.kind == .Elder, a.who.kind == .Railfan
	visitor := a.who.kind == .Visitor || a.who.kind == .Kimono
	teen := a.who.kind == .Student
	riding := a.place == .Aboard
	sitting := a.sit_want > .5
	near: f32
	if !riding && a.place == .Wait && a.plat < len(sight) { s := sight[a.plat]; if s.train >= 0 { near = s.d < 6 ? .15 : fuzzy(s.d, 190, 60) } }
	pal: f32 = a.friend >= 0 && agents[a.friend].place == a.place && linalg.length(agents[a.friend].pos - a.pos) < 1.6 ? 1 : 0
	calm := 1 - near
	hot: f32 = env.season == .Summer ? 1 : 0
	W := [?]Wish{
		{.None, .Phone, .Down, (kid ? .1 : old ? .25 : teen ? 1.1 : .9) * calm * (1 - .5 * pal)},
		{.Read, .Read, .Down, (old ? .6 : kid ? .05 : .34) * calm * (1 - pal) * (1 - env.night * .5)},
		{.Talk, .Talk, .Friend, 1.7 * pal * (1 - .5 * near)},
		{.Talk, .None, .Friend, 1.5 * pal * (1 - .5 * near)},
		{.None, .None, .Friend, 1.5 * pal},
		{.None, .None, .Train, 1.3 * near},
		{.Photo, .Photo, .Train, near * (fan ? 4 : visitor ? 1.5 : .1)},
		{.None, .Wave, .Train, near * (kid ? 3 : 0)},
		{.None, .Point, .Train, near * (kid ? 1.2 : visitor ? .5 : 0)},
		{.None, .None, .Wander, .75},
		{.Behind, .Behind, .Wander, sitting ? 0 : old ? 1 : .45},
		{.Crossed, .Crossed, .Wander, (kid ? .1 : .45) * (sitting ? .6 : 1)},
		{.Pockets, .Pockets, .Wander, sitting || kid ? 0 : env.season == .Winter ? 1 : .35},
		{.Stretch, .Stretch, .Ahead, sitting ? 0 : .22 * a.patience * calm},
		{.Watch, .None, .Down, .30 * calm},
		{.None, .Snack, .Ahead, riding ? 0 : (kid ? .7 : visitor ? .6 : .1) * (.5 + .5 * hot) * calm},
		{.None, .Fan, .Wander, hot * (a.who.kind == .Kimono ? 1.2 : old ? .8 : .15)},
		{.Lap, .Lap, .Shut, sitting && riding && !kid ? .55 + .5 * env.night : 0},
		{.Lap, .Lap, .Window, sitting ? .8 : 0},
		{.None, .None, .Window, riding ? kid || visitor ? 1.6 : .7 : 0},
	}
	best: f32 = -1
	for w in W { u := w.u * (.35 + rnd(&rng)); if u > best { best = u; a.act[0], a.act[1], a.gaze = w.l, w.r, w.gaze } }
	if riding && a.slot >= 26 && a.act[0] != .Talk && !a.rising do a.act[0] = a.slot < 38 ? .Strap : .None
	if riding && a.slot >= 26 && a.slot < 38 { a.act[0] = .Strap; if a.act[1] == .Photo || a.act[1] == .Read || a.act[1] == .Behind || a.act[1] == .Crossed || a.act[1] == .Stretch || a.act[1] == .Lap do a.act[1] = .None }
	if !riding && env.rain > .1 && !sheltered(a) && !kid { a.act[1] = .Umbrella; if a.act[0] != .Talk do a.act[0] = .None }
	if a.act[1] == .None && !sitting && a.who.parts & {.Cane, .Tote, .Kinchaku} != {} do a.act[1] = .Carry
	a.act_t = 0
	a.mood_t = a.act[1] == .Stretch ? rr(&rng, 3, 4.5) : a.act[0] == .Watch ? rr(&rng, 1.8, 3) : a.gaze == .Shut ? rr(&rng, 15, 50) : a.act[1] == .Wave ? rr(&rng, 3, 7) : rr(&rng, 4, 14)
}
@(private = "file")
sheltered :: proc(a: ^Agent) -> bool {
	if a.place == .Aboard || a.place == .Crew do return true
	if a.place == .Crossing do return false
	p := plats[a.plat]
	L: f32 = p.st == 0 || p.st == 14 ? 27 : p.st == 5 || p.st == 11 ? 23 : p.st == 7 ? 9 : 12
	return abs(a.ps - (p.s0 + p.s1) / 2) < L - .3
}
@(private = "file")
space_of :: proc(a: ^Agent) -> int {
	#partial switch a.place {
	case .Aboard, .Crew: return 100 + a.train * 4 + a.car
	case .Crossing: return 200 + a.st
	}
	return a.plat
}
// People look ahead in time: the push grows as a collision comes nearer (Karamouzas, Skinner and Guy 2014).
@(private = "file")
avoid :: proc(a: ^Agent, me: int, still: bool) -> (F: vec2) {
	ra := .21 * a.shape.size * max(a.shape.shoulder, .9)
	in_car := a.place == .Aboard
	push :: proc(a: ^Agent, p, v: vec2, r: f32, still: bool) -> vec2 {
		w := p - a.pos
		d := linalg.length(w)
		if d > 5 || d < 1e-4 do return 0
		if d < r do return -w / d * (r - d) / r * 5
		if still do return 0
		u := a.vel - v
		A, B, C := linalg.dot(u, u), linalg.dot(w, u), d * d - r * r
		D := B * B - A * C
		if D <= 0 || A < .001 do return 0
		q := math.sqrt(D)
		t := (B - q) / A
		if t <= 0 || t > 4 do return 0
		t = max(t, .15)
		return -1.5 * math.exp(-t / 3) * (u - (B * u - A * w) / q) / (A * t * t) * (2 / t + 1.0 / 3)
	}
	for j in space[space_of(a)] {
		if j == me do continue
		o := &agents[j]
		if in_car && o.sit > .5 do continue
		r := ra + .21 * o.shape.size * max(o.shape.shoulder, .9)
		if in_car do r *= .72
		if o.place == .Queue && a.place == .Queue do r *= .85
		F += push(a, o.pos, o.vel, r, still)
	}
	if a.place == .Wait || a.place == .Leave || a.place == .Queue do for o in obstacles do if o.plat == a.plat && !(a.spot >= 0 && a.place == .Wait && wait_spots[a.spot].sit && linalg.length(a.goal - a.pos) < 1) do F += push(a, o.pos, 0, ra * .8 + o.r, still)
	if l := linalg.length(F); l > 3.2 do F *= 3.2 / l
	return
}
@(private = "file")
steer :: proc(a: ^Agent, me: int, goal: vec2, stop := true, hurry: f32 = 1) -> f32 { // returns the distance left
	d := goal - a.pos
	l := linalg.length(d)
	v := a.pace * hurry
	if stop do v = min(v, l * 1.6)
	arrived := stop && l < .10
	F := avoid(a, me, arrived)
	a.want = (arrived ? vec2{} : d / max(l, 1e-4) * v) + F * .45
	if w := linalg.length(a.want); w > a.pace * 1.35 * hurry do a.want *= a.pace * 1.35 * hurry / w
	if arrived && linalg.length(a.want) < .12 do a.want = 0
	return l
}
@(private = "file")
face_to :: proc(a: ^Agent, p: vec2) { d := p - a.pos; if linalg.length(d) > .05 do a.face = math.atan2(d.x, d.y) }

@(private = "file")
gaze_step :: proc(a: ^Agent, eye_train: ^vec3, seen: bool) {
	yaw := a.yaw
	to :: proc(a: ^Agent, p: vec2, dy: f32) -> vec2 { d := p - a.pos; return {turn_diff(a.yaw, math.atan2(d.x, d.y)), math.atan2(dy, max(linalg.length(d), .3))} }
	k := math.floor(a.t * .45 + a.seed)
	wander := vec2{(hash1(int(k) * 7 + int(a.seed * 31)) - .5) * 1.5, (hash1(int(k) * 13 + int(a.seed * 17)) - .45) * .35}
	switch a.gaze {
	case .Wander: a.look_at = wander
	case .Ahead: a.look_at = wander * .25
	case .Down: a.look_at = {.05 * math.sin(a.t * .4), .48}
	case .Shut: a.look_at = {.22 * math.sin(a.seed), .52 + .05 * math.sin(a.t * .9)}; a.blink = 1
	case .Friend:
		if a.friend >= 0 { o := &agents[a.friend]; a.look_at = to(a, o.pos, a.shape.size * 1.6 - o.shape.size * 1.6); if hash1(int(k) * 3 + int(a.seed)) < .22 do a.look_at = wander } else do a.look_at = wander
		if a.act[0] == .Talk || a.act[1] == .Talk do a.look_at.y += .07 * math.sin(a.t * 5 + a.seed)
	case .Train: a.look_at = seen ? to(a, eye_train.xz, -.05) : wander
	case .Window: a.look_at = a.slot >= 26 ? wander * .6 : vec2{(math.sin(a.seed * 5) > 0 ? 1 : -1) * .75, .02} + wander * .35
	}
	_ = yaw
}

@(private = "file")
aboard_step :: proc(a: ^Agent, me: int, dt: f32) {
	t := &trains[a.train]
	in_ := t.doors > .85 && t.door_cmd
	left_to := abs(stop_target(t, t.next) - t.s)
	if (a.dest - t.next) * int(t.dir) < 0 && !a.rising do a.dest = dest_ahead(t.next, t.dir)
	if !a.rising && a.dest == t.next && (in_ || left_to < 95 && t.v < 9.5) && rnd(&rng) < dt * 1.2 {
		a.rising = true
		a.door = a.car * 2 + (abs(a.pos.y - door_z(0)) < abs(a.pos.y - door_z(1)) ? 0 : 1)
		a.sit_want = 0
		if a.slot >= 0 { seats[a.train][a.car][a.slot] = false; a.slot = -1 }
		a.act = {}; a.gaze = .Ahead; a.mood_t = 1e6
		a.ticket = me
	}
	// the floor moves under them
	{
		p := path_of(t)
		k := (tan_at(p, t.s + 5) - tan_at(p, t.s - 5)) / 10 * t.v * t.v
		acc := tan_at(p, t.s) * t.dir * t.a + k
		m := bodies[a.train][a.car].m
		l := vec3{linalg.dot(acc, m[0].xyz), 0, linalg.dot(acc, m[2].xyz)}
		a.lean_v -= (l - a.push).zx * .16 // thrown first, then they catch themselves
		a.push = l
		shake := min(t.v / 12, 1) * .010
		a.lean_v += {math.sin(a.t * 11 + a.seed), math.sin(a.t * 8.3 + a.seed * 3)} * shake
	}
	if a.rising {
		dz := door_z(a.door % 2)
		sx := open_side(t, a.car)
		if in_ {
			if a.sit > .35 do return
			tgt := vec2{sx * 2.1, dz + (hash1(me) - .5) * .3}
			if abs(a.pos.y - dz) > .42 do tgt = {sx * .12, dz}
			steer(a, me, tgt, false, 1.05)
			if a.pos.x * sx > 1.42 { // over the gap and on to the platform
				b := bodies[a.train][a.car].m
				w := (b * vec4{a.pos.x, 0, a.pos.y, 1}).xyz
				f := dir2(a.yaw); g := b * vec4{f.x, 0, f.y, 0}
				pi := -1
				for q, i in plats do if serves(t, q) && q.st == t.next { pi = i; break }
				if pi < 0 { agent_free(a); return }
				a.place, a.plat, a.st, a.train = .Leave, pi, t.next, -1
				a.ps = clamp(down_s(t, t.s - t.dir * 12), plats[pi].s0, plats[pi].s1)
				forge.actor_rebase(a, w.xz, turn_diff(a.yaw, math.atan2(g.x, g.z)), plat_pos(plats[pi], a.ps, .5).y + PLAT_H)
				a.rising, a.push = false, 0
				a.mood_t = 0
			}
		} else {
			n := f32(me % 5) - 2
			tgt := vec2{sx * (.34 - .12 * abs(n)), dz + n * .24}
			if abs(a.pos.x) > .4 && abs(a.pos.y - dz) > .8 do tgt = {0, a.pos.y}
			if a.sit < .35 do steer(a, me, tgt); else do a.want = 0
			a.face = sx * math.PI / 2
			if a.dest != t.next do a.rising = false
		}
		return
	}
	if a.slot < 0 {
		a.slot = seat_take(a.train, a.car)
		if a.slot < 0 { // full: stand in the aisle, clear of the doorway
			steer(a, me, {(hash1(me * 5) - .5) * .7, clamp(door_z(a.door % 2) + (hash1(me * 3) - .5) * 3.6, 1.2, 10)})
			a.slot = -1
			return
		}
		a.mood_t = 0
	}
	p, f, sit := seat_at(a.slot)
	dz := abs(p.y - a.pos.y)
	if linalg.length(p - a.pos) > .14 && a.sit_want < .5 {
		tgt := dz > .3 ? vec2{0, abs(a.pos.x) > .30 ? a.pos.y : p.y} : p
		steer(a, me, tgt, tgt == p, .9)
		if a.sit_want < .5 && a.act[1] != .Phone do a.act = {}
		a.gaze = .Ahead
		a.mood_t = max(a.mood_t, .4)
	} else {
		a.want = 0
		a.face = f
		if sit && a.sit_want < .5 { if abs(turn_diff(a.yaw, f)) < .35 { a.sit_want, a.seat = 1, .46; a.mood_t = .8 } }
		if sit do a.pos = linalg.lerp(a.pos, p, 1 - math.exp(-5 * dt))
	}
	a.reach[0] = {.10, 1.60, .38} // the strap
}

@(private = "file")
platform_step :: proc(a: ^Agent, me: int, dt: f32) {
	p := plats[a.plat]
	s := sight[a.plat]
	here := s.train >= 0 && trains[s.train].v < .1 && s.d < 6
	tr: ^Train = s.train >= 0 ? &trains[s.train] : nil
	#partial switch a.place {
	case .Wait:
		staff := a.who.kind == .Staff
		if here && !staff && tr.door_cmd && (p.kind != .Island || (a.spot >= 0 && wait_spots[a.spot].up == (tr.dir < 0) || wait_spots[max(a.spot, 0)].sit)) && rnd(&rng) < dt * 3 {
			best: f32 = 1e9
			for k in 0 ..< nbody[s.train] * 2 {
				n: f32
				for &o in agents do if o.place == .Queue && o.train == s.train && o.door == k do n += 1
				d := linalg.length(door_at(s.train, k, 1.9, 0) - a.pos) + n * 1.1
				if d < best { best = d; a.door = k }
			}
			if tr.cue == .Bell && (best > 5 || tr.cue_t > BELL_TIME) do return // too late for this one
			a.place, a.train = .Queue, s.train
			tickets += 1; a.ticket = tickets
			a.side = linalg.dot(a.pos - door_at(s.train, a.door, 1.9, 0), door_at(s.train, a.door, 1.9, 1) - door_at(s.train, a.door, 1.9, 0)) > 0 ? 1 : -1
			a.sit_want = 0; a.act = {}; a.gaze = .Ahead; a.mood_t = 1e6
			if env.rain > .1 && !sheltered(a) do a.act[1] = .Umbrella
			return
		}
		l := linalg.length(a.goal - a.pos)
		sits := a.spot >= 0 && wait_spots[a.spot].sit
		if a.sit_want > .5 { a.want = 0; break }
		steer(a, me, a.goal)
		if l > .5 { a.gaze = a.gaze == .Down && a.act[1] == .Phone ? .Down : .Ahead; if a.act[0] != .Talk && a.act[1] != .Umbrella && a.act[1] != .Phone && a.act[1] != .Carry { a.act = {}; a.mood_t = min(a.mood_t, 2) } }
		else if a.spot >= 0 {
			w := wait_spots[a.spot]
			a.face = math.atan2(w.face.x, w.face.z) + (hash1(me * 7) - .5) * .8
			if a.friend >= 0 && agents[a.friend].place == .Wait && s.d > 60 { q := agents[a.friend].pos; d := q - a.pos; a.face += turn_diff(a.face, math.atan2(d.x, d.y)) * .72 }
			if s.train >= 0 && s.d < 120 && a.gaze == .Train { q := (bodies[s.train][0].m * vec4{0, 0, CAR_L, 1}).xz; d := q - a.pos; a.face += clamp(turn_diff(a.face, math.atan2(d.x, d.y)) * .5, -.8, .8) }
			if sits && l < .22 { a.face = math.atan2(w.face.x, w.face.z); if abs(turn_diff(a.yaw, a.face)) < .4 { a.sit_want, a.seat = 1, .46 } }
		}
		if staff && tr != nil { // point and call: train coming, doors, train gone
			f := p.kind == .Island ? vec2{} : (plat_pos(p, a.ps, 0) - plat_pos(p, a.ps, 1)).xz
			_ = f
			q := (bodies[s.train][0].m * vec4{0, 1.6, CAR_L, 1}).xyz
			a.gaze = .Train
			if s.d < 130 && !here && tr.v > .5 { if a.act[1] != .Point { a.act = {.None, .Point}; a.act_t = 0 }; d := q.xz - a.pos; a.face = math.atan2(d.x, d.y); y := turn_diff(a.yaw, a.face); a.reach[1] = vec3{math.sin(y) * 9, 1.55, math.cos(y) * 9}; a.mood_t = .6; if a.act_t > 4 do a.act[1] = .None }
			else if here && !tr.door_cmd { a.act = {.Bow, .Bow}; if a.mood_t < .1 { a.act_t = 0; a.mood_t = 2.4 } }
		}
	case .Queue:
		if tr == nil || !here || a.train != s.train || !tr.door_cmd { a.place, a.mood_t, a.train = .Wait, 0, -1; break }
		row, getting_off := 0, 0
		for &o in agents {
			if o.place == .Queue && o.train == a.train && o.door == a.door && o.side == a.side && o.ticket < a.ticket do row += 1
			if o.place == .Aboard && o.train == a.train && o.rising && o.door == a.door do getting_off += 1
		}
		a.goal = door_at(a.train, a.door, 2.05 + f32(row) * .50, a.side * (.92 + .10 * f32(row)))
		l := steer(a, me, a.goal, true, 1.15)
		face_to(a, door_at(a.train, a.door, 1.0, 0))
		if row == 0 && l < .9 && tr.doors > .85 && !(tr.cue == .Bell && tr.cue_t > LAST_ON) && getting_off == 0 && door_t[a.train][a.door] <= 0 { a.place = .Board; door_t[a.train][a.door] = .55; if a.act[1] == .Umbrella do a.act[1] = .None }
	case .Board:
		if a.train < 0 { a.place = .Wait; break }
		ti := a.train
		sx := open_side(&trains[ti], a.door / 2)
		b := bodies[ti][a.door / 2].m
		q := linalg.inverse(b) * vec4{a.pos.x, a.y, a.pos.y, 1}
		out := q.x * sx
		if out > 1.55 && (trains[ti].doors < .5 || trains[ti].v > .1) { a.place, a.mood_t, a.train = .Wait, 0, -1; break }
		inside := abs(q.z - door_z(a.door % 2)) < .40
		steer(a, me, inside ? door_at(ti, a.door, .5, 0) : door_at(ti, a.door, 1.85, 0), false, 1.1)
		if out < 1.44 {
			f := dir2(a.yaw); g := linalg.transpose(b) * vec4{f.x, 0, f.y, 0}
			if a.spot >= 0 { spot_used[a.spot] = false; a.spot = -1 }
			a.place, a.car, a.slot, a.rising = .Aboard, a.door / 2, -1, false
			a.dest = dest_ahead(trains[ti].next + int(trains[ti].dir), trains[ti].dir)
			forge.actor_rebase(a, {q.x, q.z}, turn_diff(a.yaw, math.atan2(g.x, g.z)), FLOOR)
			a.mood_t = 0
			return
		}
	case .Leave:
		e := exit_of(p)
		if a.friend >= 0 && agents[a.friend].place == .Wait { agents[a.friend].friend = -1; a.friend = -1 }
		if steer(a, me, e.xz, false) < .9 do a.going = true
	}
	// stay on the platform
	t := tan_at(&world.down, a.ps)
	e := plat_pos(p, a.ps, 0)
	a.ps = clamp(a.ps + clamp(linalg.dot(a.pos - e.xz, t.xz), -3, 3), p.s0 + .3, p.s1 - .3)
	e = plat_pos(p, a.ps, 0)
	g := plat_pos(p, a.ps, 1)
	a.y = damp(a.y, e.y + PLAT_H, 9, dt)
	if a.place != .Board {
		c := (g - e).xz
		w := linalg.length(c)
		c /= max(w, .01)
		u := linalg.dot(a.pos - e.xz, c)
		lo: f32 = a.place == .Queue || a.place == .Leave ? .22 : .60
		hi := p.kind == .Island ? w - lo : w - .28
		if hi > lo { if u < lo do a.pos += c * (lo - u) * (1 - math.exp(-9 * dt)); if u > hi do a.pos += c * (hi - u) * (1 - math.exp(-9 * dt)) }
	}
}

@(private = "file")
crossing_step :: proc(a: ^Agent, me: int, dt: f32) {
	c := &world.cross[a.st]
	d := linalg.normalize0(c.dir)
	at_ := linalg.dot(a.pos - c.pos.xz, d)
	if a.spot == -2 { // come for the view: stands by the crossing with a camera
		steer(a, me, a.goal)
		near: f32 = 1e9
		for &t, i in trains do if tr_on[i] do near = min(near, linalg.length((bodies[i][0].m * vec4{0, 0, CAR_L, 1}).xz - a.pos))
		if c.ring && near < 140 && a.gaze != .Train && a.who.parts & {.Cane} == {} { a.gaze = .Train; a.act = env.rain > .1 ? {.None, .Umbrella} : a.who.kind == .Child ? {.None, .Wave} : {.Photo, .Photo}; a.mood_t = rr(&rng, 5, 9) }
		face_to(a, c.pos.xz)
	} else {
		to := linalg.dot(a.goal - c.pos.xz, d)
		hold := (c.ring || c.open < .85) && at_ * to < 0 && abs(at_) > 2.3
		if hold && abs(at_) < 4.2 { stop := a.pos + d * (math.sign(at_) * 3.5 - at_); steer(a, me, stop); face_to(a, c.pos.xz); if a.gaze == .Ahead { a.gaze = .Train; a.mood_t = min(a.mood_t, 1.5) } }
		else if steer(a, me, a.goal, false, c.ring && abs(at_) < 2.3 ? 1.5 : 1) < .8 do a.going = true
	}
	y := ground(a.pos.x, a.pos.y)
	if td, r, ok := near_track(a.pos.x, a.pos.y); ok && td < 2.2 do y = max(y, path_ref(r.path).p[r.i].y - .02)
	a.y = a.y == 0 ? y : damp(a.y, y, 12, dt)
}
@(private = "file")
crossing_fill :: proc(eye: vec3) {
	n: [64]int
	for &a in agents do if a.place == .Crossing { if linalg.length(world.cross[a.st].pos - eye) > 330 { agent_free(&a); continue }; if a.st < 64 do n[a.st] += 1 }
	for &c, i in world.cross {
		if i >= 64 || linalg.length(c.pos - eye) > 260 do continue
		famous := abs(down_at(c.pos) - 4770) < 25 // the crossing by Kamakurakokomae station, known around the world
		crowdy := busy(famous ? 7 : 3)
		cap := int(crowdy * (famous ? 26 : c.w > 4 ? 8 : 4) + .5)
		fresh := n[i] == 0
		for n[i] < cap && (fresh || chance(.10)) {
			k := agent_new(famous && chance(.75) ? (chance(.25) ? .Kimono : .Visitor) : folk_for(famous ? 7 : 3))
			if k < 0 do return
			n[i] += 1
			a := &agents[k]
			d := linalg.normalize0(c.dir)
			e := vec2{-d.y, d.x}
			sg: f32 = chance(.5) ? 1 : -1
			off := (chance(.5) ? f32(1) : -1) * (c.w * .5 - rr(&rng, .2, .7))
			a.place, a.st = .Crossing, i
			view_ := famous && chance(.6)
			start := sg * (fresh ? rr(&rng, 3.4, 11) : 11.5)
			if view_ { a.spot = -2; a.goal = c.pos.xz + d * sg * rr(&rng, 3.6, 7.5) + e * rr(&rng, -.5, .5) * (c.w + 2.5) } else do a.goal = c.pos.xz - d * sg * 12 + e * off
			q := view_ && fresh ? a.goal : c.pos.xz + d * start + e * off
			forge.actor_place(a, q, math.atan2(c.pos.x - q.x, c.pos.z - q.y), 0)
			a.fade = fresh ? 1 : 0
			if !fresh do break
		}
	}
}
@(private = "file")
down_at :: proc(p: vec3) -> f32 { d, r, ok := near_track(p.x, p.z); _ = d; if !ok do return -1e6; return r.path == 0 ? f32(r.i) : world.u2d[min(int(r.i), len(world.u2d) - 1)] }

// A sheet for looking at people: 1 every kind, 2 walking, 3 every gesture, 4 seated. `--lineup=11` starts at another seed.
LINE_O :: vec3{2000, 90, 1500}
@(private = "file")
lineup_step :: proc(dt: f32) {
	mode, page := opts.lineup % 10, opts.lineup / 10
	@(static) ready: bool
	N :: 20
	if !ready {
		ready = true
		crowd_reset()
		seed_n = page * 100
		for i in 0 ..< N {
			k := agent_new(mode == 3 ? .Local : Folk(i % len(Folk)))
			a := &agents[k]
			a.place, a.spot = .Crossing, i
			forge.actor_place(a, LINE_O.xz + {(f32(i % 10) - 4.5) * .82, f32(i / 10) * -1.7}, mode == 2 ? (i % 2 == 0 ? .5 : math.PI / 2) : .25 * math.sin(f32(i) * 2), LINE_O.y + f32(i / 10) * .75)
			if mode == 3 { a.act = {Act(i % len(Act)), Act(i % len(Act))}; a.reach = {{.3, 1.6, .3}, {-.1, 1.5, 3}} }
			if mode == 4 do a.sit_want, a.seat = 1, .46
		}
	}
	for &a, i in agents[:N] {
		a.goal = a.pos
		if mode == 2 { a.want = dir2(i % 2 == 0 ? .5 : math.PI / 2) * a.pace * (i == 7 ? 2.2 : 1) }
		a.act_t = min(a.act_t, 1.6)
		for d := dt; d > 0; d -= .03 { p := a.pos; forge.actor_step(&a, min(d, .03)); if mode == 2 { m := p - a.pos; a.pos += m; for &f in a.feet { f.p += m; f.from += m } } }
	}
}

crowd_step :: proc(dt_: f32) {
	if !crowd_on do return
	if opts.lineup % 10 == 9 do return
	if opts.lineup > 0 { lineup_step(dt_); return }
	eye := view.pos
	if len(spot_used) != len(wait_spots) do crowd_reset()
	// ---- who is on stage
	for &t, i in trains {
		bg: [6]mat4
		nbody[i], _ = train_bodies(&t, &bodies[i], &bg)
		d := linalg.length(bodies[i][0].m[3].xyz - eye)
		on := t.sets > 0 && (d < (tr_on[i] ? NEAR_OUT : NEAR_IN) || t.player && d < 900)
		if tr_on[i] && t.dir != tr_dir[i] { // the driver has changed ends: the first car is now the last
			seats[i] = {}
			for &a in agents do if a.train == i && a.place == .Aboard { a.car = nbody[i] - 1 - a.car; if a.slot >= 0 do seats[i][a.car][a.slot] = true; a.door = a.car * 2 + a.door % 2 } else if a.train == i && a.place == .Crew do a.car = a.sit_want > 0 ? 0 : nbody[i] - 1
		}
		tr_dir[i] = t.dir
		if on != tr_on[i] {
			tr_on[i] = on
			if on do train_fill(i)
			else { for &a in agents do if a.train == i && (a.place == .Aboard || a.place == .Crew) do agent_free(&a); seats[i] = {} }
		}
	}
	for st in 0 ..< 15 {
		m := at(&world.down, (stops[st].s0 + stops[st].s1) / 2)
		d := linalg.length(m - eye)
		on := d < (st_on[st] ? NEAR_OUT : NEAR_IN)
		if on != st_on[st] {
			st_on[st] = on
			if on { station_fill(st); arrive_t[st] = rr(&rng, 2, 9) } else do for &a in agents do if a.st == st && (a.place == .Wait || a.place == .Queue || a.place == .Board || a.place == .Leave) do agent_free(&a)
		} else if on {
			arrive_t[st] -= dt_
			if arrive_t[st] < 0 { // somebody comes through the gate
				arrive_t[st] = rr(&rng, 2, 9) / max(busy(st), .1) * .6
				free, all := 0, 0
				for w, i in wait_spots do if w.st == st { all += 1; if !spot_used[i] do free += 1 }
				if f32(all - free) < busy(st) * f32(all) && free > 0 { n := int(rnd(&rng) * f32(free)); for w, i in wait_spots do if w.st == st && !spot_used[i] { if n == 0 { spot_fill(i, true); break }; n -= 1 } }
			}
		}
	}
	crossing_fill(eye)
	for &a, i in door_t do for &q in a { _ = i; q -= dt_ }
	// ---- what each platform sees
	for p, pi in plats {
		if pi >= len(sight) do break
		sight[pi] = {-1, 1e9, false}
		if !st_on[p.st] do continue
		for &t, i in trains do if tr_on[i] && serves(&t, p) { d := abs(stop_target(&t, p.st) - t.s); if d < sight[pi].d do sight[pi] = {i, d, t.doors > .85} }
	}
	for _, &l in space do clear(&l)
	for &a, i in agents do if a.place != .None { k := space_of(&a); if k not_in space do space[k] = make([dynamic]int); append(&space[k], i) }
	// ---- think, steer, move
	n := max(int(math.ceil(dt_ / .034)), 1)
	dt := dt_ / f32(n)
	horn := audio.horn_on
	front := player != nil ? at(path_of(player), player.s) + {0, 1.5, 0} : vec3{}
	for _ in 0 ..< min(n, 4) do for &a, i in agents {
		if a.place == .None do continue
		a.fade = clamp(a.fade + (a.going ? -dt : dt) * 1.8, 0, 1)
		if a.going && a.fade <= 0 { agent_free(&a); continue }
		a.mood_t -= dt
		staff := a.who.kind == .Staff
		if a.mood_t <= 0 && !staff do think(&a)
		seen := false
		mark: vec3
		#partial switch a.place {
		case .Aboard: aboard_step(&a, i, dt)
		case .Wait, .Queue, .Board, .Leave:
			platform_step(&a, i, dt)
			if a.place != .Aboard && a.place != .None && a.plat < len(sight) && sight[a.plat].train >= 0 { seen = true; mark = (bodies[sight[a.plat].train][0].m * vec4{0, 1.8, CAR_L, 1}).xyz }
		case .Crossing:
			crossing_step(&a, i, dt)
			bd: f32 = 200
			for k in 0 ..< len(trains) do if tr_on[k] { q := (bodies[k][0].m * vec4{0, 1.8, CAR_L, 1}).xyz; if d := linalg.length(q.xz - a.pos); d < bd { bd = d; mark = q; seen = true } }
		case .Crew: crew_step(&a, i, dt)
		}
		if a.place == .None do continue
		if horn && a.place != .Aboard && a.place != .Crew && linalg.length(front.xz - a.pos) < 60 { // heads turn, small hands go to ears
			if a.gaze != .Train || a.mood_t > 3 { a.gaze = .Train; a.mood_t = rr(&rng, 1.2, 2.6); if linalg.length(front.xz - a.pos) < 22 && (a.who.kind == .Child || a.patience > .8) && !staff do a.act = {.Ears, .Ears} }
			seen, mark = true, front
		}
		if a.act[1] == .Point && !staff && seen { d := mark.xz - a.pos; y := turn_diff(a.yaw, math.atan2(d.x, d.y)); a.reach[1] = {math.sin(y) * 9, 1.5, math.cos(y) * 9}; if abs(y) > 1.2 do a.face += clamp(y, -.5, .5) }
		gaze_step(&a, &mark, seen)
		forge.actor_step(&a, dt)
		if a.gaze == .Shut do a.blink = 1
	}
	for &w in doorway do w = {}
	for &a in agents do if a.train >= 0 && a.train < len(doorway) {
		w := &doorway[a.train]
		#partial switch a.place {
		case .Queue: w.coming += 1
		case .Board: { q := linalg.inverse(bodies[a.train][a.door / 2].m) * vec4{a.pos.x, a.y, a.pos.y, 1}; if abs(q.x) < 1.9 do w.inside += 1; else do w.coming += 1 }
		case .Aboard: if abs(a.pos.x) > 1.12 do w.inside += 1; else if a.rising && trains[a.train].door_cmd do w.coming += 1
		}
	}
}
@(private = "file")
crew_step :: proc(a: ^Agent, me: int, dt: f32) {
	t := &trains[a.train]
	a.push = {0, 0, t.a * (a.car % 2 == 0 ? 1 : -1)}
	if a.car == 0 && a.sit_want > .5 {
		a.reach = {{.24, .87, .42}, {-.22, .87, .42}}
		a.act[0] = .Levers
		off := t.door_cmd == false && t.doors > .02 || t.v > .2 && t.v < 1.4 && t.a > .1 // "signal clear, departing"
		if off { a.act[1] = .Point; a.reach[1] = {-.4, 1.5, 9}; a.gaze = .Ahead } else do a.act[1] = .Levers
		a.look_at = {.12 * math.sin(a.t * .5), .05}
	} else {
		// the conductor stands at the side window of the rear cab for as long as the doors are in use
		watch := t.cue != .Riding && t.cue != .Cleared
		sx := open_side(t, a.car)
		steer(a, me, {watch ? sx * .72 : -.35, CAR_L - 1.15})
		a.face = watch ? sx * math.PI / 2 : 0
		a.gaze = watch ? .Ahead : .Wander
		a.act = {.None, t.cue == .Closing || t.cue == .Check ? .Point : .None} // "doors closed, clear"
		a.reach[1] = {0, 1.4, 6}
	}
}

// ---------------------------------------------------------------- drawing
Person_U :: struct { bones: [forge.BONES]forge.Bone_Mat, pal: [8]vec4, par, misc: vec4 }
#assert(size_of(Person_U) == 79 * 16)
@(private = "file") people: [dynamic]Person_U
@(private = "file") batch: [2][LODS][Part][dynamic]u32 // seen, casting
@(private = "file") Span :: struct { m: Mesh, first, n: u32 }
@(private = "file") spans: [2][dynamic]Span
@(private = "file") ids: [dynamic]u32
@(private = "file") buf: [2]^sdl.GPUBuffer
@(private = "file") xfer: [2]^sdl.GPUTransferBuffer

crowd_gather :: proc(eye: vec3, lamp: f32) {
	clear(&people)
	for &k in batch do for &l in k do for &p in l do clear(&p)
	fw := linalg.normalize(view.dir)
	ty := math.tan(view.fov / 2)
	half := math.atan(ty * math.sqrt(f32(4.6))) + .06
	for &a in agents {
		if a.place == .None || a.fade <= 0 do continue
		inside := a.place == .Aboard || a.place == .Crew
		root := forge.actor_root(&a)
		if inside do root = bodies[a.train][a.car].m * root
		c := root[3].xyz + {0, .95, 0} - eye
		d := linalg.length(c)
		if inside && linalg.length(c.xz) < .62 do continue // the camera has that seat
		if d > (inside ? 170 : 300) do continue
		if a.place == .Crew && a.car == 0 && trains[a.train].player && (view.cab || cam.mode == .Cab) do continue
		seen := d < 3 || linalg.dot(c, fw) > d * math.cos(min(half + math.atan(1.3 / d), math.PI))
		casts := !inside && d < 60
		if !seen && !(casts && d < 25) do continue
		w := view.fov / .9 * (inside ? 1.9 : 1) // glass and seats hide most of a rider
		lod := d * w < 9 ? 0 : d * w < 34 ? 1 : 2
		u: Person_U
		p := forge.actor_pose(&a)
		forge.figure_solve(a.shape, p, translate(-eye) * root, &u.bones)
		u.pal = a.who.pal
		u.par = {a.blink, a.mouth, clamp(a.look_at.x - a.look.x, -1, 1), inside ? 1 + lamp : 0}
		u.misc = {a.seed, a.fade, 0, 0}
		id := u32(len(people))
		append(&people, u)
		parts := a.who.parts
		#partial switch a.act[1] {
		case .Phone: parts += {.Phone}
		case .Photo: parts += {a.who.kind == .Railfan ? .Camera : .Phone}
		case .Read: parts += {.Book}
		case .Umbrella: parts += {.Umbrella}
		case .Fan: parts += {.Fan}
		case .Snack: parts += {.Cone}
		}
		if a.act[1] != .Carry && a.act[1] != .None do parts -= {.Cane, .Tote, .Kinchaku}
		if a.sit > .3 { parts -= {.Cane, .Tote, .Kinchaku}; if inside do parts -= {.Backpack, .Randoseru} }
		else if a.act[1] == .None && linalg.length(a.vel) < 3 && parts & {.Cane, .Tote, .Kinchaku} != {} do a.act[1] = .Carry
		for q in parts {
			if part_mesh[lod][q].solid.count == 0 do continue
			if seen do append(&batch[0][lod][q], id)
			if casts && q not_in SMALL do append(&batch[1][max(lod, 1)][q], id)
		}
	}
	clear(&ids)
	for k in 0 ..< 2 {
		clear(&spans[k])
		for l in 0 ..< LODS do for q in Part do if b := batch[k][l][q][:]; len(b) > 0 { append(&spans[k], Span{part_mesh[l][q], u32(len(ids)), u32(len(b))}); append(&ids, ..b) }
	}
}
crowd_upload :: proc(cmd: ^sdl.GPUCommandBuffer) {
	CAP := [2]u32{AGENTS * size_of(Person_U), AGENTS * 40 * 4}
	if buf[0] == nil do for i in 0 ..< 2 {
		buf[i] = sdl.CreateGPUBuffer(gpu.dev, {usage = {.GRAPHICS_STORAGE_READ}, size = CAP[i]})
		xfer[i] = sdl.CreateGPUTransferBuffer(gpu.dev, {usage = .UPLOAD, size = CAP[i]})
		if buf[i] == nil || xfer[i] == nil do die("crowd buffers")
	}
	if len(people) == 0 do return
	src := [2]rawptr{raw_data(people), raw_data(ids)}
	size := [2]u32{u32(len(people) * size_of(Person_U)), min(u32(len(ids) * 4), CAP[1])}
	cp := sdl.BeginGPUCopyPass(cmd)
	for i in 0 ..< 2 {
		mem.copy(sdl.MapGPUTransferBuffer(gpu.dev, xfer[i], true), src[i], int(size[i]))
		sdl.UnmapGPUTransferBuffer(gpu.dev, xfer[i])
		sdl.UploadToGPUBuffer(cp, {transfer_buffer = xfer[i]}, {buffer = buf[i], size = size[i]}, true)
	}
	sdl.EndGPUCopyPass(cp)
}
crowd_render :: proc(p: ^sdl.GPURenderPass, casting: bool) {
	s := spans[casting ? 1 : 0][:]
	if len(s) == 0 do return
	sdl.BindGPUVertexStorageBuffers(p, 0, &buf[0], 2)
	for q in s {
		sdl.DrawGPUIndexedPrimitives(p, q.m.solid.count, q.n, q.m.solid.first, 0, q.first)
		gpu.drawn_tris += q.m.solid.count / 3 * q.n
		gpu.tris[gpu.tk] += q.m.solid.count / 3 * q.n
	}
}

// One line on what the crowd is doing, for `--crowdlog`.
crowd_log :: proc() {
	n: [Place]int
	bad, stuck, over := 0, 0, 0
	worst: f32
	for &a, i in agents {
		n[a.place] += 1
		if a.place == .None do continue
		if a.place != .Aboard && a.place != .Crew { g := ground(a.pos.x, a.pos.y); if a.y - g > 3.5 || a.y < g - .6 { bad += 1; fmt.printfln("  odd height: %v at station %d, y %.1f over ground %.1f, %.0f m from the camera", a.place, a.st, a.y, g, linalg.length(a.pos - view.pos.xz)) } }
		if linalg.length(a.want) > .5 && linalg.length(a.vel) < .08 do stuck += 1
		for &o, j in agents[i + 1:] { _ = j; if o.place != .None && space_of(&o) == space_of(&a) && a.sit < .5 && o.sit < .5 { d := linalg.length(a.pos - o.pos); if d < .22 { over += 1 }; worst = max(worst, .4 - d) } }
	}
	t := player
	fmt.printfln("%s doors %.1f v %.1f next %d | wait %d queue %d board %d aboard %d leave %d crossing %d | stuck %d overlapping %d odd %d", hhmm(clock), t.doors, t.v, t.next, n[.Wait], n[.Queue], n[.Board], n[.Aboard], n[.Leave], n[.Crossing], stuck, over, bad)
}
