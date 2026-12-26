// A fixed tour of views for measuring: `--tour=DIR` renders each, saves a picture, and times the frame and every
// pass of it. Run it before and after a change to see both what it gained and what it did to the picture.
package enoden

import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"
import ui "vinland:vui"
import vsg "vinland:vui/sdlgpu"
import sdl "vendor:sdl3"

Prof_Part :: enum { Upload, Sky, Shadow, World, Ao, Bloom, Post }
prof: struct {
	on: bool, // submits and waits after each pass; the sum is a little above a normal frame
	t:  time.Tick,
	ms: [Prof_Part][dynamic]f32,
}
prof_mark :: proc(cmd: ^^sdl.GPUCommandBuffer, part: Prof_Part) {
	if !prof.on do return
	_ = sdl.SubmitGPUCommandBuffer(cmd^)
	_ = sdl.WaitForGPUIdle(gpu.dev)
	n := time.tick_now()
	append(&prof.ms[part], f32(time.duration_milliseconds(time.tick_diff(prof.t, n))))
	cmd^ = sdl.AcquireGPUCommandBuffer(gpu.dev)
	prof.t = n
}

@(private = "file") Stop_View :: struct { name: string, cam: Cam_Mode, st: int, hour: f32, season: Season, weather: Weather, run: f32 }
@(private = "file")
TOUR := [?]Stop_View {
	{"cab_bay", .Cab, 8, 15, .Spring, .Clear, 0},
	{"cab_town", .Cab, 4, 10, .Summer, .Clear, 14},
	{"cab_night", .Cab, 2, 18.9, .Winter, .Clear, 12},
	{"chase_hill", .Chase, 10, 15, .Autumn, .Clear, 0},
	{"chase_town", .Chase, 3, 9, .Spring, .Clear, 0},
	{"chase_rain", .Chase, 6, 18.9, .Winter, .Rain, 10},
	{"lineside", .Trackside, 6, 11, .Summer, .Clear, 30},
	{"window", .Window, 9, 14, .Summer, .Cloudy, 20},
	{"aerial", .Drone, 7, 11, .Summer, .Clear, 5},
}

// Mean without the slowest and fastest tenth: some work is done only every third frame, which a median would hide.
typical :: proc(a: []f32) -> (m: f32) { if len(a) == 0 do return 0; slice.sort(a); k := a[len(a) / 10:len(a) - len(a) / 10]; for x in k do m += x; return m / f32(len(k)) }
median :: proc(a: []f32) -> f32 { if len(a) == 0 do return 0; slice.sort(a); return a[len(a) / 2] }

tour_run :: proc(ctx: ^ui.Context, vr: ^vsg.Renderer, dir: string) {
	_ = os.make_directory(dir)
	tex := tex_make(u32(opts.w), u32(opts.h), .R8G8B8A8_UNORM, {.COLOR_TARGET, .SAMPLER})
	fmt.printf("%-11s %6s %6s |", "ms", "frame", "cpu")
	for p in Prof_Part do fmt.printf(" %6v", p)
	fmt.println("  Mtris")
	total: f32
	for v in TOUR {
		app.pick_st, app.pick_dir, app.hour = v.st - 1, 1 if v.st == 15 else 0, v.hour
		env.season, env.weather = v.season, v.weather
		env_snap(); env.time = 20; env.exposure = 0
		start_duty(); cam_set(v.cam); autopilot = true; app.fade = 1
		for x: f32 = 0; x < v.run; x += .04 { view.pos = at(path_of(player), player.s) + {0, 2, 0}; advance(.04, 1); free_all(context.temp_allocator) }
		whole, cpu: [dynamic]f32
		defer { delete(whole); delete(cpu) }
		for &p in prof.ms do clear(&p)
		for i in 0 ..< 70 { // settle, time whole frames, then time the passes
			prof.on = i >= 46
			if i < 12 do advance(opts.dt, 1) // the picture must not depend on how many frames were timed
			a := time.tick_now()
			prof.t = a
			_ = frame(ctx, vr, {}, i < 12 ? opts.dt : 0, 0, tex)
			b := time.tick_now()
			_ = sdl.WaitForGPUIdle(gpu.dev)
			if i >= 14 && i < 46 { append(&whole, f32(time.duration_milliseconds(time.tick_since(a)))); append(&cpu, f32(time.duration_milliseconds(time.tick_diff(a, b)))) }
			free_all(context.temp_allocator)
		}
		prof.on = false
		if opts.detail { // what the frame gains when one kind of thing is left out
			save_png(tex, u32(opts.w), u32(opts.h), strings.concatenate({dir, "/", v.name, ".png"}, context.temp_allocator))
			base := median(whole[:])
			fmt.printf("%-11s %6.2f |", v.name, base)
			for part in Scene_Part {
				gpu.skip = {part}
				t: [dynamic]f32
				for i in 0 ..< 12 { a := time.tick_now(); _ = frame(ctx, vr, {}, 0, 0, tex); _ = sdl.WaitForGPUIdle(gpu.dev); if i > 1 do append(&t, f32(time.duration_milliseconds(time.tick_since(a)))); free_all(context.temp_allocator) }
				fmt.printf(" %v %.1f", part, base - median(t[:]))
				delete(t)
			}
			gpu.skip = {}
			fmt.println()
			continue
		}
		m := typical(whole[:])
		total += m
		fmt.printf("%-11s %6.2f %6.2f |", v.name, m, typical(cpu[:]))
		for p in Prof_Part do fmt.printf(" %6.2f", typical(prof.ms[p][:]))
		fmt.printfln("  %5.2f  %d of %d hidden", f32(gpu.drawn_tris) / 1e6, skyline.hidden, skyline.tested)
		save_png(tex, u32(opts.w), u32(opts.h), strings.concatenate({dir, "/", v.name, ".png"}, context.temp_allocator))
	}
	fmt.printfln("mean frame %.2f ms", total / len(TOUR))
}
