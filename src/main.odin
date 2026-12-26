// Enoden simulator: Fujisawa to Kamakura on SDL3 and Odin.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import sdl "vendor:sdl3"
import stbi "vendor:stb/image"
import ui "vinland:vui"
import "vinland:vui/fonts"
import "vinland:vui/rail"
import vsg "vinland:vui/sdlgpu"

WORLD_BIN := #load("../assets/world.bin")

Opts :: struct {
	shot, tour:      string,
	w, h:            int,
	frames, msaa, lineup, parked: int,
	cam, st, liv, sets: int,
	scale: f32, // of the resolution; 0 = by load
	s, hour, speed, yaw, pitch, dt: f32,
	pos:             vec3,
	look:            [6]f32, // eye and target in the front car's space
	detail, crowdlog, have_look, have_pos, near, menu, nohud, auto, bench, up, own_doors: bool,
	season, weather: int,
	run, quit:       f32,
	lesson:          int, // 1 + step to show
}
opts := Opts{w = 1600, h = 900, frames = 6, msaa = 4, cam = -1, st = 0, sets = 2, s = -1, hour = 15.5, season = 1, dt = 1.0 / 60}

parse_args :: proc() {
	for a in os.args[1:] {
		k, _, v := strings.partition(strings.trim_left(a, "-"), "=")
		n, _ := strconv.parse_f32(v)
		switch k {
		case "shot": opts.shot = v
		case "tour": opts.tour = v; opts.nohud = true
		case "size": a, _, b := strings.partition(v, "x"); opts.w, _ = strconv.parse_int(a); opts.h, _ = strconv.parse_int(b)
		case "frames": opts.frames = int(n)
		case "detail": opts.detail = true
		case "doors": opts.own_doors = v == "own"
		case "crowdlog": opts.crowdlog = true
		case "lineup": opts.lineup = int(n)
		case "nocull": skyline.off = true
		case "scale": if v == "auto" { opts.scale = 0 } else { opts.scale = n; for q, i in SCALES do if abs(q - n) < .03 do dynres.tier = i }
		case "parked": opts.parked = int(n)
		case "msaa": opts.msaa = int(n)
		case "cam": opts.cam = int(n) - 1
		case "station": opts.st = int(n) - 1
		case "train": opts.liv = int(n) - 1
		case "cars": opts.sets = max(int(n) / 2, 1)
		case "s": opts.s = n
		case "hour": opts.hour = n
		case "speed": opts.speed = n
		case "yaw": opts.yaw = n * math.RAD_PER_DEG
		case "pitch": opts.pitch = n * math.RAD_PER_DEG
		case "season": opts.season = int(n)
		case "weather": opts.weather = int(n)
		case "pos": p := strings.split(v, ",", context.temp_allocator); for q, i in p[:min(len(p), 3)] do opts.pos[i], _ = strconv.parse_f32(q); opts.have_pos = true
		case "look": p := strings.split(v, ",", context.temp_allocator); for q, i in p[:min(len(p), 6)] do opts.look[i], _ = strconv.parse_f32(q); opts.have_look = true
		case "near": opts.near = true
		case "quit": opts.quit = n
		case "run": opts.run = n
		case "menu": opts.menu = true
		case "lesson": opts.lesson = max(int(n), 1)
		case "nohud": opts.nohud = true
		case "auto": opts.auto = true
		case "up": opts.up = true
		case "bench": opts.bench = true
		case "help", "h": fmt.println("enoden [--size=1600x900] [--msaa=1|2|4] [--shot=out.png --cam=1..7 --station=1..15 --hour=16.5 --season=0..3 --weather=0..3 --doors=own ...]"); os.exit(0)
		}
	}
}

flatten :: proc() {
	g := &gpu
	all := builder_make()
	defer builder_free(&all)
	g.tree_mesh = tree_meshes(&all)
	g.strewn = scatter_meshes(&all)
	models_build(&all)
	for k, c in chunk_builders {
		ch := Chunk{lo = 1e9, hi = -1e9}
		for l in Layer {
			b := &c[l]
			for v in b.v { ch.lo = {min(ch.lo.x, v.pos.x), min(ch.lo.y, v.pos.y), min(ch.lo.z, v.pos.z)}; ch.hi = {max(ch.hi.x, v.pos.x), max(ch.hi.y, v.pos.y), max(ch.hi.z, v.pos.z)} }
			base := u32(len(all.v))
			ch.rng[l] = {u32(len(all.i)), u32(len(b.i))}
			append(&all.v, ..b.v[:])
			reserve(&all.i, len(all.i) + len(b.i))
			for i in b.i do append(&all.i, i + base)
			builder_free(b)
		}
		_ = k
		if ch.lo.x < 1e8 do append(&g.chunks, ch)
		free(c)
	}
	delete(chunk_builders)
	fmt.printfln("world: %d chunks, %.2fM vertices, %.2fM triangles", len(g.chunks), f32(len(all.v)) / 1e6, f32(len(all.i)) / 3e6)
	g.vb = buf_make(raw_data(all.v), len(all.v) * size_of(Vertex), {.VERTEX})
	g.ib = buf_make(raw_data(all.i), len(all.i) * 4, {.INDEX})
	inst := make([dynamic]Instance)
	defer delete(inst)
	for _, t in tree_inst {
		tc := Tree_Chunk{lo = 1e9, hi = -1e9}
		for l, k in t {
			tc.kind[k] = {u32(len(inst)), u32(len(l))}
			for q in l { r := q.pos.w; tc.lo = {min(tc.lo.x, q.pos.x - r), min(tc.lo.y, q.pos.y - 1), min(tc.lo.z, q.pos.z - r)}; tc.hi = {max(tc.hi.x, q.pos.x + r), max(tc.hi.y, q.pos.y + r * 1.4), max(tc.hi.z, q.pos.z + r)} }
			append(&inst, ..l[:])
		}
		append(&g.trees, tc)
	}
	scatter_flatten(&inst)
	kit_flatten()
	g.inst = buf_make(raw_data(inst), len(inst) * size_of(Instance), {.VERTEX})
	ws := make([dynamic]Wire)
	defer delete(ws)
	for _, l in wire_list {
		wc := Wire_Chunk{lo = 1e9, hi = -1e9, rng = {u32(len(ws)), u32(len(l))}}
		for q in l do for e in ([]vec3{q.a.xyz, q.b.xyz}) { wc.lo = {min(wc.lo.x, e.x), min(wc.lo.y, e.y), min(wc.lo.z, e.z)}; wc.hi = {max(wc.hi.x, e.x), max(wc.hi.y, e.y), max(wc.hi.z, e.z)} }
		append(&ws, ..l[:])
		append(&g.wire_chunks, wc)
	}
	g.wires = buf_make(raw_data(ws), len(ws) * size_of(Wire), {.VERTEX})
}

save_png :: proc(tex: ^sdl.GPUTexture, w, h: u32, path: string) {
	x := sdl.CreateGPUTransferBuffer(gpu.dev, {usage = .DOWNLOAD, size = w * h * 4})
	cmd := sdl.AcquireGPUCommandBuffer(gpu.dev)
	cp := sdl.BeginGPUCopyPass(cmd)
	sdl.DownloadFromGPUTexture(cp, {texture = tex, w = w, h = h, d = 1}, {transfer_buffer = x, pixels_per_row = w, rows_per_layer = h})
	sdl.EndGPUCopyPass(cp)
	fence := sdl.SubmitGPUCommandBufferAndAcquireFence(cmd)
	_ = sdl.WaitForGPUFences(gpu.dev, true, &fence, 1)
	sdl.ReleaseGPUFence(gpu.dev, fence)
	p := ([^]u8)(sdl.MapGPUTransferBuffer(gpu.dev, x, false))
	for i in 0 ..< w * h do p[i * 4 + 3] = 255
	stbi.write_png(strings.clone_to_cstring(path, context.temp_allocator), i32(w), i32(h), 4, p, i32(w * 4))
	sdl.UnmapGPUTransferBuffer(gpu.dev, x)
	sdl.ReleaseGPUTransferBuffer(gpu.dev, x)
}

handle :: proc(step: int) { // one combined handle: brake 8..1, neutral, power 1..5
	t := player
	if autopilot do return
	pos := t.brake > 0 ? -t.brake : t.notch
	pos = clamp(pos + step, -BRAKES + 1, NOTCHES)
	if t.emg do return
	if pos > 0 && t.doors > .02 { say(own_doors() ? "Close the doors first" : "Doors are open: wait for the lamp and the buzzer", 2); pos = 0 }
	t.notch = max(pos, 0)
	t.brake = max(-pos, 0)
}

main :: proc() {
	parse_args()
	headless := opts.shot != "" || opts.bench || opts.tour != ""
	if headless do _ = sdl.SetHint("SDL_VIDEO_DRIVER", "offscreen")
	_ = sdl.SetAppMetadata("Enoden", "1.0", "enoden")
	if !sdl.Init(headless ? {.VIDEO} : {.VIDEO, .AUDIO, .GAMEPAD}) do die("SDL")
	defer sdl.Quit()
	win: ^sdl.Window
	if !headless {
		win = sdl.CreateWindow("江ノ電 ENODEN", i32(opts.w), i32(opts.h), {.RESIZABLE, .HIGH_PIXEL_DENSITY})
		if win == nil do die("window")
	}
	t0 := time.tick_now()
	stage :: proc(t: ^time.Tick, s: string) { n := time.tick_now(); fmt.printfln("%-10s %5.0f ms", s, time.duration_milliseconds(time.tick_diff(t^, n))); t^ = n }
	world_load(WORLD_BIN); stage(&t0, "load")
	plat_table()
	signs_build(); stage(&t0, "signs")
	gpu_init(win, opts.msaa); stage(&t0, "gpu")
	gpu.sign = tex_make(ATLAS, ATLAS_H, .R8G8B8A8_UNORM, {.SAMPLER, .COLOR_TARGET}, 6)
	tex_upload(gpu.sign, signs.px, ATLAS, ATLAS_H, true)
	delete(signs.px)
	terrain_build(); stage(&t0, "terrain")
	buildings_build(); stage(&t0, "buildings")
	track_build(); stage(&t0, "track")
	streets_build(); lanes_build(); landmarks_build(); trees_build(); parking_clear(); scatter_build(); town_map_build(); horizon_upload(); conceal_build(); stage(&t0, "scenery")
	flatten(); stage(&t0, "upload")
	signals_init()
	traffic_init()

	ctx: ui.Context
	ui.init(&ctx)
	defer ui.destroy(&ctx)
	fonts.register(&ctx)
	_, _ = ui.font_register_fallback(&ctx.fonts, "Noto Sans JP", FONT_SANS, 700)
	rail.register(&ctx)
	vr: vsg.Renderer
	if !vsg.init(&vr, gpu.dev, gpu.out_fmt) do return

	app = App{mode = .Menu, hud = true, pick_st = opts.st, pick_dir = opts.up ? 1 : 0, pick_liv = clamp(opts.liv, 0, 4), pick_sets = clamp(opts.sets, 1, 2), hour = opts.hour, own_doors = opts.own_doors, fade = 1}
	env.season = Season(clamp(opts.season, 0, 3)); env.weather = Weather(clamp(opts.weather, 0, 3))
	env_snap()
	env.time = 20
	view.wiper = -1.9
	sim_start(7, 1, f64(opts.hour), 0, 2)
	autopilot = true
	cam_set(.Drone)
	if !headless do audio_init()

	if opts.tour != "" { tour_run(&ctx, &vr, opts.tour); return }
	if headless { headless_run(&ctx, &vr); return }
	if opts.cam >= 0 { start_duty(); cam_set(Cam_Mode(opts.cam)); autopilot = opts.auto }
	if opts.scale == 0 do dynres_start(60)
	defer dynres_stop()

	last := time.tick_now()
	in_: ui.Input
	pad: ^sdl.Gamepad
	drag := false
	typed: [dynamic]u8
	menu_cut: f32
	for !app.quit {
		in_.pressed = {}; in_.released = {}; in_.keys_pressed = {}; in_.wheel = 0; in_.click_count = 0
		clear(&typed)
		e: sdl.Event
		pp := sdl.GetWindowPixelDensity(win)
		_ = pp
		for sdl.PollEvent(&e) {
			#partial switch e.type {
			case .QUIT: app.quit = true
			case .MOUSE_MOTION:
				in_.mouse = {e.motion.x, e.motion.y}; in_.mouse_inside = true
				if drag { cam.yaw += e.motion.xrel * .0035 * (cam.mode == .Free ? 1 : 1) / cam.zoom; cam.pitch = clamp(cam.pitch - e.motion.yrel * .0035 / cam.zoom, -1.45, 1.45) }
			case .MOUSE_BUTTON_DOWN, .MOUSE_BUTTON_UP:
				dn := e.type == .MOUSE_BUTTON_DOWN
				b: ui.Mouse_Button = e.button.button == 1 ? .Left : e.button.button == 3 ? .Right : .Middle
				in_.mouse = {e.button.x, e.button.y}
				if dn { in_.pressed += {b}; in_.buttons += {b}; in_.click_count = int(e.button.clicks) } else { in_.released += {b}; in_.buttons -= {b} }
				if b == .Right && app.mode == .Drive { drag = dn; _ = sdl.SetWindowRelativeMouseMode(win, dn) }
			case .MOUSE_WHEEL:
				in_.wheel = {-e.wheel.x * 48, -e.wheel.y * 48}
				if app.mode == .Drive do cam.zoom = clamp(cam.zoom * math.pow(f32(1.12), e.wheel.y), .4, 6)
			case .KEY_DOWN:
				in_.mods = {}
				if .LSHIFT in e.key.mod || .RSHIFT in e.key.mod do in_.mods += {.Shift}
				if app.mode != .Drive do #partial switch e.key.scancode {
				case .TAB: in_.keys_pressed += {.Tab}
				case .RETURN: in_.keys_pressed += {.Enter}
				case .SPACE: in_.keys_pressed += {.Space}
				case .LEFT: in_.keys_pressed += {.Left}
				case .RIGHT: in_.keys_pressed += {.Right}
				}
				key_down(win, e.key.scancode, e.key.repeat)
			case .GAMEPAD_ADDED: if pad == nil do pad = sdl.OpenGamepad(e.gdevice.which)
			case .GAMEPAD_REMOVED: if pad != nil { sdl.CloseGamepad(pad); pad = nil }
			case .GAMEPAD_BUTTON_DOWN: if app.mode == .Drive do #partial switch sdl.GamepadButton(e.gbutton.button) {
				case .RIGHT_SHOULDER: handle(1)
				case .LEFT_SHOULDER: handle(-1)
				case .EAST: if !autopilot do player.brake = BRAKES; player.notch = autopilot ? player.notch : 0
				case .WEST: if !autopilot do door_toggle()
				case .NORTH: cam_set(Cam_Mode((int(cam.mode) + 1) % 6))
				case .START: app.mode = .Paused
				}
			case .GAMEPAD_AXIS_MOTION:
			}
		}
		now := time.tick_now()
		dt := clamp(f32(time.duration_seconds(time.tick_diff(last, now))), .0005, .1)
		last = now
		if opts.quit > 0 && env.time > 20 + opts.quit { fmt.printfln("closing after %.0f s, %.0f fps, GPU %.1f ms at %.0f%% of %d x %d after %d changes, %.0f m run", opts.quit, app.fps, dynres.ema, SCALES[dynres.tier] * 100, gpu.ow, gpu.oh, dynres.moves, player.odo); app.quit = true }
		app.fps = damp(app.fps, 1 / dt, 2, dt)
		ks := sdl.GetKeyboardState(nil)
		driving := app.mode == .Drive
		mv: vec3
		if driving && cam.mode == .Free {
			sp: f32 = ks[int(sdl.Scancode.LSHIFT)] ? 90 : 18
			ax :: proc(ks: [^]bool, a, b: sdl.Scancode) -> f32 { return (ks[int(a)] ? 1 : 0) - (ks[int(b)] ? 1 : 0) }
			mv = {ax(ks, .RIGHT, .LEFT), ax(ks, .PAGEUP, .PAGEDOWN), ax(ks, .UP, .DOWN)} * sp
		}
		horn := driving && ks[int(sdl.Scancode.H)]
		if pad != nil && driving {
			dz :: proc(v: i16) -> f32 { f := f32(v) / 32767; return abs(f) < .16 ? 0 : f }
			cam.yaw += dz(sdl.GetGamepadAxis(pad, .RIGHTX)) * dt * 2; cam.pitch = clamp(cam.pitch - dz(sdl.GetGamepadAxis(pad, .RIGHTY)) * dt * 1.4, -1.4, 1.4)
			horn ||= sdl.GetGamepadButton(pad, .SOUTH)
		}
		audio.horn_on = horn
		app.warp = driving && !lesson.on && ks[int(sdl.Scancode.T)] && player.v < .05 && (player.cue == .Open || player.cue == .Check || player.going < 0)
		if app.mode != .Paused && !(app.mode == .Drive && lesson.on && lesson.hold) do advance(dt, app.warp ? 10 : 1)
		else if app.mode == .Drive do app.pulse += dt
		if app.mode == .Drive do lesson_step(dt)
		if app.mode == .Drive && !lesson.on && duty.finished && player.v == 0 && player.doors > .9 do app.mode = .Result
		if app.mode == .Menu { // cycle the title shot
			autopilot = true
			menu_cut -= dt
			if menu_cut <= 0 { menu_cut = 16; @(static) q: int; ms := [3]Cam_Mode{.Drone, .Trackside, .Chase}; cam_set(ms[q % 3]); q += 1 }
		}
		if frame(&ctx, &vr, in_, dt, mv, nil) do audio_step(dt, sound_in())
		free_all(context.temp_allocator)
	}
	_ = sdl.WaitForGPUIdle(gpu.dev)
}

advance :: proc(dt: f32, times: int) {
	for _ in 0 ..< times { sim_step(min(dt, .05), env.rain); crowd_step(dt) }
	traffic_step(dt, view.pos, env.night > .8 ? .5 : 1)
	env.time += dt
	view.wiper = env.rain > .1 ? damp(view.wiper, math.sin(env.time * 3.1) * .8, 14, dt) : damp(view.wiper, -1.9, 3, dt)
	for t, i in trains { @(static) prev: [6]bool; if t.player && t.door_cmd != prev[i] do audio.chime_t = 0; prev[i] = t.door_cmd }
	@(static) cue: Cue
	if player.cue != cue && player.cue == .Cleared && !own_doors() do audio.buzz_t = 0
	cue = player.cue
	audio.dep_on = player.cue == .Bell
	@(static) ats: bool
	if player.ats && !ats do audio.ats_t = 1
	ats = player.ats
}

sound_in :: proc() -> Sound_In {
	e := view.pos
	x: f32
	for &c in world.cross do if c.ring do x = max(x, 1 / (1 + math.pow(length3(c.pos - e) / 14, 2)))
	d: f32 = 400
	for r in 0 ..< 10 { q := f32(r) * 30; if dem(e.x, e.z + q) < 0 { d = q; break } }
	day := smooth(-.05, .2, view_sun())
	ex := length3(at(path_of(player), player.s) - e)
	return {cam.mode == .Cab || cam.mode == .Window, math.exp(-d / 110) * 1.0, env.rain, env.season == .Summer && env.weather != .Rain ? day * .9 : 0, x, env.dark > .4, cam.mode == .Cab || cam.mode == .Window ? 1 : clamp(1.3 / (1 + ex / 28), 0, 1)}
}
view_sun :: proc() -> f32 { return env.sun_el }
length3 :: proc(v: vec3) -> f32 { return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) }

key_down :: proc(win: ^sdl.Window, k: sdl.Scancode, rep: bool) {
	if k == .F11 && !rep { fs := .FULLSCREEN in sdl.GetWindowFlags(win); _ = sdl.SetWindowFullscreen(win, !fs); return }
	if k == .ESCAPE && !rep { if app.mode == .Drive do app.mode = .Paused; else if app.mode == .Paused do app.mode = .Drive; return }
	if app.mode != .Drive do return
	#partial switch k {
	case .W: handle(1)
	case .S: handle(-1)
	}
	if rep do return
	#partial switch k {
	case .UP: if cam.mode != .Free do handle(1)
	case .DOWN: if cam.mode != .Free do handle(-1)
	case .X: if !autopilot && !player.emg { player.notch = 0; player.brake = 0 }
	case .SPACE: if !autopilot { player.notch = 0; player.brake = BRAKES }
	case .D: if !autopilot do door_toggle()
	case .RETURN: lesson_enter()
	case .F: if lesson.on { say("The autopilot is off during the lesson", 2); return }; autopilot = !autopilot; player.notch = 0; player.brake = autopilot ? 0 : (player.v < .1 ? 5 : 0)
	case ._1, ._2, ._3, ._4, ._5, ._6, ._7: cam_set(Cam_Mode(int(k) - int(sdl.Scancode._1)))
	case .C: cam_set(Cam_Mode((int(cam.mode) + 1) % 7))
	case .TAB: if !app.hud { app.hud = true; app.full = false } else if !app.full && cam.mode == .Cab do app.full = true; else do app.hud = false // cab: small, full, off
	case .F1: app.help = !app.help
	case .M: audio.mute = !audio.mute
	case .K: env.weather = Weather((int(env.weather) + 1) % 4)
	case .L: env.season = Season((int(env.season) + 1) % 4)
	case .LEFTBRACKET: env.hour_off -= 1800
	case .RIGHTBRACKET: env.hour_off += 1800
	}
}

// Builds and submits one frame. `target` = nil draws to the window.
frame :: proc(ctx: ^ui.Context, vr: ^vsg.Renderer, in_: ui.Input, dt: f32, mv: vec3, target: ^sdl.GPUTexture) -> bool {
	cmd := sdl.AcquireGPUCommandBuffer(gpu.dev)
	out := target
	w, h := u32(opts.w), u32(opts.h)
	scale: f32 = 1
	if target == nil {
		if !sdl.WaitAndAcquireGPUSwapchainTexture(cmd, gpu.win, &out, &w, &h) || out == nil { _ = sdl.SubmitGPUCommandBuffer(cmd); sdl.Delay(8); return true }
		scale = sdl.GetWindowPixelDensity(gpu.win)
	}
	targets_resize(w, h, dynres_step())
	f: Frame_U
	cam_step(dt, mv)
	if opts.have_pos { view.pos = opts.pos; view.dir = dir_of(opts.yaw, opts.pitch); view.cab = false; view.rain_glass = 0 }
	if opts.near { p := path_of(player); d := tan_at(p, player.s) * player.dir; view.pos = at(p, player.s) + d * 7 + right_of(d) * 2.6 + {0, 2.4, 0}; e := at(p, player.s - player.dir * 1.5) + {0, 1.7, 0} - view.pos; l := length3(e); view.dir = e / l; view.cab = false }
	if opts.have_look { b: [4]Body; bg: [6]mat4; train_bodies(player, &b, &bg); q := opts.look; e, t := (b[0].m * vec4{q[0], q[1], q[2], 1}).xyz, (b[0].m * vec4{q[3], q[4], q[5], 1}).xyz; view.pos = e; view.dir = linalg.normalize(t - e); view.cab = cam.mode == .Cab && opts.look[2] > CAB_BACK; view.near = .03; view.fov = 50 * math.RAD_PER_DEG; view.rain_glass = 0 }
	if opts.parked > 0 { q := &parked[opts.parked % len(parked)]; e := q.pos + q.fwd * 4.6 + linalg.cross(vec3{0, 1, 0}, q.fwd) * (opts.parked % 2 == 0 ? 2.9 : -2.9); e.y = ground(e.x, e.z) + 1.45; view.pos = e; view.dir = linalg.normalize(q.pos + {0, .75, 0} - e); view.fov = 46 * math.RAD_PER_DEG; view.near = .05; view.cab = false; view.rain_glass = 0 }
	if opts.lineup > 0 && !opts.have_pos { view.pos = LINE_O + {0, 1.55, 6.6}; view.dir = linalg.normalize(vec3{0, -.06, -1}); view.fov = 36 * math.RAD_PER_DEG; view.near = .05; view.cab = false; view.rain_glass = 0 }
	env_step(&f, dt)
	scene_draw(&f, dt)
	app.fade = min(app.fade + dt * 1.2, 1)
	view.fade = app.fade
	view.sat = 1.04
	render_world(&cmd, &f, view, out, f.sun.y > 0 && env.cloud < 1.2)
	if !(opts.nohud && target != nil) {
		ui.make_current(ctx)
		ui.begin_frame(ctx, in_, {f32(w) / scale, f32(h) / scale}, scale, f64(env.time))
		hud_build(ctx)
		dl := ui.end_frame(ctx)
		vsg.prepare(vr, ctx, dl, cmd)
		c := sdl.GPUColorTargetInfo{texture = out, load_op = .LOAD, store_op = .STORE}
		p := sdl.BeginGPURenderPass(cmd, &c, 1, nil)
		vsg.draw(vr, ctx, dl, cmd, p, i32(w), i32(h))
		sdl.EndGPURenderPass(p)
	}
	frame_submit(cmd)
	return true
}

// Offscreen rendering for screenshots and frame-time measurements.
headless_run :: proc(ctx: ^ui.Context, vr: ^vsg.Renderer) {
	if !opts.menu {
		start_duty()
		if opts.cam >= 0 do cam_set(Cam_Mode(opts.cam))
		autopilot = opts.auto
		if opts.s >= 0 {
			t := player
			t.s = to_path(t.dir, opts.s)
			t.door_cmd = false; t.doors = 0; t.cue = .Riding; t.brake = 0; t.bc = 0
			t.v = opts.speed / 3.6; t.notch = opts.speed > 0 ? 3 : 0
			for i in 0 ..< 15 { k := t.dir > 0 ? i : 14 - i; if (stop_target(t, k) - t.s) * t.dir > -2 { t.next = k; break } }
			node, inside := place_of(opts.s)
			for &q in section do if q == 0 do q = -1
			for &q in berth do for &z in q do if z == 0 do z = -1
			t.node = inside ? node : t.dir > 0 ? node : node + 1
			t.going = inside ? -1 : clamp(node, 0, 5)
			duty.served = -1
		}
	}
	if opts.lesson > 0 { begin_lesson(); lesson.step = Lesson_Step(opts.lesson - 1); if lesson.step > .Open { player.next = 1 } }
	cam.yaw, cam.pitch = opts.yaw, opts.pitch
	app.fade = 1
	duty.msg_t = opts.nohud ? 0 : duty.msg_t
	for x: f32 = 0; x < opts.run; x += .04 { view.pos = at(path_of(player), player.s) + {0, 2, 0}; advance(.04, 1); if opts.crowdlog && int(x / 4) != int((x + .04) / 4) do crowd_log() } // the crowd lives where the camera is
	tex := tex_make(u32(opts.w), u32(opts.h), .R8G8B8A8_UNORM, {.COLOR_TARGET, .SAMPLER})
	times := make([dynamic]f32)
	for i in 0 ..< opts.frames {
		a := time.tick_now()
		if !opts.menu do advance(opts.dt, 1); else do env.time += opts.dt
		lesson_step(opts.dt)
		_ = frame(ctx, vr, {}, opts.dt, 0, tex)
		_ = sdl.WaitForGPUIdle(gpu.dev)
		append(&times, f32(time.duration_milliseconds(time.tick_since(a))))
		free_all(context.temp_allocator)
		_ = i
	}
	if opts.bench && len(times) > 10 {
		slice.sort(times[5:])
		q := times[5:]
		fmt.printfln("frame ms: median %.2f  p95 %.2f  tris %.2fM", q[len(q) / 2], q[len(q) * 95 / 100], f32(gpu.drawn_tris) / 1e6)
		fmt.println("thousand triangles (shadow ground x3, shadow trees x3, moving shadow, world, trees, moving):"); for n in gpu.tris[:10] do fmt.printf(" %d", n / 1000); fmt.println()
	}
	if opts.shot != "" { save_png(tex, u32(opts.w), u32(opts.h), opts.shot); fmt.println("saved", opts.shot) }
	if un := ui.unknown_classes(ctx); len(un) > 0 do fmt.println("unknown classes:", un)
}
