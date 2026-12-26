// Dynamic resolution. The scene is drawn smaller when the GPU cannot keep up and enlarged by upscale.frag; the HUD
// always stays at full size. SDL 3.4 has no GPU timers, so a thread waits for each frame's fence and notes when it fell.
package enoden

import "core:sync"
import "core:thread"
import "core:time"
import sdl "vendor:sdl3"

// Between these and 1 the upscaler would cost more than the pixels it saves.
SCALES := [?]f32{1, .85, .77, .70}
@(private = "file") Ticket :: struct { f: ^sdl.GPUFence, t: time.Tick }
dynres: struct {
	auto:       bool,
	tier:       int,
	ema:        f32, // GPU milliseconds of a frame
	over, under, rest: int,
	budget:     f32,
	q:          [8]Ticket,
	head, tail: int,
	mu:         sync.Mutex,
	cv:         sync.Cond,
	last:       time.Tick,
	ms:         f32, // of the newest frame; 0 = already read
	th:         ^thread.Thread,
	moves:      int, // changes of size so far
}

dynres_start :: proc(hz: f32) {
	d := &dynres
	d.auto, d.budget = true, 1000 / clamp(hz, 30, 60)
	d.th = thread.create_and_start(proc() {
		d := &dynres
		for {
			sync.mutex_lock(&d.mu)
			for d.head == d.tail do sync.cond_wait(&d.cv, &d.mu)
			k := d.q[d.tail % len(d.q)]
			sync.mutex_unlock(&d.mu)
			f := k.f
			_ = sdl.WaitForGPUFences(gpu.dev, true, &f, 1)
			n := time.tick_now()
			from := k.t
			if time.tick_diff(from, d.last) > 0 do from = d.last // the GPU was still busy with the frame before
			sync.mutex_lock(&d.mu)
			d.ms = f32(time.duration_milliseconds(time.tick_diff(from, n)))
			d.last = n
			d.tail += 1
			sync.mutex_unlock(&d.mu)
			sdl.ReleaseGPUFence(gpu.dev, f)
		}
	}, nil, .Normal, true)
}
// Waits for the watcher to let go of every fence, before the device goes away.
dynres_stop :: proc() { d := &dynres; if !d.auto do return; for _ in 0 ..< 200 { sync.mutex_lock(&d.mu); idle := d.head == d.tail; sync.mutex_unlock(&d.mu); if idle do break; sdl.Delay(1) } }

frame_submit :: proc(cmd: ^sdl.GPUCommandBuffer) {
	d := &dynres
	if !d.auto { _ = sdl.SubmitGPUCommandBuffer(cmd); return }
	sync.mutex_lock(&d.mu)
	room := d.head - d.tail < len(d.q)
	sync.mutex_unlock(&d.mu)
	if !room { _ = sdl.SubmitGPUCommandBuffer(cmd); return }
	t := time.tick_now()
	f := sdl.SubmitGPUCommandBufferAndAcquireFence(cmd)
	if f == nil do return
	sync.mutex_lock(&d.mu)
	d.q[d.head % len(d.q)] = {f, t}
	d.head += 1
	sync.cond_signal(&d.cv)
	sync.mutex_unlock(&d.mu)
}

// Picks the size for the next frame. Quick to give way, slow to come back, so that it never flickers between two.
dynres_step :: proc() -> f32 {
	d := &dynres
	if !d.auto do return SCALES[d.tier]
	sync.mutex_lock(&d.mu)
	ms := d.ms
	d.ms = 0
	sync.mutex_unlock(&d.mu)
	if ms > 0 { m := min(ms, d.budget * 2.5); d.ema = d.ema == 0 ? m : d.ema + (m - d.ema) * .1 } // one long hitch must not count as slowness
	d.rest = max(d.rest - 1, 0)
	if d.rest > 0 || ms == 0 do return SCALES[d.tier]
	load := d.ema / d.budget
	d.over = load > .97 ? d.over + 1 : 0
	d.under = load < .74 ? d.under + 1 : 0
	if d.over > 12 && d.tier < len(SCALES) - 1 { d.tier += load > 1.25 ? min(2, len(SCALES) - 1 - d.tier) : 1; d.over = 0; d.rest = 45; d.moves += 1 }
	else if d.under > 240 && d.tier > 0 { d.tier -= 1; d.under = 0; d.rest = 90; d.moves += 1 }
	return SCALES[d.tier]
}
