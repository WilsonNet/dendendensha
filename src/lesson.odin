// The driving lesson: Fujisawa to Ishigami step by step, then one stop alone with only a coach.
// All advice comes from the state of the train, so it is right whatever the learner does.
package enoden

import "core:fmt"
import "core:math"

Lesson_Step :: enum {
	Welcome, Dials, Doors, Signal, Release, Power, Speed, Coast, Try_Brake, Let_Go, Cruise, Stop, Open,
	Alone, Finished,
}
Point :: enum { None, Speed, Brake_Dial, Lamp_Doors, Controller, Brake_Valve, Signal, Stop_Mark }
NO_ADVICE :: -99
Lesson :: struct {
	on:          bool,
	step:        Lesson_Step,
	t:           f32,     // seconds in this step
	title, body: string,
	key:         string,  // key to press now, "" = none
	want:        int,     // advised handle position: -8 brake .. 0 .. 5 power, NO_ADVICE = none
	point:       Point,
	hold:        bool,    // time stands still while the learner reads
	retries:     int,
	horned:      bool,
	from:        f32,     // speed when the step began
	errs:        [2]f32,  // stopping errors, metres
	note:        string,
	note_t:      f32,
}
lesson: Lesson

lesson_start :: proc() {
	app.pick_st, app.pick_dir = 0, 0
	sim_start(0, 1, 10, 0, 1)
	autopilot = false
	lesson = Lesson{on = true, want = NO_ADVICE}
	lesson_step(0)
}
@(private = "file")
go :: proc(s: Lesson_Step) { lesson.step = s; lesson.t = 0; lesson.from = player.v }

// Enter moves on from a page of reading.
lesson_enter :: proc() {
	if !lesson.on || !lesson.hold do return
	#partial switch lesson.step {
	case .Welcome: go(.Dials)
	case .Dials: go(.Doors)
	case .Signal: go(.Release)
	}
	lesson_step(0)
}

handle_text :: proc(pos: int) -> string {
	if pos == 0 do return "N"
	if pos == -BRAKES do return "EMG"
	return pos > 0 ? fmt.tprintf("P%d", pos) : fmt.tprintf("B%d", -pos)
}
handle_pos :: proc(t: ^Train) -> int { return t.brake > 0 ? -t.brake : t.notch }

// Best handle position for stopping at the marker `d` metres ahead, or for running when it is far off.
coach :: proc(t: ^Train, d: f32) -> (want: int, say: string) {
	STEP :: f32(.146) // deceleration of one brake step, m/s²
	kmh := t.v * 3.6
	lim := min(limit_at(t), 8.4)
	nv, nd := limit_ahead(t, 90)
	if nv < lim do lim = min(lim, math.sqrt(nv * nv + 2 * .4 * max(nd - 10, 0)))
	if t.v < .05 && abs(d) < 3.6 do return -5, "Stopped at the marker"
	need := t.v * t.v / (2 * max(d + .15, .3))
	have := f32(t.brake) * STEP
	if t.v < .3 && d >= 3.6 { return d < 25 ? 1 : 3, d < 25 ? "A little short. Give it P1 for a moment, then brake" : "Take power" }
	if d < 1.1 && t.v < 1.4 do return d < .4 ? -4 : -2, "Hold the brake until it stands"
	if need > .44 || (t.brake > 0 && need > .30) {
		rest := need - .03 + 9.81 * grade_at(path_of(t), t.s) * t.dir * -1
		n := clamp(int(math.round(rest / STEP)), 1, 7)
		if t.v < 1.3 && d < 1.6 { n = clamp(n, 1, 2) } // soft end
		if have < rest - STEP * .8 do return -n, "Too fast for this distance. Brake more"
		if have > rest + STEP * 1.2 do return -n, "Slowing too much. Ease the brake"
		return -n, "Good. Hold it there"
	}
	down := -9.81 * grade_at(path_of(t), t.s) * t.dir
	if down > .08 && t.v > lim + (t.brake > 0 ? f32(-.6) : .3) do return -clamp(int(math.round(down / STEP)), 1, 4), "Downhill. Hold the speed with the brake"
	if d < 25 { return kmh < 7 ? 1 : 0, kmh < 7 ? "Creep up to the marker" : "Roll. Get ready to brake" }
	brake_at := t.v * t.v / (2 * .5)
	if d < brake_at + 60 do return 0, fmt.tprintf("Coast. Start to brake in about %d m", max(int(d - brake_at), 0))
	if t.v > lim - .3 do return t.v > lim + .5 ? -2 : 0, t.v > lim + .5 ? "Over the limit. Brake a little" : "Fast enough. Neutral, let it roll"
	if t.v > lim - 1.8 && t.notch == 0 do return 0, "Rolling nicely"
	return 3, "Take power"
}

// Puts the train back on the approach after an overrun.
@(private = "file")
rewind :: proc(t: ^Train, target: f32) {
	t.s = target - t.dir * 160
	t.v = 6
	t.notch, t.brake, t.bc = 0, 0, 0
	t.ats, t.emg = false, false
	lesson.retries += 1
	lesson.note = "Past the marker. No harm done: here is the approach again"
	lesson.note_t = 6
}

lesson_step :: proc(dt: f32) {
	L := &lesson
	if !L.on do return
	t := player
	L.t += dt
	L.note_t -= dt
	if audio.horn_on do L.horned = true
	L.key, L.point, L.want, L.hold = "", .None, NO_ADVICE, false
	kmh := t.v * 3.6
	target := stop_target(t, t.next)
	d := (target - t.s) * t.dir
	leaving := duty.served == t.next
	running := L.step >= .Speed && L.step < .Finished
	if leaving && t.next < 14 { target = stop_target(t, t.next + 1); d = target - t.s }
	if running && !leaving && (d < -11 || (d < -3.6 && t.v < .05)) { rewind(t, target); if L.step < .Alone do go(.Stop); d = 160 }
	switch L.step {
	case .Welcome:
		L.title, L.body, L.key, L.hold = "You are in the driver's seat", "One pair of keys drives this train. W moves the handle towards power. S moves it towards brake. The rest is timing, and I will help with that.", "Enter", true
	case .Dials:
		L.title, L.body, L.key, L.hold, L.point = "Two things to watch", "The big dial is your speed in km/h. In the dial to its left, the red needle is brake force. More red means more braking.", "Enter", true, .Speed
	case .Doors:
		L.title, L.body, L.key, L.point = "Wait for the lamp, then the buzzer", "Your conductor at the back watches the passengers and closes the doors. You wait: the bell rings, the doors shut, the first lamp, 戸閉, lights.", "", .Lamp_Doors
		if t.cue == .Check do L.body = "The lamp is lit, so the doors are shut. Now the conductor checks the platform. Wait for the buzzer."
		if t.cue == .Cleared do go(.Signal)
	case .Signal:
		a, _ := next_signal(t)
		L.title, L.point = "Look at the signal", .Signal
		if a == 0 { L.body = "It is red: another train has the line. Wait for green." } else { L.body, L.key, L.hold = "Green: the single track ahead is yours. Red would mean stop before it. Never pass red.", "Enter", true }
	case .Release:
		L.title, L.body, L.key, L.want, L.point = "Release the brake", "The brake holds you still. Press W until the handle shows N, neutral. Watch the red needle fall.", "W", 0, .Brake_Valve
		if t.brake == 0 do go(.Power)
	case .Power:
		L.title, L.body, L.key, L.want, L.point = "Take power", "Press W again, up to P3. Higher steps pull harder.", "W", 3, .Controller
		if t.notch >= 3 do go(.Speed)
	case .Speed:
		goal := min(f32(25), limit_at(t) * 3.6 - 3)
		L.title, L.body, L.want, L.point = "Let it gather speed", fmt.tprintf("Hold P3 until %d km/h. The limit here is %d. If you go over it, the ATS system brakes for you.", int(goal), int(math.round(limit_at(t) * 3.6))), 3, .Speed
		if t.notch < 3 do L.key = "W"
		if kmh >= goal do go(.Coast)
	case .Coast:
		L.title, L.body, L.want, L.point = "Now coast", "Press X for neutral. Steel wheels roll a long way without power, so drivers coast most of the time.", 0, .Controller
		if handle_pos(t) != 0 { L.key = "X"; L.t = 0 } else if L.t > 3 do go(.Try_Brake)
	case .Try_Brake:
		L.title, L.body, L.want, L.point = "Try the brake", "Press S until B3 and feel how it bites. It takes a second to build up. Slow to 14 km/h.", -3, .Brake_Dial
		if t.brake < 3 do L.key = "S"
		if kmh < 14 do go(.Let_Go)
	case .Let_Go:
		L.title, L.body, L.key, L.want, L.point = "Release", "Press X to let the brake go.", "X", 0, .Brake_Valve
		if handle_pos(t) == 0 do go(.Cruise)
	case .Cruise:
		w, s := coach(t, d)
		L.title, L.want = fmt.tprintf("Ishigami is %d m ahead", int(max(d, 0))), w
		L.body = fmt.tprintf("%s. Power, then coast, and keep under the limit.%s", s, L.horned ? "" : " Hold H for the horn when a level crossing comes.")
		L.point = .Speed
		if d < 130 do go(.Stop)
	case .Stop:
		w, s := coach(t, d)
		L.title, L.body, L.want, L.point = d > 0 ? fmt.tprintf("Stop at the marker: %.0f m", d) : "Stop at the marker", fmt.tprintf("%s. Follow the handle number. Brake early, then ease off as you slow.", s), w, t.v > 3 ? .Brake_Dial : .Stop_Mark
		if t.v < .02 && abs(d) < 3.6 do go(.Open)
	case .Open:
		L.title, L.body, L.want = "You stopped it", fmt.tprintf("%d cm from the marker. Keep the brake on so it stays put, and the conductor opens the doors.", int(abs(d) * 100)), -5
		if t.brake < 4 { L.key = "S"; L.point = .Brake_Valve }
		if duty.served == 1 { L.errs[0] = duty.results[len(duty.results) - 1].err; go(.Alone) }
	case .Alone:
		L.title = "Once more, on your own"
		switch {
		case leaving && t.cue != .Cleared:
			L.body, L.point = t.cue == .Check ? "Lamp lit. Wait for the buzzer." : "Next stop Yanagikōji. Wait for the lamp and the buzzer, then brake off, power, coast, brake. I only watch the handle.", .Lamp_Doors
		case t.brake > 0 && leaving && t.v < .05: L.body, L.want, L.key = "Release the brake.", 0, "W"
		case !leaving && t.v < .02 && abs(d) < 3.6: L.body, L.key, L.want = "Keep the brake on. The conductor opens the doors.", t.brake < 4 ? "S" : "", -5
		case:
			w, s := coach(t, d)
			L.body, L.want = fmt.tprintf("%s. %d m to go.", s, int(max(d, 0))), w
		}
		if !leaving do L.point = d < 60 ? .Stop_Mark : .None
		if duty.served == 2 { L.errs[1] = duty.results[len(duty.results) - 1].err; go(.Finished) }
	case .Finished:
		L.title, L.hold = "You can drive the Enoden", true
	}
	if L.key == "" && L.want != NO_ADVICE && L.want != handle_pos(t) do L.key = L.want == 0 ? "X" : L.want > handle_pos(t) ? "W" : "S"
	if t.ats && L.step < .Finished { L.title, L.body = "ATS is braking for you", "You went over the limit. It lets go when you are slow enough. Then release the brake and carry on."; L.want = NO_ADVICE; L.key = "" }
}

// Where the highlight ring goes, in the world.
lesson_spot :: proc(m: mat4) -> (p: vec3, r: f32, ok: bool) {
	pm := panel_mat()
	car :: proc(m: mat4, q: vec3) -> vec3 { return (m * vec4{q.x, q.y, q.z, 1}).xyz }
	dial :: proc(pm: mat4, q: vec3) -> vec3 { return (pm * vec4{q.x, q.y, q.z, 1}).xyz }
	switch lesson.point {
	case .None: return
	case .Speed: return car(m, dial(pm, {DIALS[0].x, DIALS[0].y, .01})), .125, true
	case .Brake_Dial: return car(m, dial(pm, {DIALS[1].x, DIALS[1].y, .01})), .100, true
	case .Lamp_Doors: return car(m, dial(pm, LAMP_POS(0))), .026, true
	case .Controller: return car(m, MC_POS), .15, true
	case .Brake_Valve: return car(m, BV_POS), .15, true
	case .Signal: for s in signals do if s.dir == player.dir && s.block == player.node do return s.pos + {0, 3.07, 0}, .75, true
	case .Stop_Mark:
		t := player
		q := path_of(t)
		s := stop_target(t, t.next)
		return at(q, s) + right_of(tan_at(q, s) * t.dir) * -1.6 + {0, 1.6, 0}, .5, (s - t.s) * t.dir > 2.5
	}
	return
}
