// Title screen, driving HUD and result sheet, built with vinland-ui and its rail kit.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:strings"
import ui "vinland:vui"
import "vinland:vui/rail"

Mode :: enum { Menu, Drive, Paused, Result }
App :: struct {
	mode:      Mode,
	hud:       bool,
	full:      bool, // all instruments on screen even in the cab, where the real ones are in view
	pulse:     f32,
	help:      bool,
	quit:      bool,
	pick_st:   int,
	pick_dir:  int, // 0 down, 1 up
	pick_liv:  int,
	pick_sets: int,
	own_doors: bool, // the driver works the doors instead of the conductor
	hour:      f32,
	fps:       f32,
	warp:      bool,
	fade:      f32,
}
app: App

hhmm :: proc(t: f64, sec := false) -> string {
	s := int(math.floor(t)) %% 86400
	if sec do return fmt.tprintf("%02d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
	return fmt.tprintf("%02d:%02d", s / 3600, s / 60 % 60)
}

hud_build :: proc(ctx: ^ui.Context) {
	switch app.mode {
	case .Menu: menu_ui()
	case .Drive: if app.hud do drive_ui(); if lesson.on do lesson_ui(); toast_ui(); if app.help do help_ui()
	case .Paused: drive_ui(); pause_ui()
	case .Result: result_ui()
	}
}

@(private = "file")
drive_ui :: proc() {
	t := player
	kmh := t.v * 3.6
	arr, dep := sched(t, t.next)
	target := stop_target(t, t.next)
	dist := (target - t.s) * t.dir
	lim := limit_at(t) * 3.6
	nv, nd := limit_ahead(t, 160)
	at_stop := duty.served == t.next && t.v < .1
	wide := ui.ctx_get().viewport.x >= 1050 && !lesson.on
	small := cam.mode == .Cab && !app.full
	if ui.div("pointer-events-none fixed inset-0 flex flex-col justify-between p-4") {
		// ---- top: line strip and next stop
		if ui.div("flex items-start gap-3") {
			st := world.stations[t.next]
			if ui.div("flex w-56 shrink-0 flex-col gap-2") {
				rail.station_board({fmt.tprintf("EN%02d", t.next + 1), st.ja, HIRA[t.next], ROMAN[t.next], t.next > 0 ? world.stations[t.next - 1].ja : "", t.next < 14 ? world.stations[t.next + 1].ja : ""}, "w-56")
				if rail.panel("flex flex-col gap-1 px-3 py-2") {
					row :: proc(l, v: string, c: string) { if ui.div("flex items-baseline justify-between") { ui.text(l, "text-xs text-rail-cream/75"); ui.text(v, ui.cx("text-sm font-bold tabular-nums", c)) } }
					late := clock - (at_stop ? dep : arr)
					if lesson.on { row("To the stop", at_stop ? "at platform" : fmt.tprintf("%d m", int(max(dist, 0))), "text-rail-cream"); row("Limit", fmt.tprintf("%d km/h", int(math.round(lim))), "text-rail-caution") } else {
					row(at_stop ? "Departs" : "Arrives", hhmm(at_stop ? dep : arr, true), "text-rail-cream")
					row(at_stop ? (late < 0 ? "Leaves in" : "Late by") : (late < 0 ? "Time left" : "Late by"), fmt.tprintf("%d s", int(abs(late))), late > 20 ? "text-rail-stop" : late > 0 ? "text-rail-caution" : "text-rail-go")
					}
				}
			}
			if wide do if rail.panel("h-20 min-w-0 flex-1") {
				stops_ := make([]rail.Stop, 15, context.temp_allocator)
				for s, i in world.stations do stops_[i] = {s.ja, s.s / 1000, i == 0 || i == 3 || i == 5 || i == 9 || i == 11 || i == 14}
				mk := make([dynamic]rail.Marker, context.temp_allocator)
				for &o in trains do if !o.player do append(&mk, rail.Marker{down_s(&o, o.s) / 1000, o.dir})
				rail.line_strip("size-full", {stops = stops_, km = down_s(t, t.s) / 1000, dir = t.dir, next = t.next, trains = mk[:], length = world.down.len / 1000})
			}
			if ui.div("ml-auto flex shrink-0 flex-col items-end gap-2") {
				if rail.panel("flex flex-col items-end gap-1 px-3 py-2") {
					rail.flaps(hhmm(clock, true), "text-lg")
					if !lesson.on do ui.text(fmt.tprintf("%d points", duty.score), "text-sm font-bold text-rail-brass tabular-nums")
				}
				if small do if rail.panel("flex w-40 flex-col gap-2 p-3") {
					a := rail.Aspect.Clear
					sg, sd := next_signal(t)
					if sg == 0 do a = .Stop; else if sg == 1 do a = .Caution
					if ui.div("flex items-center gap-3") {
						rail.signal("h-20 w-8 shrink-0", a)
						if ui.div("flex flex-col") {
							ui.text(fmt.tprintf("signal %d m", int(sd)), "text-xs text-rail-cream/75 tabular-nums")
							ui.text(handle_text(handle_pos(t)), ui.cx("text-3xl font-extrabold tabular-nums", t.brake > 0 ? "text-rail-caution" : t.notch > 0 ? "text-rail-go" : "text-rail-cream"))
							ui.text(fmt.tprintf("limit %d", int(math.round(lim))), ui.cx("text-xs font-semibold tabular-nums", kmh > lim + 2 ? "text-rail-stop" : "text-rail-cream/75"))
							if nv * 3.6 < lim - 1 do ui.text(fmt.tprintf("%d in %d m", int(math.round(nv * 3.6)), int(nd)), "text-xs font-bold text-rail-caution tabular-nums")
						}
					}
					if !at_stop && dist < 100 do rail.stop_tape("h-44 w-full", {distance = dist, span = 100, tolerance = 1, brake_distance = t.v * t.v / (2 * .72)})
					else do ui.text(at_stop ? door_hint(t) : dist > 999 ? fmt.tprintf("stop in %.1f km", dist / 1000) : fmt.tprintf("stop in %d m", int(dist)), "text-sm font-bold text-rail-cream tabular-nums")
				}
			}
		}
		// ---- bottom: instruments
		if !small do if ui.div("flex items-end justify-between") {
			if rail.panel("flex items-end gap-3 p-3") {
				rail.gauge("size-44", {value = kmh, max = 60, major = 10, limit = lim, next = nv * 3.6 < lim - 1 ? nv * 3.6 : 0, unit = "km/h", digital = true, alarm = kmh > lim + 2})
				if ui.div("flex flex-col gap-2") {
					rail.gauge("size-20", {value = t.bc, max = 600, major = 200, minor = 4, unit = "kPa", label = "BC"})
					rail.gauge("size-20", {value = t.amps, max = 600, major = 200, minor = 4, unit = "A", limit = 480})
				}
				if ui.div("flex w-24 flex-col gap-1.5 pb-1") {
					lamp :: proc(s: string, on: bool, c: string) { ui.text(s, ui.cx("rounded px-2 py-1 text-center text-xs font-bold ring-1 ring-inset", on ? c : "bg-rail-ink/50 text-rail-cream/35 ring-rail-cream/15")) }
					lamp("ATS", t.ats, "bg-rail-stop text-white ring-white/40")
					lamp("Doors shut", t.doors < .02, "bg-rail-go text-rail-ink ring-white/40")
					lamp("Wheelslip", t.slip > .3, "bg-rail-caution text-rail-ink ring-white/40")
					if nv * 3.6 < lim - 1 { ui.text(fmt.tprintf("%d in %d m", int(math.round(nv * 3.6)), int(nd)), "text-center text-xs font-bold text-rail-caution tabular-nums") } else { ui.text(fmt.tprintf("Limit %d", int(math.round(lim))), "text-center text-xs font-semibold text-rail-cream/75 tabular-nums") }
					g := grade_at(path_of(t), t.s) * t.dir * 1000
					ui.text(fmt.tprintf("%+.0f‰", g), "text-center text-xs font-semibold text-rail-cream/75 tabular-nums")
				}
			}
			if rail.panel("flex h-56 items-stretch gap-3 p-3") {
				a := rail.Aspect.Clear
				sg, sd := next_signal(t)
				if sg == 0 do a = .Stop; else if sg == 1 do a = .Caution
				if ui.div("flex w-14 flex-col items-center justify-between") {
					rail.signal("h-24 w-9", a)
					ui.text(fmt.tprintf("%d m", int(sd)), "text-xs font-semibold text-rail-cream/80 tabular-nums")
					ui.text(CAM_NAMES[cam.mode], "text-xs font-semibold text-rail-brass")
				}
				if !at_stop && dist < 100 do rail.stop_tape("h-full w-24", {distance = dist, span = 100, tolerance = 1, brake_distance = t.v * t.v / (2 * .72)})
				else if ui.div("flex w-24 flex-col items-center justify-center gap-1") {
					ui.text(at_stop ? "Berthed" : dist > 999 ? fmt.tprintf("%.1f km", dist / 1000) : fmt.tprintf("%d m", int(dist)), "text-lg font-bold text-rail-cream tabular-nums")
					ui.text(at_stop ? door_hint(t) : "to the stop", "text-xs text-rail-cream/75")
				}
				rail.controller("h-full w-28", {power = t.notch, power_max = NOTCHES, brake = t.brake, brake_max = BRAKES})
			}
		}
	}
}

next_signal :: proc(t: ^Train) -> (aspect: int, d: f32) {
	id := 0
	if t.going < 0 { s := start_sig(t.node, t.dir); return 0, max((s - t.s) * t.dir, 0) }
	own := (start_sig(t.node, t.dir) - t.s) * t.dir
	if own > 0 do return 2, own
	dest := t.dir > 0 ? t.going + 1 : t.going
	d = max((start_sig(dest, t.dir) - t.s) * t.dir, 0)
	k := t.dir > 0 ? dest : dest - 1
	free := k >= 0 && k <= 5 && section[k] < 0
	_ = id
	return free ? 1 : 0, d
}

// The lesson card, the ring round the control it talks about, and the closing page.
begin_lesson :: proc() { start_duty(); lesson_start(); duty.msg_t = 0; app.mode = .Drive }
@(private = "file")
lesson_ui :: proc() {
	L := &lesson
	if L.step == .Finished {
		if ui.div("fixed inset-0 flex items-center justify-center bg-black/45") do if rail.panel("flex w-[560px] flex-col gap-4 p-7") {
			ui.text(L.title, "text-3xl font-bold text-rail-cream")
			ui.text(fmt.tprintf("Ishigami: %d cm off the marker. Yanagikōji, on your own: %d cm. Within 35 cm counts as a perfect stop.", int(abs(L.errs[0]) * 100), int(abs(L.errs[1]) * 100)), "text-base text-rail-cream")
			ui.text("On a real duty you also keep to the clock: doors close 12 seconds before departure, and you may have to wait at red for a train coming the other way.", "text-base text-rail-cream/80")
			if ui.div("flex gap-3 pt-1") {
				if rail.push("Drive to Kamakura", true, "text-base px-4 py-2") { lesson.on = false; app.pick_st = 0; app.pick_dir = 0; start_duty() }
				if rail.push("Repeat the lesson", false, "text-base px-4 py-2") do begin_lesson()
				if rail.push("Main menu", false, "text-base px-4 py-2") { lesson.on = false; app.mode = .Menu }
			}
		}
		return
	}
	ui.canvas("pointer-events-none fixed inset-0", draw_ring, nil)
	if ui.div("pointer-events-none fixed inset-x-0 top-4 flex justify-center") do if rail.panel("flex w-[600px] flex-col gap-2 px-6 py-4") {
		if ui.div("flex items-center justify-between") {
			ui.text(L.title, "text-xl font-bold text-rail-cream tabular-nums")
			ui.text(fmt.tprintf("%d of %d", int(L.step) + 1, int(Lesson_Step.Finished)), "text-xs font-semibold text-rail-cream/70 tabular-nums")
		}
		ui.text(L.note_t > 0 ? L.note : L.body, "text-base/6 text-rail-cream")
		if ui.div("flex h-10 items-center gap-4") {
			if L.key != "" {
				if ui.div("flex items-center gap-2") { ui.text("Press", "text-sm text-rail-cream/80"); ui.text(L.key, "rounded-md bg-rail-cream px-3 py-1 text-lg font-extrabold text-rail-ink shadow-md") }
			}
			if L.want != NO_ADVICE {
				p := handle_pos(player)
				if ui.div("flex items-center gap-2") {
					ui.text("Handle", "text-sm text-rail-cream/80")
					ui.text(handle_text(p), ui.cx("rounded-md px-3 py-1 text-lg font-extrabold tabular-nums", p == L.want ? "bg-rail-go text-rail-ink" : "bg-rail-ink text-rail-cream"))
					if p != L.want { ui.text("to", "text-sm text-rail-cream/80"); ui.text(handle_text(L.want), "rounded-md bg-rail-caution px-3 py-1 text-lg font-extrabold text-rail-ink tabular-nums") }
				}
			}
		}
	}
}
@(private = "file")
draw_ring :: proc(ctx: ^ui.Context, r: ui.Rect, data: rawptr) {
	b: [4]Body; g: [6]mat4
	train_bodies(player, &b, &g)
	p, rad, ok := lesson_spot(b[0].m)
	if !ok do return
	f := linalg.normalize(view.dir); x := linalg.normalize(linalg.cross(f, view.up)); u := linalg.cross(x, f)
	q := p - view.pos
	z := linalg.dot(q, f)
	if z < .1 do return
	k := r.h / 2 / math.tan(view.fov / 2)
	c := [2]f32{r.x + r.w / 2 + linalg.dot(q, x) / z * k, r.y + r.h / 2 - linalg.dot(q, u) / z * k}
	R := max(rad / z * k, 16) * (1.08 + .06 * math.sin((env.time + app.pulse) * 5))
	ui.draw_arc(ctx, c, R + 1.5, 0, math.TAU, {0, 0, 0, .45}, 7)
	ui.draw_arc(ctx, c, R, 0, math.TAU, rail.color("rail-caution"), 4)
}

@(private = "file")
toast_ui :: proc() {
	if duty.msg_t <= 0 && !app.warp && !autopilot do return
	if ui.div("pointer-events-none fixed inset-x-0 top-48 flex flex-col items-center gap-2") {
		if duty.msg_t > 0 do ui.text(duty.msg, "rounded-lg bg-rail-ink/85 px-5 py-2.5 text-lg font-semibold text-rail-cream ring-1 ring-rail-brass/70")
		if app.warp do ui.text("Passing time ×10", "rounded-md bg-rail-brass px-3 py-1 text-sm font-bold text-rail-ink")
		if autopilot do ui.text("Autopilot on, F to take over", "rounded-md bg-rail-ink/80 px-3 py-1 text-sm font-semibold text-rail-cream")
	}
}

ROMAN := [15]string{"Fujisawa", "Ishigami", "Yanagikōji", "Kugenuma", "Shōnankaigankōen", "Enoshima", "Koshigoe", "Kamakurakōkōmae", "Shichirigahama", "Inamuragasaki", "Gokurakuji", "Hase", "Yuigahama", "Wadazuka", "Kamakura"}

KEYS := [?][2]string{{"W / S", "Handle: power up, power down and brake"}, {"X", "Neutral"}, {"Space", "Emergency brake"}, {"D", "Doors, if you work them yourself"}, {"H", "Horn"}, {"T (hold)", "Pass time while standing"}, {"F", "Autopilot"}, {"1 to 7", "Cab, chase, lineside, passenger, aerial, bogie, free"}, {"Right drag", "Look around"}, {"Wheel", "Zoom"}, {"Arrows, PgUp / PgDn", "Fly in the free camera"}, {"K / L", "Next weather / season"}, {"[ and ]", "Move the sun"}, {"Tab", "Cab: small, full or no HUD"}, {"M", "Mute"}, {"F11", "Fullscreen"}, {"Esc", "Pause"}}
@(private = "file")
keys_list :: proc() {
	if ui.div("grid grid-cols-[150px_1fr] gap-x-4 gap-y-1.5") do for k in KEYS { ui.text(k[0], "text-sm font-bold text-rail-brass"); ui.text(k[1], "text-sm text-rail-cream") }
}
@(private = "file")
help_ui :: proc() { if ui.div("pointer-events-none fixed inset-0 flex items-center justify-center") do if rail.panel("w-[560px] p-6") { ui.text("Controls", "mb-4 text-xl font-bold text-rail-cream"); keys_list() } }

@(private = "file")
pause_ui :: proc() {
	if ui.div("fixed inset-0 flex items-center justify-center bg-black/50") do if rail.panel("flex w-[600px] flex-col gap-5 p-6") {
		ui.text("Paused", "text-2xl font-bold text-rail-cream")
		keys_list()
		if ui.div("flex gap-3") {
			if rail.push("Resume", true) do app.mode = .Drive
			if rail.push("Main menu") { app.mode = .Menu; lesson.on = false }
			if rail.push("Quit") do app.quit = true
		}
	}
}

@(private = "file")
result_ui :: proc() {
	n := 0
	for r in duty.results do n += r.pts
	most := max(len(duty.results) * 100, 1)
	pc := n * 100 / most
	if ui.div("fixed inset-0 flex items-center justify-center bg-black/40") do if rail.panel("flex max-h-full w-[640px] flex-col gap-4 p-6") {
		if ui.div("flex items-end justify-between") {
			if ui.div("flex flex-col") { ui.text("Duty complete", "text-2xl font-bold text-rail-cream"); ui.text(fmt.tprintf("%s, %d stops", player.dir > 0 ? "Fujisawa to Kamakura" : "Kamakura to Fujisawa", len(duty.results)), "text-sm text-rail-cream/75") }
			ui.text(fmt.tprintf("%d%%", pc), "text-5xl font-extrabold text-rail-brass tabular-nums")
		}
		if ui.div("flex min-h-0 flex-col overflow-y-auto rounded-md bg-rail-ink/50 px-4 py-2") {
			for r, i in duty.results {
				ui.key(i)
				if ui.div("flex items-center border-b border-rail-cream/10 py-1.5 last:border-b-0") {
					ui.text(world.stations[r.st].ja, "w-32 text-sm font-bold text-rail-cream")
					ui.text(r.err > 90 ? "missed" : fmt.tprintf("%+d cm", int(r.err * 100)), "w-28 text-sm text-rail-cream tabular-nums")
					ui.text(fmt.tprintf("%+d s", int(r.late)), "w-24 text-sm text-rail-cream tabular-nums")
					ui.text(fmt.tprint(r.pts), "ml-auto text-sm font-bold text-rail-brass tabular-nums")
				}
			}
		}
		if ui.div("flex gap-3") {
			if rail.push("Drive back", true) { player_turn(); app.mode = .Drive }
			if rail.push("Main menu") do app.mode = .Menu
		}
	}
}

start_duty :: proc() {
	lesson.on = false
	sim_start(app.pick_st, app.pick_dir == 0 ? 1 : -1, f64(app.hour), app.pick_liv, app.pick_sets)
	autopilot = false
	app.mode = .Drive
	app.hud = true
	env.hour_off = 0
	env_snap()
	env.exposure = 0
	cam_set(.Cab)
	app.fade = 0
	say(fmt.aprintf("%s: %s bound, departs %s", ROMAN[app.pick_st], app.pick_dir == 0 ? "Kamakura" : "Fujisawa", hhmm(clock + 35)), 6)
}

@(private = "file")
menu_ui :: proc() {
	seg :: proc(label: string, on: bool) -> bool { return ui.button(label, ui.cx("flex-1 rounded-md px-2 py-1.5 text-center text-sm font-semibold ring-1 ring-inset transition-colors focus-visible:outline-2 focus-visible:outline-rail-caution", on ? "bg-rail-brass text-rail-ink ring-rail-cream" : "bg-rail-ink/50 text-rail-cream ring-rail-cream/25 hover:bg-rail-ink/80")) }
	head :: proc(s: string) { ui.text(s, "text-sm font-semibold text-rail-cream/80") }
	if ui.div("fixed inset-0 flex justify-between p-6") {
		if rail.panel("flex h-full w-[440px] flex-col gap-4 p-6") {
			if ui.div("flex min-h-0 flex-1 flex-col gap-2.5 overflow-y-auto pr-1") {
			if ui.div("flex flex-col") {
				ui.text("江ノ電", "text-5xl/14 font-bold text-rail-cream")
				ui.text("Fujisawa to Kamakura, ten kilometres of single track", "text-sm text-rail-cream/80")
			}
			if ui.div("flex flex-col gap-1.5") {
				head("Direction")
				if ui.div("flex gap-2") { if seg("鎌倉 Kamakura", app.pick_dir == 0) { app.pick_dir = 0; if app.pick_st == 14 do app.pick_st = 0 }; if seg("藤沢 Fujisawa", app.pick_dir == 1) { app.pick_dir = 1; if app.pick_st == 0 do app.pick_st = 14 } }
			}
			if ui.div("flex flex-col gap-1.5") {
				head("Start from")
				if ui.div("grid grid-cols-3 gap-1.5") do for s, i in world.stations {
					ui.key(i)
					off := (app.pick_dir == 0 && i == 14) || (app.pick_dir == 1 && i == 0)
					if ui.button(s.ja, ui.cx("rounded-md px-1 py-1 text-center text-sm font-semibold ring-1 ring-inset focus-visible:outline-2 focus-visible:outline-rail-caution disabled:opacity-35", i == app.pick_st ? "bg-rail-board text-rail-enamel ring-rail-brass" : "bg-rail-ink/40 text-rail-cream ring-rail-cream/20 hover:bg-rail-ink/70"), off ? {.Disabled} : {}) do app.pick_st = i
				}
			}
			if ui.div("flex flex-col gap-1.5") {
				head("Train")
				for l, i in LIVERIES {
					ui.key(i)
					if ui.div(ui.cx("flex cursor-pointer items-center gap-3 rounded-md px-2 py-0.5 ring-1 ring-inset", i == app.pick_liv ? "bg-rail-ink/80 ring-rail-brass" : "ring-rail-cream/15 hover:bg-rail-ink/50"), {.Focusable}) {
						if ui.clicked() do app.pick_liv = i
						if ui.div("flex h-5 w-10 flex-col overflow-hidden rounded-sm") {
							for c in ([]vec3{l.upper, l.belt, l.lower}) { ui.el("flex-1"); ui.last_style().bg = {c.x, c.y, c.z, 1} }
						}
						ui.text(l.name, "text-sm font-bold text-rail-cream")
						ui.text(l.sub, "ml-auto text-xs text-rail-cream/75")
					}
				}
				if ui.div("flex gap-2") { if seg("2 cars", app.pick_sets == 1) do app.pick_sets = 1; if seg("4 cars", app.pick_sets == 2) do app.pick_sets = 2 }
			}
			if ui.div("flex flex-col gap-1.5") {
				head("Doors")
				if ui.div("flex gap-2") { if seg("Conductor, as on the line", !app.own_doors) do app.own_doors = false; if seg("I work them", app.own_doors) do app.own_doors = true }
			}
			if ui.div("flex flex-col gap-1.5") {
				if ui.div("flex justify-between") { head("Time of day"); ui.text(hhmm(f64(app.hour) * 3600), "text-sm font-bold text-rail-brass tabular-nums") }
				if ui.slider(&app.hour, 5, 23, "h-2 w-full rounded-full bg-rail-ink", "bg-rail-brass rounded-full", "size-5 rounded-full bg-rail-cream ring-2 ring-rail-ink", .25) do env.hour_off = f64(app.hour) * 3600 - clock
			}
			if ui.div("flex gap-2") do for s in Season { ui.key(int(s)); if seg(SEASON_JA[s], env.season == s) do env.season = s }
			if ui.div("flex gap-2") do for w in Weather { ui.key(int(w)); if seg(fmt.tprint(w), env.weather == w) do env.weather = w }
			}
			if ui.div("flex shrink-0 gap-2") {
				if ui.button("Learn to drive", "flex-1 rounded-lg bg-rail-cream px-3 py-3 text-center text-lg font-bold text-rail-ink ring-1 ring-rail-brass hover:bg-white focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-rail-caution") do begin_lesson()
				if ui.button("Take the controls", "flex-1 rounded-lg bg-rail-brass px-3 py-3 text-center text-lg font-bold text-rail-ink ring-1 ring-rail-cream hover:bg-rail-cream focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-rail-caution") do start_duty()
			}
		}
		if ui.div("flex flex-col justify-end") {
			ui.text("Map data © OpenStreetMap contributors (ODbL). Elevation: GSI Japan.", "rounded bg-black/45 px-2 py-1 text-xs text-white/85")
		}
	}
	_ = strings.concatenate
}
