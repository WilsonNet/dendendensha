package forge

import "core:math"
import "core:math/linalg"
import "core:testing"

@(private = "file")
flat :: proc(m: Smap, u, v, off: f32) -> (p, n: vec3) { return {u, v, off}, {0, 0, 1} }
@(private = "file")
area :: proc(b: ^Builder) -> (a: f32) {
	for i := 0; i < len(b.i); i += 3 { p, q, r := b.v[b.i[i]].pos, b.v[b.i[i + 1]].pos, b.v[b.i[i + 2]].pos; a += linalg.length(linalg.cross(q - p, r - p)) / 2 }
	return
}

@(test)
skin_cuts_holes :: proc(t: ^testing.T) {
	b := builder_make(); defer builder_free(&b)
	skin(&b, Smap{flat, 1, 0, false}, 0, 2, {{0, 1, 1}}, {{.5, 1.5, .25, .75, .1}}, 0, .Plain, .5, 0, .05)
	want := f32(2 - (1 * .5 - (4 - math.PI) * .01))
	testing.expectf(t, abs(area(&b) - want) < .01, "area %f, want %f", area(&b), want)
}

@(test)
rig_moves_parts :: proc(t: ^testing.T) {
	r: Rig
	defer { for p in r.parts do delete(p.joints); delete(r.parts); delete(r.inputs); delete(r.names) }
	arm := rig_part(&r, "arm", {}, translate({0, 1, 0}))
	rig_joint(&r, arm, .Turn, {0, 0, 1}, "swing", {0, 1}, {0, math.PI / 2}, 200, 1)
	hand := rig_part(&r, "hand", {}, translate({1, 0, 0}), arm)
	c := Clip{{{"swing", {{0, 0, .Linear}, {1, 1, .Smooth}}}}, 1, false}
	done := false
	for i in 0 ..< 300 { done = clip_play(&r, c, f32(i) / 60); rig_step(&r, 1.0 / 60) }
	p := r.parts[hand].pose[3].xyz
	testing.expect(t, done, "clip ends")
	testing.expectf(t, linalg.length(p - vec3{0, 2, 0}) < .01, "hand at %v", p) // child follows its parent
}

@(test)
bake_darkens_inside :: proc(t: ^testing.T) {
	b := builder_make(); defer builder_free(&b)
	pen(&b, .Plain, 1)
	box(&b, {0, 1, 0}, .5); // a closed box around a small one
	n := len(b.v)
	box(&b, {0, 1, 0}, .1)
	append(&bake_list, Bake{&b, 0, len(b.v), 0, len(b.i), .04, 0})
	bake_all()
	delete(bake_list)
	testing.expectf(t, b.v[0].col.a > 150 && b.v[n].col.a < 60, "outside %d, inside %d", b.v[0].col.a, b.v[n].col.a)
}

// Someone walks, turns, stops and sits: feet on the ground must not slide, and bones must keep their length.
@(test)
feet_stay_planted :: proc(t: ^testing.T) {
	for k in 0 ..< 6 {
		a := Actor{shape = SHAPE, style = STYLE, seed = f32(k) * 3.1}
		a.shape.size = .7 + f32(k) * .08
		a.act = {Act(k * 3), Act(k * 2 + 1)}
		actor_place(&a, 0, 0, 0)
		slip, stretch, step: f32
		was := a.feet
		hip := a.hip
		for i in 0 ..< 900 {
			s := f32(i) / 60
			a.want = s < 1 ? 0 : s < 6 ? dir2(s * .4) * (.8 + f32(k) * .3) : 0
			a.sit_want = s > 10 ? 1 : 0; a.seat = .46
			actor_step(&a, 1.0 / 60)
			if i > 0 do for f, j in a.feet do if !f.swing && !was[j].swing && s < 10 do slip = max(slip, linalg.length(f.p - was[j].p))
			if i > 0 do step = max(step, linalg.length(a.hip - hip))
			was, hip = a.feet, a.hip
			m: [BONES]Bone_Mat
			figure_solve(a.shape, actor_pose(&a), actor_root(&a), &m)
			at :: proc(m: ^[BONES]Bone_Mat, b, joint: Bone) -> vec3 { r := REST[joint]; v := vec4{r.x, r.y, r.z, 1}; q := m[int(b)]; return {linalg.dot(q[0], v), linalg.dot(q[1], v), linalg.dot(q[2], v)} }
			for c in ([][2]Bone{{.Thigh_L, .Shin_L}, {.Shin_L, .Foot_L}, {.Thigh_R, .Shin_R}, {.Arm_L, .Fore_L}, {.Fore_R, .Hand_R}}) do stretch = max(stretch, linalg.length(at(&m, c[0], c[1]) - at(&m, c[1], c[1])))
		}
		testing.expectf(t, slip < .001, "figure %d: a planted foot slides %.4f m in a frame", k, slip)
		testing.expectf(t, stretch < .02, "figure %d: joints part by %.3f m", k, stretch)
		testing.expectf(t, step < .04, "figure %d: the hips jump %.3f m in a frame", k, step)
		testing.expect(t, linalg.length(a.pos) > 3, "it walked")
		testing.expect(t, a.sit > .95, "it sat down")
	}
}
