// People: a skeleton with free proportions, and motion computed from intent. There are no clips. Feet are
// planted in the ground and stepped by a gait clock, hands reach for goals through springs, and everything
// else (hips, spine, head, hair, bag) follows from that.
// Body space: +z ahead, +x to the left, y up, metres. The rest figure is 1.72 m tall with hanging arms.
package forge

import "core:math"
import "core:math/linalg"

Bone :: enum u8 {
	Hips, Spine, Chest, Neck, Head, Arm_L, Fore_L, Hand_L, Arm_R, Fore_R, Hand_R,
	Thigh_L, Shin_L, Foot_L, Thigh_R, Shin_R, Foot_R, Hair, Prop_L, Prop_R, Bag, Hem, Hem_Low,
}
BONES :: len(Bone)
AX :: f32(.178) // shoulder half width at rest
HX :: f32(.080) // hip half width
REST := [Bone]vec3{
	.Hips = {0, .93, 0}, .Spine = {0, 1.0, 0}, .Chest = {0, 1.17, 0}, .Neck = {0, 1.43, -.005}, .Head = {0, 1.50, 0},
	.Arm_L = {AX, 1.385, 0}, .Fore_L = {AX, 1.13, 0}, .Hand_L = {AX, .89, 0}, .Arm_R = {-AX, 1.385, 0}, .Fore_R = {-AX, 1.13, 0}, .Hand_R = {-AX, .89, 0},
	.Thigh_L = {HX, .90, 0}, .Shin_L = {HX, .49, 0}, .Foot_L = {HX, .075, 0}, .Thigh_R = {-HX, .90, 0}, .Shin_R = {-HX, .49, 0}, .Foot_R = {-HX, .075, 0},
	.Hair = {0, 1.63, -.085}, .Prop_L = {AX, .815, .01}, .Prop_R = {-AX, .815, .01}, .Bag = {0, 1.36, -.10}, .Hem = {0, .93, 0}, .Hem_Low = {0, .49, 0},
}
Bone_Mat :: [3]vec4 // rows of a 3x4 matrix, rest space to body or world space

Shape :: struct { size, leg, torso, arm, shoulder, hip, girth, head: f32 } // factors on the rest figure; size scales all
SHAPE :: Shape{1, 1, 1, 1, 1, 1, 1, 1}
Style :: struct { // how someone moves
	stride, bounce, sway, arms, stoop, turnout, lively: f32,
}
STYLE :: Style{1, 1, 1, 1, 0, .10, 1}

Pose :: struct {
	root:                vec3,
	pelvis, spine, head: vec3,    // yaw, pitch, roll; pitch leans ahead
	hand:                [2]vec3, // left, right goals in body space
	elbow:               [2]vec3, // which way the elbows point
	foot:                [2]vec3, // ankles
	foot_pitch, foot_yaw: [2]f32,
	upright:             [2]bool, // keep what the hand holds vertical (umbrella)
	hair, bag, hem:      vec2,    // sway: pitch, roll
	sit:                 f32,     // a skirt then lies along the thighs and falls from the knees
}

mat3 :: matrix[3, 3]f32
@(private = "file")
euler :: proc(e: vec3) -> mat3 {
	cy, sy, cx, sx, cz, sz := math.cos(e.x), math.sin(e.x), math.cos(e.y), math.sin(e.y), math.cos(e.z), math.sin(e.z)
	return mat3{cy, 0, sy, 0, 1, 0, -sy, 0, cy} * mat3{1, 0, 0, 0, cx, -sx, 0, sx, cx} * mat3{cz, -sz, 0, sz, cz, 0, 0, 0, 1}
}
// Two bones from `a` towards `t`, bent towards `pole`.
limb :: proc(a, t: vec3, l1, l2: f32, pole: vec3) -> (mid, end: vec3) {
	d := t - a
	L := linalg.length(d)
	dir := L > 1e-4 ? d / L : vec3{0, -1, 0}
	L = clamp(L, abs(l1 - l2) + .01, (l1 + l2) * .9985)
	c := clamp((l1 * l1 + L * L - l2 * l2) / (2 * l1 * L), -1, 1)
	p := linalg.normalize0(pole - dir * linalg.dot(pole, dir))
	return a + dir * c * l1 + p * math.sqrt(1 - c * c) * l1, a + dir * L
}
@(private = "file")
along :: proc(d, ahead: vec3) -> mat3 { // rest direction is down
	y := -linalg.normalize0(d)
	z := linalg.normalize0(ahead - y * linalg.dot(ahead, y))
	x := linalg.cross(y, z)
	return mat3{x.x, y.x, z.x, x.y, y.y, z.y, x.z, y.z, z.z}
}

figure_solve :: proc(s: Shape, p: Pose, root: mat4, out: ^[BONES]Bone_Mat) {
	k := s.size
	put :: proc(out: ^[BONES]Bone_Mat, root: mat4, b: Bone, pos: vec3, r: mat3, sc: vec3) {
		m := r * mat3{sc.x, 0, 0, 0, sc.y, 0, 0, 0, sc.z}
		t := pos - m * REST[b]
		q := root * mat4{m[0, 0], m[0, 1], m[0, 2], t.x, m[1, 0], m[1, 1], m[1, 2], t.y, m[2, 0], m[2, 1], m[2, 2], t.z, 0, 0, 0, 1}
		for i in 0 ..< 3 do out[int(b)][i] = {q[i, 0], q[i, 1], q[i, 2], q[i, 3]}
	}
	T, g := s.torso * k, s.girth * k
	r0 := euler(p.pelvis)
	r1 := r0 * euler(p.spine * .5)
	r2 := r1 * euler(p.spine * .5)
	spine := p.root + r0 * vec3{0, .07 * T, 0}
	chest := spine + r1 * vec3{0, .17 * T, 0}
	neck := chest + r2 * vec3{0, .26 * T, -.005 * k}
	r3 := r2 * euler(p.head * .4)
	r4 := r3 * euler(p.head * .6)
	head := neck + r3 * vec3{0, .058 * k, .006 * k}
	put(out, root, .Hips, p.root, r0, {s.hip * g, T, g}); put(out, root, .Spine, spine, r1, {(s.hip + s.shoulder) / 2 * g, T, g}); put(out, root, .Chest, chest, r2, {s.shoulder * g, T, g})
	put(out, root, .Neck, neck, r3, k); hk := s.head * k; put(out, root, .Head, head, r4, hk)
	put(out, root, .Hair, head + r4 * ((REST[.Hair] - REST[.Head]) * hk), r4 * euler({0, p.hair.x, p.hair.y}), hk)
	put(out, root, .Bag, chest + r2 * ((REST[.Bag] - REST[.Chest]) * vec3{g, T, g}), r2 * euler({0, p.bag.x, p.bag.y}), {k, k, k})
	knees: vec3
	for i in 0 ..< 2 {
		sx: f32 = i == 0 ? 1 : -1
		o := 3 * i
		a := chest + r2 * vec3{sx * AX * s.shoulder * g, .215 * T, 0}
		l1, l2 := .255 * s.arm * k, .24 * s.arm * k
		el, wr := limb(a, p.hand[i], l1, l2, p.elbow[i])
		ahead := -p.elbow[i] + vec3{0, .001, .002}
		gg := math.lerp(k, g, f32(.7))
		put(out, root, Bone(int(Bone.Arm_L) + o), a, along(el - a, ahead), {gg, s.arm * k, gg})
		fr := along(wr - el, linalg.length(linalg.cross(wr - el, ahead)) > .02 ? ahead : vec3{0, 0, 1})
		put(out, root, Bone(int(Bone.Fore_L) + o), el, fr, {gg, s.arm * k, gg})
		put(out, root, Bone(int(Bone.Hand_L) + o), wr, fr, k)
		grip := wr + fr * vec3{0, -.075 * k, .01 * k}
		put(out, root, i == 0 ? .Prop_L : .Prop_R, grip, p.upright[i] ? euler({0, .06, 0}) : fr, k)
		h := p.root + r0 * vec3{sx * HX * s.hip * g, -.03 * T, 0}
		m1, m2 := .41 * s.leg * k, .415 * s.leg * k
		fy := p.foot_yaw[i]
		fd := vec3{math.sin(fy), 0, math.cos(fy)}
		kn, an := limb(h, p.foot[i], m1, m2, fd + vec3{sx * .06, .25, 0})
		knees += (kn - h) / 2
		put(out, root, Bone(int(Bone.Thigh_L) + o), h, along(kn - h, fd + vec3{0, .3, 0}), {g, s.leg * k, g})
		put(out, root, Bone(int(Bone.Shin_L) + o), kn, along(an - kn, fd + vec3{0, .3, 0}), {gg, s.leg * k, gg})
		put(out, root, Bone(int(Bone.Foot_L) + o), an, euler({fy, p.foot_pitch[i], 0}), k)
	}	r5 := r0 * euler({0, math.lerp(p.hem.x, -math.atan2(knees.z, -knees.y) - p.pelvis.y, p.sit), p.hem.y})
	sc := vec3{s.hip * g, k * s.leg, g}
	put(out, root, .Hem, p.root, r5, sc)
	put(out, root, .Hem_Low, p.root + r5 * ((REST[.Hem_Low] - REST[.Hem]) * sc), r0 * euler({0, p.hem.x - p.pelvis.y * p.sit, p.hem.y}) if p.sit > 0 else r5, sc)

}

// Ties the vertices made since `from` to one bone, or to two with a soft change from `a` at height y0 to `c` at y1.
// The palette slot picks the wearer's own colour at draw time; 255 keeps the pen's colour.
bind :: proc(b: ^Builder, from: int, slot: u8, a: Bone, c: Bone = .Hips, y0: f32 = 0, y1: f32 = 0) {
	for &v in b.v[from:] {
		w := y0 == y1 ? 0 : smooth(0, 1, (v.pos.y - y0) / (y1 - y0))
		v.uv = {f32(a) + 32 * f32(y0 == y1 ? a : c), w}
		v.mat.w = slot
	}
}
bind_torso :: proc(b: ^Builder, from: int, slot: u8) {
	for &v in b.v[from:] {
		y := v.pos.y
		lo := y < 1.05
		v.uv = lo ? {f32(Bone.Hips) + 32 * f32(Bone.Spine), smooth(.93, 1.05, y)} : {f32(Bone.Spine) + 32 * f32(Bone.Chest), smooth(1.05, 1.24, y)}
		v.mat.w = slot
	}
}

// ---------------------------------------------------------------- motion
Act :: enum u8 {
	None, Phone, Photo, Wave, Talk, Point, Umbrella, Strap, Ears, Stretch, Behind, Crossed, Pockets, Read, Watch, Bow, Fan, Snack, Carry, Lap, Levers, Cheer,
}
Foot :: struct { p, from: vec2, yaw, from_yaw, u: f32, swing: bool }
Actor :: struct {
	shape:         Shape,
	style:         Style,
	pos, vel:      vec2, // ground plane x, z
	yaw, y:        f32,
	want:          vec2, // wished velocity
	face:          f32,  // wished heading
	phase, go:     f32,  // gait clock; 0 standing .. 1 walking
	feet:          [2]Foot,
	hip:           vec3, hip_v: vec3,
	hand, hand_v:  [2]vec3,
	look, look_at: vec2, // yaw and pitch of the gaze: now, wished (relative to the body)
	look_v:        vec2,
	act:           [2]Act, // left and right arm
	act_t:         f32,
	reach:         [2]vec3, // goals for Strap, Levers and Point, body space
	sit:           f32, sit_want: f32, seat: f32, // seat height above the floor
	push:          vec3, // acceleration felt from outside (a moving floor), body space
	lean, lean_v:  vec2,
	hair, hair_v:  vec2,
	bag, bag_v:    vec2,
	last_v:        vec2,
	t, seed:       f32,
	blink, mouth:  f32,
	fresh:         bool, // first step after a jump: take the pose at once
}

@(private = "file")
spring :: proc(x, v: ^$T, to: T, w, z, dt: f32) { a := (to - x^) * w * w - v^ * 2 * z * w; v^ += a * dt; x^ += v^ * dt }
turn_diff :: proc(a, b: f32) -> f32 { return math.mod(b - a + math.PI * 5, math.TAU) - math.PI }
noise1 :: proc(t, seed: f32) -> f32 { return (math.sin(t * 1.0 + seed * 11) + math.sin(t * 1.93 + seed * 23) * .6 + math.sin(t * .47 + seed * 5) * .9) / 2.5 }
dir2 :: proc(a: f32) -> vec2 { return {math.sin(a), math.cos(a)} }

actor_place :: proc(a: ^Actor, pos: vec2, yaw, y: f32) {
	a.pos, a.yaw, a.face, a.y, a.vel, a.want, a.last_v = pos, yaw, yaw, y, 0, 0, 0
	a.fresh = true
}
// Moves an actor to another ground space (off a platform, on to a train) without a break in motion.
actor_rebase :: proc(a: ^Actor, pos: vec2, turn, y: f32) {
	c, s := math.cos(turn), math.sin(turn)
	r :: proc(v: vec2, c, s: f32) -> vec2 { return {v.x * c + v.y * s, -v.x * s + v.y * c} }
	for &f in a.feet { f.p = pos + r(f.p - a.pos, c, s); f.from = pos + r(f.from - a.pos, c, s); f.yaw += turn; f.from_yaw += turn }
	a.vel, a.last_v, a.want = r(a.vel, c, s), r(a.last_v, c, s), r(a.want, c, s)
	a.pos = pos
	a.yaw += turn; a.face += turn
	a.hip.y += a.y - y // the hips keep their height and settle on the new floor
	a.y = y
}

actor_step :: proc(a: ^Actor, dt_: f32) {
	dt := clamp(dt_, 0, .034)
	a.t += dt; a.act_t += dt
	S, st := a.shape, a.style
	k := S.size
	leg := (.41 + .415) * S.leg * k
	ankle := .075 * k
	full := leg + .03 * S.torso * k + ankle // hip height with straight legs
	// ---- velocity and heading with human limits
	acc := (a.want - a.vel) * 5
	if l := linalg.length(acc); l > 2.6 do acc *= 2.6 / l
	a.vel += acc * dt
	speed := linalg.length(a.vel)
	if speed < .03 && linalg.length(a.want) < .02 { a.vel = 0; speed = 0 }
	a.pos += a.vel * dt
	face := speed > .25 ? math.atan2(a.vel.x, a.vel.y) : a.face
	dy := turn_diff(a.yaw, face)
	a.yaw += clamp(dy * 5, -3.6, 3.6) * dt
	moving := speed > .10
	a.go = damp(a.go, moving ? 1 : 0, 7, dt)
	fwd, left := dir2(a.yaw), dir2(a.yaw + math.PI / 2)
	// ---- gait clock and feet
	freq := .93 * math.pow(max(speed, .25) / 1.3, .46) / math.sqrt(leg / .82) / st.stride
	duty := clamp(.64 - .10 * (speed - 1.2), .36, .68)
	wide := (.074 * S.hip * S.girth + .018) * k
	ideal :: proc(a: ^Actor, i: int, wide, k: f32, left, fwd: vec2) -> vec2 {
		sx: f32 = i == 0 ? 1 : -1
		return a.pos + left * sx * wide * (1.15 + .35 * a.style.lively * (.5 + .5 * math.sin(a.seed * 7))) + fwd * ((i == 0 ? f32(.035) : -.035) * math.sin(a.seed * 13) * k + a.sit * (.36 + .05 * math.sin(a.seed * 31 + f32(i) * 2)) * k)
	}
	if a.fresh {
		for &f, i in a.feet { f = Foot{p = ideal(a, i, wide, k, left, fwd), yaw = a.yaw}; f.from = f.p; f.from_yaw = f.yaw }
		a.sit = a.sit_want; a.look = a.look_at
	}
	if moving {
		if a.go < .15 && !a.feet[0].swing && !a.feet[1].swing { b := linalg.dot(a.feet[0].p - a.feet[1].p, a.vel); a.phase = b < 0 ? duty : duty + .5 } // hind foot first
		a.phase = math.mod(a.phase + freq * dt, 1)
		for &f, i in a.feet {
			ph := math.mod(a.phase + f32(i) * .5, 1)
			if ph > duty {
				if !f.swing { f.swing = true; f.from = f.p; f.from_yaw = f.yaw }
				f.u = (ph - duty) / (1 - duty)
				sx: f32 = i == 0 ? 1 : -1
				to := a.pos + a.vel * ((1 - ph) / freq + duty / freq * .46) + left * sx * wide * math.lerp(f32(1), .55, clamp(speed / 3, 0, 1))
				e := smooth(0, 1, f.u)
				f.p = linalg.lerp(f.from, to, e)
				f.yaw = f.from_yaw + turn_diff(f.from_yaw, a.yaw + sx * st.turnout) * e
			} else do f.swing = false
		}
	} else {
		worst, wi: f32 = 0, -1
		busy := false
		for &f, i in a.feet {
			to := ideal(a, i, wide, k, left, fwd)
			sx: f32 = i == 0 ? 1 : -1
			ty := a.yaw + sx * (st.turnout + .12)
			if f.swing {
				f.u += dt / .34
				e := smooth(0, 1, f.u)
				f.p = linalg.lerp(f.from, to, e); f.yaw = f.from_yaw + turn_diff(f.from_yaw, ty) * e
				if f.u >= 1 { f.swing = false; f.u = 0 } else do busy = true
			} else { err := linalg.length(f.p - to) / k + abs(turn_diff(f.yaw, ty)) * .22; if err > worst { worst = err; wi = f32(i) } }
		}
		if !busy && worst > .11 { f := &a.feet[int(wi)]; f.swing = true; f.u = 0; f.from = f.p; f.from_yaw = f.yaw }
	}
	for &f in a.feet do if linalg.length(f.p - a.pos) > 1.3 * k { f.p = a.pos; f.swing = false }
	// ---- hips: carried as high as the planted legs allow, over the standing foot
	to_body :: proc(d: vec2, left, fwd: vec2) -> vec2 { return {linalg.dot(d, left), linalg.dot(d, fwd)} }
	c, s := math.cos(a.phase * math.TAU), math.sin(a.phase * math.TAU)
	v1 := clamp(speed / 1.35, 0, 1.6) * a.go
	h := full * .985
	for f in a.feet do if !f.swing { d := linalg.length(f.p - a.pos); lift := clamp(d - leg * .28, 0, .2) * .5; h = min(h, math.sqrt(max(full * full * .985 - max(d - lift, 0) * max(d - lift, 0), full * full * .5))) }
	h -= .012 * k * (1 - a.go) * (1 + noise1(a.t * .5, a.seed)) + clamp(speed - 1.7, 0, 1) * .05 * k
	h += abs(s) * .012 * k * st.bounce * v1
	rest := noise1(a.t * .23, a.seed) // slow shift of weight
	sway := s * .026 * k * st.sway * v1 + (1 - a.go) * clamp(rest * 2.2, -1, 1) * .040 * k * st.lively * (1 - a.sit)
	sit := a.sit
	a.sit = damp(a.sit, a.sit_want, 4.2, dt)
	seat_y := max(a.seat + .085 * k, 0)
	ease_ := smooth(0, 1, a.sit)
	goal := vec3{sway, math.lerp(h, seat_y, ease_), -math.sin(ease_ * math.PI) * .03}
	if a.fresh { a.hip = goal; a.hip_v = 0 }
	spring(&a.hip, &a.hip_v, goal, 19, .85, dt)
	// ---- balance: lean into acceleration, and against a floor that moves
	dv := (a.vel - a.last_v) / max(dt, .001); a.last_v = a.vel
	b_acc := to_body(dv, left, fwd)
	lean_to := vec2{clamp((b_acc.y * .045 + a.push.z * .075), -.22, .22), clamp((b_acc.x * .04 + a.push.x * .075), -.22, .22)}
	spring(&a.lean, &a.lean_v, lean_to, 6.5, .42, dt)
	spring(&a.hair, &a.hair_v, vec2{clamp(-b_acc.y * .06 - v1 * .10 + a.hip_v.y * .35, -.7, .5), -b_acc.x * .05 - s * .10 * v1}, 11, .22, dt)
	spring(&a.bag, &a.bag_v, vec2{clamp(-b_acc.y * .02 + a.hip_v.y * .10, -.2, .2), s * .05 * v1}, 14, .3, dt)
	// ---- gaze
	spring(&a.look, &a.look_v, linalg.clamp(a.look_at, vec2{-1.25, -.7}, vec2{1.25, .8}), 7.5, .9, dt)
	// ---- arms
	sh_y := a.hip.y + (.07 + .17 + .215) * S.torso * k
	run := clamp((speed - 1.9) / .8, 0, 1)
	reach := .495 * S.arm * k
	for i in 0 ..< 2 {
		sx: f32 = i == 0 ? 1 : -1
		ax := sx * AX * S.shoulder * S.girth * k
		sh := vec3{ax + a.hip.x, sh_y, a.hip.z + a.lean.x * .3}
		q := -sx * c * (.42 * v1 + .25 * run) * st.arms + .06 // left arm goes back as the left foot leads
		bend_ := .10 + max(q, 0) * .35 + run * .95
		w := sh + vec3{sx * (.045 + .02 * st.sway) * k, -math.cos(q) * reach * (1 - bend_ * .16), math.sin(q) * reach + bend_ * .13 * k}
		if a.sit > .5 && a.act[i] == .None do w = {sx * .10 * k, a.hip.y + .10 * k, .24 * k}
		t := a.act_t
		n0, n1, n2 := noise1(a.t * 2.6, a.seed + f32(i)), noise1(a.t * 3.1, a.seed + 3 + f32(i)), noise1(a.t * 2.2, a.seed + 7 + f32(i))
		C :: proc(x, y, z, k: f32, sh: vec3, hx: f32) -> vec3 { return {hx + x * k, sh.y + y * k, sh.z + z * k} } // from the middle of the chest
		switch a.act[i] {
		case .None:
		case .Phone: w = C(sx * .045, -.16 + a.sit * -.03, .27, k, sh, a.hip.x)
		case .Photo: w = C(sx * .060, .075 + .01 * n0, .36, k, sh, a.hip.x)
		case .Wave: w = sh + vec3{sx * (.16 + .13 * math.sin(a.t * (9 + st.lively * 2))), .33, .14} * k
		case .Cheer: w = sh + vec3{sx * (.14 + .06 * math.sin(a.t * 11 + f32(i))), .40 + .04 * math.sin(a.t * 13), .10} * k
		case .Talk: w = C(sx * (.13 + .09 * n0), -.17 + .11 * max(n1, -.3) * st.lively, .24 + .07 * n2, k, sh, a.hip.x)
		case .Point: w = sh + linalg.normalize0(a.reach[i] - sh) * reach
		case .Umbrella: w = C(sx * .10, -.10, .20, k, sh, a.hip.x)
		case .Strap, .Levers: w = a.reach[i]
		case .Ears: w = C(sx * .125, .27, .04, k, sh, a.hip.x)
		case .Stretch: e := smooth(0, 1.2, t); w = C(sx * (.10 + .05 * e), .10 + .40 * e, .10 - .12 * e, k, sh, a.hip.x)
		case .Behind: w = C(sx * .02, -.42, -.17, k, sh, a.hip.x)
		case .Crossed: w = C(-sx * .10, -.17 - f32(i) * .03, .17, k, sh, a.hip.x)
		case .Pockets: w = sh + vec3{sx * .015, -.42 * S.arm, .06} * k
		case .Read: w = C(sx * .095, -.20, .27, k, sh, a.hip.x)
		case .Watch: w = i == 0 ? C(.02, -.10, .26, k, sh, a.hip.x) : w
		case .Bow: w = sh + vec3{0, -.45 * S.arm, .08} * k
		case .Fan: w = C(sx * (.10 + .05 * math.sin(a.t * 14)), .03, .22, k, sh, a.hip.x)
		case .Snack: e := .5 + .5 * math.sin(a.t * .9 + a.seed); e = smooth(.55, .9, e); w = linalg.lerp(C(sx * .06, -.18, .24, k, sh, a.hip.x), C(sx * .02, .17, .14, k, sh, a.hip.x), e)
		case .Carry: w = sh + vec3{sx * .05, -.475 * S.arm, .02 + .3 * math.sin(q) * .2} * k
		case .Lap: w = {sx * .07 * k + a.hip.x, a.hip.y + .13 * k, .20 * k}
		}
		if a.fresh { a.hand[i] = w; a.hand_v[i] = 0 }
		stiff: f32 = a.act[i] == .None ? 24 : a.act[i] == .Strap || a.act[i] == .Levers ? 26 : 13
		spring(&a.hand[i], &a.hand_v[i], w, stiff, .82, dt)
	}
	// ---- eyes
	b := math.mod(a.t * (.21 + .07 * math.sin(a.seed * 3)) + a.seed, 1)
	a.blink = b < .045 ? 1 - abs(b / .045 * 2 - 1) : 0
	talk := a.act[0] == .Talk || a.act[1] == .Talk
	a.mouth = damp(a.mouth, talk ? max(math.sin(a.t * 13 + a.seed) * math.sin(a.t * 3.7), 0) : a.act[1] == .Wave || a.act[1] == .Cheer ? .7 : 0, 18, dt)
	_ = sit
	a.fresh = false
}

actor_pose :: proc(a: ^Actor) -> (p: Pose) {
	k := a.shape.size
	st := a.style
	fwd, left := dir2(a.yaw), dir2(a.yaw + math.PI / 2)
	c, s := math.cos(a.phase * math.TAU), math.sin(a.phase * math.TAU)
	speed := linalg.length(a.vel)
	v1 := clamp(speed / 1.35, 0, 1.6) * a.go
	rest := clamp(noise1(a.t * .23, a.seed) * 2.2, -1, 1) * (1 - a.go) * (1 - a.sit)
	breath := math.sin(a.t * 1.5 + a.seed * 9) * .012
	bow: f32 = a.act[1] == .Bow ? math.sin(clamp(a.act_t / 2.4, 0, 1) * math.PI) * .75 : 0
	stretch: f32 = a.act[1] == .Stretch ? smooth(0, 1.2, a.act_t) : 0
	p.root = a.hip
	p.pelvis = {-c * .13 * v1 * st.sway, a.sit * -.10 + a.lean.x * .4 + bow * .5, s * .055 * v1 * st.sway + rest * .07 + a.lean.y * -.4}
	p.spine = {c * .24 * v1 * st.arms + a.look.x * .22, .02 + st.stoop + .055 * speed * a.go + breath + a.lean.x * .7 + bow + a.look.y * .12 + a.sit * (.06 + st.stoop * .3) - stretch * .22, -s * .07 * v1 * st.sway - rest * .10 - a.lean.y * .7}
	p.head = {a.look.x * .78 - p.spine.x * .2 + c * .02 * v1, a.look.y * .88 - st.stoop * .8 - .045 * speed * a.go - a.lean.x * .6 + stretch * .1, -p.spine.z * .8 + noise1(a.t * .6, a.seed + 2) * .05 * st.lively}
	for i in 0 ..< 2 {
		f := a.feet[i]
		sx: f32 = i == 0 ? 1 : -1
		d := f.p - a.pos
		ph := math.mod(a.phase + f32(i) * .5, 1)
		speed_ := linalg.length(a.vel)
		duty := clamp(.64 - .10 * (speed_ - 1.2), .36, .68)
		up, pitch: f32
		if f.swing {
			if a.go > .5 { up = math.sin(math.pow(f.u, .8) * math.PI) * (.055 + .045 * speed_) * k; pitch = math.lerp(f32(.75), -.30, smooth(0, .85, f.u)) * clamp(speed_, 0, 1.2) }
			else { up = math.sin(f.u * math.PI) * .055 * k; pitch = math.sin(f.u * math.PI) * .25 }
		} else if a.go > .3 { // roll over the ball of the foot, land on the heel
			pitch = smooth(duty * .55, duty, ph) * .75 * clamp(speed_, 0, 1.2) - smooth(.10, 0, ph) * .30 * clamp(speed_, 0, 1.2)
			up = max(math.sin(pitch), 0) * .13 * k
		}
		reach_ := max((.41 + .415) * a.shape.leg * k, .1)
		y := .075 * k + up
		dangle := a.sit * clamp((a.seat - reach_ * .48) / .10, 0, 1) // short legs swing free of the floor
		if a.sit > .4 do y = math.lerp(y, max(a.seat - .36 * a.shape.leg * k, .075 * k), dangle)
		p.foot[i] = {linalg.dot(d, left), y, linalg.dot(d, fwd) + dangle * math.sin(a.t * 3.4 * st.lively + f32(i) * 2.6) * .10}
		p.foot_pitch[i] = pitch + dangle * .25
		p.foot_yaw[i] = turn_diff(a.yaw, f.yaw)
		out: f32 = .35
		drop: f32 = -.55
		#partial switch a.act[i] {
		case .Photo: out, drop = .5, -.9
		case .Ears: out, drop = .9, -.4
		case .Wave, .Cheer, .Stretch: out, drop = .9, -.2
		case .Crossed: out, drop = .5, -.8
		case .Behind: out = .6
		}
		p.elbow[i] = {sx * out, drop, -1 + (a.act[i] == .Wave || a.act[i] == .Stretch ? f32(.8) : 0)}
		p.hand[i] = a.hand[i]
		p.upright[i] = a.act[i] == .Umbrella || a.act[i] == .Carry
	}
	p.hair, p.bag = a.hair, a.bag
	p.hem, p.sit = {a.hair.x * .25, a.hair.y * .4}, a.sit
	return
}
actor_root :: proc(a: ^Actor) -> mat4 { return translate({a.pos.x, a.y, a.pos.y}) * rot_y(a.yaw) }
