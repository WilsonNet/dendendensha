// Everything you hear is synthesised: traction motors, rail joints, flanges, brakes, bells, surf, cicadas.
package enoden

import "core:math"
import sdl "vendor:sdl3"

RATE :: 48000
Audio :: struct {
	stream:                          ^sdl.AudioStream,
	mute:                            bool,
	vol:                             f32,
	ph:                              [12]f32,
	lp:                              [16]f32,
	rng:                             u32,
	// smoothed controls
	speed, amps, curve, hiss, horn, bell, sea, rain, cab, cicada, xing, comp, buzz, tunnel, power: f32,
	horn_on:                         bool,
	thump:                           [8]struct { t, g: f32 },
	next_joint:                      f32,
	bell_t, buzz_t, chime_t, kite_t: f32,
	last_bc:                         f32,
	ats_t:                           f32,
	dep_on:                          bool, // the station's departure bell
	dep, bell_ph:                    f32,
}
audio: Audio

audio_init :: proc() {
	spec := sdl.AudioSpec{format = .F32, channels = 2, freq = RATE}
	audio.stream = sdl.OpenAudioDeviceStream(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, nil, nil)
	audio.vol = .7
	audio.rng = 99
	audio.chime_t = 9
	audio.kite_t = 5
	audio.buzz_t = 9
	if audio.stream != nil do _ = sdl.ResumeAudioStreamDevice(audio.stream)
}
thump :: proc(g: f32) { for &t in audio.thump do if t.t > .3 || t.g == 0 { t = {0, g}; return } }

Sound_In :: struct { cab: bool, sea, rain, cicada, xing: f32, tunnel: bool, ext_gain: f32 }

audio_step :: proc(dt: f32, si: Sound_In) {
	a := &audio
	if a.stream == nil do return
	t := player
	if t != nil { // rail joints every 25 m, one double knock per bogie
		d := t.v * dt
		a.next_joint -= d
		if a.next_joint <= 0 && t.v > .5 { thump(min(.25 + t.v * .055, .8)); a.next_joint += 0; @(static) k: int; GAP := [6]f32{1.65, 7.35, 1.65, 7.35, 1.65, 5.35}; a.next_joint = GAP[k % 6]; k += 1 }
	}
	queued := int(sdl.GetAudioStreamQueued(a.stream)) / 8
	need := min(RATE / 14 - queued, 8192)
	if need <= 0 do return
	buf := make([]f32, need * 2, context.temp_allocator)
	v, amps, curve, hiss: f32
	if t != nil {
		v = t.v; amps = t.amps / 470
		curve = abs(path_of(t).curv[idx(path_of(t), t.s)])
		hiss = clamp((a.last_bc - t.bc) * .06, 0, 1) + (t.brake == BRAKES && t.bc < 420 ? .6 : 0)
		a.last_bc = t.bc
	}
	K :: 1.0 / f32(RATE)
	g := si.ext_gain
	saw :: proc(p: f32) -> f32 { x := p - math.floor(p); return x * 2 - 1 }
	sn :: proc(p: f32) -> f32 { return math.sin(p * math.TAU) }
	for i in 0 ..< need {
		q: f32 = .0006
		a.speed += (v - a.speed) * q; a.amps += (amps - a.amps) * q * 2; a.curve += (curve - a.curve) * q; a.hiss += (hiss - a.hiss) * q * 3
		a.horn += ((a.horn_on ? 1 : 0) - a.horn) * q * 8; a.sea += (si.sea - a.sea) * q * .2; a.rain += (si.rain - a.rain) * q * .3
		a.cab += ((si.cab ? 1 : 0) - a.cab) * q; a.cicada += (si.cicada - a.cicada) * q * .1; a.xing += (si.xing - a.xing) * q; a.tunnel += ((si.tunnel ? 1 : 0) - a.tunnel) * q * .5
		a.rng = a.rng * 1664525 + 1013904223
		n := f32(i32(a.rng)) / 2147483648
		// train
		f0 := a.speed * 30 * LIVERIES[t != nil ? t.liv : 0].motor_pitch
		a.ph[0] += f0 * K; a.ph[1] += f0 * 2.51 * K; a.ph[2] += f0 * 5.53 * K; a.ph[3] += a.speed * 9 * K
		load := .10 + a.amps
		motor := (saw(a.ph[0]) * .30 + sn(a.ph[1]) * .34 + sn(a.ph[2] + sn(a.ph[0]) * .3) * .24) * load * min(a.speed * .35, 1)
		a.lp[0] += (motor - a.lp[0]) * .16
		a.lp[1] += (n - a.lp[1]) * .035; a.lp[2] += (a.lp[1] - a.lp[2]) * .05
		roll := (a.lp[1] * .8 + a.lp[2] * 3.2) * min(a.speed * .085, 1) * (1 + a.tunnel * 1.3)
		sq := max(a.curve - .010, 0) * 28 * min(a.speed * .3, 1)
		a.lp[3] += (n - a.lp[3]) * .30; a.ph[4] += (2350 + a.lp[2] * 2600) * K
		squeal := (sn(a.ph[4]) * .5 + (n - a.lp[3]) * .10) * min(sq, 1) * .10 * (.6 + .4 * sn(a.ph[3]))
		knock: f32
		for &th in a.thump do if th.g > 0 { th.t += K; e := math.exp(-th.t * 38); knock += (sn(th.t * 86) * .75 + a.lp[1] * 2.6) * e * th.g; if th.t > .3 do th.g = 0 }
		a.lp[4] += (n - a.lp[4]) * .5
		air := (n - a.lp[4]) * a.hiss * .30
		cmp_on := t != nil && t.mr < 735 ? f32(1) : 0
		a.comp += (cmp_on - a.comp) * q * .5; a.ph[5] += 23 * K
		comp := (saw(a.ph[5]) * .4 + a.lp[1]) * a.comp * .07
		a.ph[6] += 370 * K; a.ph[7] += 466 * K
		horn := (saw(a.ph[6]) + saw(a.ph[7]) * .8 + sn(a.ph[6] * 2)) * a.horn * .16
		a.lp[5] += (horn - a.lp[5]) * .35
		train := a.lp[0] * .50 + roll * .55 + squeal + knock * .55 + air + comp + a.lp[5]
		// surroundings
		a.bell_t += K; if a.bell_t > .46 do a.bell_t = 0
		bell := (sn(a.bell_t * 705) + sn(a.bell_t * 742) * .7 + sn(a.bell_t * 1480) * .25) * math.exp(-a.bell_t * 7) * a.xing * .22
		a.ph[8] += .083 * K; a.ph[9] += .127 * K
		sw := math.pow(.5 + .5 * sn(a.ph[8]), 2.2) * .8 + math.pow(.5 + .5 * sn(a.ph[9] + .3), 3) * .6 + .12
		a.lp[6] += (n - a.lp[6]) * (.05 + .10 * sw)
		sea := (a.lp[6] * 1.0 + a.lp[2] * 1.6) * sw * a.sea * .55
		a.lp[7] += (n - a.lp[7]) * .62
		rain := (a.lp[7] * .35 + (n > .9985 ? n : 0) * .5) * a.rain * .20
		a.ph[10] += 4300 * K; a.ph[11] += 37 * K
		cic := (n * .4 + sn(a.ph[10])) * math.pow(.5 + .5 * sn(a.ph[11]), 3) * a.cicada * .030 * (.6 + .4 * sn(a.ph[8] * 3))
		wind := a.lp[2] * a.speed * a.speed * .010
		a.kite_t -= K
		kite: f32
		if a.kite_t < 0 { u := -a.kite_t; kf := u < .35 ? 2500 + u * 1500 : 3000 - (u - .35) * 700 + sn(u * 9) * 160 * smooth(.5, .9, u); kite = sn(u * kf) * smooth(0, .06, u) * smooth(1.9, 1.3, u) * .018 * clamp(a.sea * 1.6, 0, 1); if u > 1.9 { a.kite_t = 9 + math.abs(n) * 16 } }
		ext := bell + sea + rain + cic + wind + kite
		// inside, the body muffles the world and booms a little
		a.lp[8] += (ext - a.lp[8]) * .10
		a.lp[9] += (train - a.lp[9]) * .28
		mix_ := math.lerp(ext, a.lp[8] * 1.1 + bell * .25, a.cab) + math.lerp(train, a.lp[9] * .9 + train * .25, a.cab) * g
		a.chime_t += K // door chime
		if a.chime_t < 1.2 { u := a.chime_t; mix_ += (sn(u * (u < .45 ? 988 : 784)) * math.exp(-math.mod(u, .45) * 5)) * .10 * g }
		a.dep += ((a.dep_on ? 1 : 0) - a.dep) * q * 6
		{ ring := .55 + .45 * sn(a.bell_ph * 19); a.bell_ph += K; if a.bell_ph > 60 do a.bell_ph -= 60
			mix_ += (sn(a.bell_ph * 1244) + sn(a.bell_ph * 1862) * .6 + sn(a.bell_ph * 3110) * .25) * ring * a.dep * .045 * (1 - a.cab * .55) * g }
		a.buzz_t += K // the conductor's buzzer, heard in the cab
		if a.buzz_t < .7 do mix_ += saw(a.buzz_t * 172) * smooth(0, .01, a.buzz_t) * smooth(.7, .66, a.buzz_t) * .11 * a.cab
		a.ats_t -= K
		if a.ats_t > 0 do mix_ += sn(a.ats_t * 1100) * (math.mod(a.ats_t, .16) < .08 ? .08 : 0)
		o := math.tanh(mix_ * 1.35) * (a.mute ? 0 : a.vol)
		a.lp[10] += (o - a.lp[10]) * .5
		buf[i * 2] = o
		buf[i * 2 + 1] = a.lp[10] * .5 + o * .5
	}
	_ = sdl.PutAudioStreamData(a.stream, raw_data(buf), i32(len(buf) * 4))
}
