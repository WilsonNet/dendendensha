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
