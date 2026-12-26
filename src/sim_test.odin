package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:time"
import "core:testing"
import "base:runtime"

// The world outlives each test, so it is kept off the per-test allocator.
setup :: proc() -> runtime.Allocator {
	context.allocator = runtime.heap_allocator()
	if len(world.stations) == 0 { world_load(#load("../assets/world.bin")); plat_table() }
	return context.allocator
}

// The autopilot must work a full round trip among six trains without a deadlock, a signal passed at
// danger or a missed platform, in the dry and in the rain. State is global: one test on one thread.
@(test)
full_line :: proc(t: ^testing.T) {
	context.allocator = setup()
	for rain in ([]f32{0, .85}) do for dir in ([]f32{1, -1}) do for sets in 1 ..= 2 {
		sim_start(dir > 0 ? 0 : 14, dir, 12, 0, sets)
		autopilot = true
		n := 0
		worst, late, vmax: f32
		run := 0
		stuck: [6]f32
		for k in 0 ..< 25 * 60 * 100 {
			sim_step(.04, rain)
			vmax = max(vmax, player.v)
			for &o, i in trains { stuck[i] = o.v > .1 ? 0 : stuck[i] + .04; if stuck[i] > 900 { for &q, z in trains do fmt.printfln("  #%d dir %+.0f s %.0f next %d node %d going %d v %.1f doors %.1f cmd %v dwell %.0f target %.1f lim-sig %.0f", z, q.dir, down_s(&q, q.s), q.next, q.node, q.going, q.v, q.doors, q.door_cmd, q.dwell, down_s(&q, stop_target(&q, q.next)), start_sig(q.node, q.dir)); fmt.println(section, berth, hhmm(clock, true)); testing.expectf(t, false, "train %d stands 15 min at %.0f m", i, down_s(&o, o.s)); return } }
			if k % 25 == 0 do for &a, i in trains do for &b, j in trains do if j > i && a.dir != b.dir { // never head-on on single track
				x, y := down_s(&a, a.s), down_s(&b, b.s)
				_, ia := place_of(x); _, ib := place_of(y)
				if abs(x - y) < 40 && !ia && !ib { testing.expectf(t, false, "trains %d and %d meet at %.0f m", i, j, x); return }
			}
			if duty.finished { run += 1; break }
			free_all(context.temp_allocator)
		}
		for r in duty.results { n += 1; worst = max(worst, abs(r.err)); late = max(late, r.late) }
		if sets == 1 && rain == 0 { fmt.print("late:"); for r in duty.results do fmt.printf(" %d:%.0f", r.st + 1, r.late); fmt.println() }
		fmt.printfln("rain %.2f dir %+.0f cars %d: %d stops, worst stop error %.2f m, max late %.0f s, top %.1f km/h, clock %s, score %d", rain, dir, sets * 2, n, worst, late, vmax * 3.6, hhmm(clock), duty.score)
		testing.expect(t, duty.finished, "duty must finish")
		testing.expect_value(t, n, 14)
		testing.expect(t, worst < 1.5, "stops within the platform mark")
		testing.expect(t, vmax * 3.6 < 47, "line speed respected")
	}
}

// Drives with the real handle, brake lag, ATS and door interlock, the way a careful person would: down with a
// conductor, up working the doors alone.
@(test)
hand_driven :: proc(t: ^testing.T) {
	context.allocator = setup()
	for dir in ([]f32{1, -1}) {
		sim_start(dir > 0 ? 0 : 14, dir, 9, 0, 2)
		autopilot = false
		app.own_doors = dir < 0
		p := player
		ats := 0
		was := false
		for k in 0 ..< 25 * 60 * 70 {
			target := stop_target(p, p.next)
			d := (target - p.s) * p.dir
			arr, dep := sched(p, p.next)
			_ = arr
			if p.door_cmd { p.brake = 5; p.notch = 0; if own_doors() && clock >= dep - 5 do door_toggle() } else if (p.cue == .Cleared || p.cue == .Riding) && k % 5 == 0 {
				if duty.served != p.next && p.v < .05 && abs(d) < 3.6 { p.brake = 5; p.notch = 0; if own_doors() do door_toggle() }
				else {
					if duty.served == p.next do d = 400
					_, sd := next_signal(p)
					asp, _ := next_signal(p)
					if asp == 0 do d = min(d, sd - 2)
					vt := min(limit_at(p) - .4, math.sqrt(max(2 * .40 * (d - .2), 0)))
					path := path_of(p)
					for o: f32 = 0; o < 140; o += 5 { l := path.lim[idx(path, p.s + p.dir * o)] - .4; vt = min(vt, math.sqrt(l * l + 2 * .45 * max(o - 6, 0))) }
					e := vt - p.v
					if e > .5 { p.brake = 0; p.notch = 5 } else if e > -.1 { p.notch = 0; if p.brake > 1 do p.brake -= 1; else do p.brake = d < 100 ? 1 : 0 } else { p.notch = 0; p.brake = clamp(int(-e * 5) + 2, 1, 7) }
					if p.v < .6 && d > .5 { p.brake = 0; p.notch = 1 }
					if d < .45 { p.notch = 0; p.brake = 6 }
				}
			}
			sim_step(.04, 0)
			if p.ats && !was do ats += 1
			was = p.ats
			if duty.finished do break
			free_all(context.temp_allocator)
		}
		worst, late: f32
		for r in duty.results { worst = max(worst, abs(r.err)); late = max(late, r.late) }
		fmt.print("late:"); for r in duty.results do fmt.printf(" %d:%.0f(%.2f)", r.st + 1, r.late, r.err); fmt.println()
		fmt.printfln("by hand dir %+.0f: %d stops, worst stop error %.2f m, max late %.0f s, ATS %d, score %d, clock %s", dir, len(duty.results), worst, late, ats, duty.score, hhmm(clock))
		testing.expect(t, duty.finished, "duty must finish by hand")
		testing.expect_value(t, len(duty.results), 14)
		testing.expect(t, late < 90, "timetable is achievable")
	}
}

// Every station and direction offered on the title screen must lead to a finished duty.
@(test)
every_start :: proc(t: ^testing.T) {
	context.allocator = setup()
	for dir in ([]f32{1, -1}) do for st in 0 ..< 15 {
		if (st == 14 && dir > 0) || (st == 0 && dir < 0) do continue
		for hour in ([]f64{6, 15.5}) {
			sim_start(st, dir, hour, 0, 1)
			autopilot = true
			for _ in 0 ..< 25 * 60 * 60 { sim_step(.04, 0); if duty.finished do break }
			want := dir > 0 ? 14 - st : st
			testing.expectf(t, duty.finished && len(duty.results) == want, "start %d dir %.0f hour %.1f: finished %v, %d of %d stops, stands at %.0f m", st + 1, dir, hour, duty.finished, len(duty.results), want, down_s(player, player.s))
			free_all(context.temp_allocator)
		}
	}
}

// A learner who does only what the card says must finish the lesson with two good stops, and one who
// brakes late must be given the approach again.
TRACE :: #config(TRACE, false) // print the lesson once a second
@(test)
lesson_works :: proc(t: ^testing.T) {
	context.allocator = setup()
	for sloppy in ([]bool{false, true}) {
		lesson_start()
		duty.msg_t = 0
		overran := false
		time_: f32
		for k in 0 ..< 25 * 60 * 15 {
			L := &lesson
			if L.hold { lesson_enter() } else do sim_step(.04, 0)
			lesson_step(.04)
			if L.step == .Finished do break
			time_ += .04
			if TRACE && k % 25 == 0 && L.step >= .Cruise && L.retries < 1 { d := (stop_target(player, player.next) - player.s); fmt.printfln("%v d %.1f v %.2f h %d want %d bc %.0f mr %.0f grade %.3f %s", L.step, d, player.v, handle_pos(player), L.want, player.bc, player.mr, grade_at(path_of(player), player.s), L.body) }
			if k % 12 != 0 do continue // two actions a second
			if sloppy && L.step == .Stop && L.retries == 0 { player.brake, player.notch = 0, 0; continue }
			p := handle_pos(player)
			if L.want != NO_ADVICE && L.want != p { p += L.want > p ? 1 : -1; if p <= 0 || player.doors < .02 { player.notch = max(p, 0); player.brake = max(-p, 0) } }
			overran |= L.retries > 0
			free_all(context.temp_allocator)
		}
		fmt.printfln("lesson: step %v after %.0f s, errors %.2f %.2f m, retries %d, over limit %.1f s", lesson.step, time_, lesson.errs[0], lesson.errs[1], lesson.retries, duty.over_t)
		testing.expect_value(t, lesson.step, Lesson_Step.Finished)
		testing.expect(t, abs(lesson.errs[0]) < 1.5 && abs(lesson.errs[1]) < 1.5, "advice must lead to a good stop")
		testing.expect_value(t, lesson.retries, sloppy ? 1 : 0)
		lesson.on = false
	}
}

// The conductor closes when the doorways are empty, buzzes only with the doors shut, and leaves about on time. A
// driver working the doors alone who shuts them on somebody sees them open again.
@(test)
doors_wait :: proc(t: ^testing.T) {
	context.allocator = setup()
	signs_build()
	track_build()
	crowd_on = true
	defer crowd_on = false
	env.season, env.weather = .Autumn, .Clear
	for own in ([]bool{false, true}) do for st in ([]int{3, 5, 11}) {
		app.own_doors = own
		sim_start(st, 1, 8, 0, 2)
		autopilot = false
		_, dep := sched(player, st)
		if own do clock += 25 // close while people are still getting on
		cue := player.cue
		cleared, shut_on := f64(0), 0
		seen: bit_set[Cue]
		for k in 0 ..< 25 * 80 {
			if own && k > 25 * 4 && player.cue == .Open && doorway[0].inside > 0 && duty.faults == 0 do door_toggle()
			sim_step(.04, 0)
			view.pos = at(path_of(player), player.s) + {0, 2, 0}
			crowd_step(.04)
			seen += {player.cue}
			if player.cue != cue && player.cue == .Closing && !own && doorway[0].inside > 0 do shut_on += 1
			if player.cue == .Cleared && cue != .Cleared { cleared = clock; testing.expect(t, player.doors < .02, "buzzer with a door open") }
			cue = player.cue
			free_all(context.temp_allocator)
			if cue == .Cleared || own && duty.faults > 0 && player.doors > .9 do break
		}
		fmt.printfln("doors %s at %d: cues %v, buzzer %+.0f s, shut on somebody %d, faults %d, reopened %d", own ? "own" : "conductor", st + 1, seen, cleared - dep, shut_on, duty.faults, player.reopened)
		if own do testing.expect(t, duty.faults == 1 && player.door_cmd, "doors open again")
		else {
			testing.expect(t, cleared > 0 && cleared - dep < 20 && cleared - dep > -3, "leaves about on time")
			testing.expect_value(t, shut_on, 0)
			testing.expect(t, seen >= {.Open, .Bell, .Closing, .Check, .Cleared}, "every step of the procedure")
		}
	}
	app.own_doors = false
}

// A full stop at Enoshima in the morning: people get off, others get on, nobody is stuck or inside another.
@(test)
crowd_flows :: proc(t: ^testing.T) {
	context.allocator = setup()
	signs_build()
	track_build()
	crowd_on = true
	sim_start(5, 1, 8, 0, 2)
	autopilot = true
	env.season, env.weather = .Autumn, .Clear
	off, on, near, waited := 0, 0, 0, 0
	was: [AGENTS]Place
	still: [AGENTS]f32
	longest: f32
	cost: time.Duration
	N :: 25 * 100
	for k in 0 ..< N {
		sim_step(.04, 0)
		view.pos = at(path_of(player), player.s) + {0, 2, 0}
		a := time.tick_now()
		crowd_step(.04)
		cost += time.tick_since(a)
		for &a, i in agents {
			if was[i] == .Aboard && a.place == .Leave do off += 1
			if was[i] == .Board && a.place == .Aboard do on += 1
			was[i] = a.place
			still[i] = a.place != .None && a.sit < .1 && linalg.length(a.want) > .5 && linalg.length(a.vel) < .08 ? still[i] + .04 : 0
			longest = max(longest, still[i])
			if a.place == .Queue do waited = max(waited, 1)
			testing.expect(t, !math.is_nan(a.pos.x) && !math.is_nan(a.hip.y), "finite")
		}
		if k % 25 == 0 do for &a, i in agents do if a.place != .None && a.place != .Aboard && a.sit < .1 do for &o in agents[i + 1:] do if o.place == a.place && o.sit < .1 && a.train == o.train && a.car == o.car && abs(a.y - o.y) < .5 && linalg.length(a.pos - o.pos) < .16 do near += 1
		free_all(context.temp_allocator)
	}
	a := time.tick_now()
	view.dir, view.fov = {0, 0, 1}, .9
	for _ in 0 ..< 50 do crowd_gather(view.pos, 1)
	fmt.printfln("%d off, %d on, longest standstill %.1f s, %d overlaps, step %.2f ms, gather %.2f ms", off, on, longest, near, time.duration_milliseconds(cost) / N, time.duration_milliseconds(time.tick_since(a)) / 50)
	testing.expect(t, off > 10 && on > 10, "people change at the stop")
	testing.expect(t, longest < 6, "nobody walks on the spot")
	testing.expect(t, near < 25, "people keep their distance")
}

// The scenery has to fit beside a desktop in 2 GB of video memory, and the town has to be lit and furnished.
@(test)
scenery_budget :: proc(t: ^testing.T) {
	context.allocator = setup()
	signs_build()
	noise_fill()
	terrain_build(); buildings_build(); track_build(); streets_build(); lanes_build(); scatter_build()
	verts, boxes := 0, 0
	for _, c in chunk_builders do for b in c do verts += len(b.v)
	for _, l in kit_cells do boxes += len(l)
	fmt.printfln("scenery: %.2fM vertices, %.2fM boxes, %d lamps, %d parked cars", f32(verts) / 1e6, f32(boxes) / 1e6, len(lamps), len(parked))
	testing.expect(t, verts < 9_000_000, "vertices")
	testing.expect(t, boxes > 500_000 && boxes < 2_500_000, "boxes")
	testing.expect(t, len(lamps) > 2000 && len(parked) > 200, "lamps and cars")
	for c in parked { d, _, ok := near_track(c.pos.x, c.pos.z); testing.expect(t, !ok || d > 2.6, "a car stands on the track") }
}
