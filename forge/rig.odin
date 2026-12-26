// Animation: a tree of parts moved by named inputs. Each joint maps an input to a turn, slide or stretch,
// optionally through a spring; clips play keyframes into the same inputs.
package forge

import "core:math"
import "core:math/linalg"

Joint_Kind :: enum { Turn, Slide, Stretch }
Ease :: enum { Linear, Smooth, In, Out, Step, Back }
Joint :: struct {
	kind:            Joint_Kind,
	axis:            vec3,
	input:           int,
	from, to:        vec2, // input range mapped to output range (radians or metres), clamped
	stiff, damping:  f32,  // spring; stiff = 0 follows at once
	value, vel:      f32,
}
Part :: struct { name: string, mesh: Mesh, parent: int, rest: mat4, joints: [dynamic]Joint, tint: vec3, glow: int, pose, fit: mat4 } // glow: input shown as lamp level, -1 none; fit: size of the mesh, not inherited
Rig :: struct { parts: [dynamic]Part, inputs: [dynamic]f32, names: [dynamic]string }

rig_input :: proc(r: ^Rig, name: string) -> int {
	for n, i in r.names do if n == name do return i
	append(&r.names, name); append(&r.inputs, 0)
	return len(r.names) - 1
}
rig_set :: proc(r: ^Rig, name: string, v: f32) { r.inputs[rig_input(r, name)] = v }
rig_get :: proc(r: ^Rig, name: string) -> f32 { return r.inputs[rig_input(r, name)] }
// Adds a part; `rest` places its pivot in the parent's space.
rig_part :: proc(r: ^Rig, name: string, mesh: Mesh, rest: mat4, parent := -1, tint: vec3 = 1, glow := "", fit: mat4 = 1) -> int {
	append(&r.parts, Part{name = name, mesh = mesh, parent = parent, rest = rest, tint = tint, glow = glow == "" ? -1 : rig_input(r, glow), pose = rest, fit = fit})
	return len(r.parts) - 1
}
rig_joint :: proc(r: ^Rig, part: int, kind: Joint_Kind, axis: vec3, input: string, from, to: vec2, stiff: f32 = 0, damping: f32 = 1) {
	append(&r.parts[part].joints, Joint{kind = kind, axis = axis, input = rig_input(r, input), from = from, to = to, stiff = stiff, damping = damping, value = to.x})
}
rig_step :: proc(r: ^Rig, dt: f32) {
	for &p in r.parts {
		m := p.rest
		for &j in p.joints {
			t := clamp((r.inputs[j.input] - j.from.x) / (j.from.y - j.from.x), 0, 1)
			want := math.lerp(j.to.x, j.to.y, t)
			if j.stiff == 0 do j.value = want
			else { // stable for any frame time: small fixed steps
				n := clamp(int(dt / .004) + 1, 1, 60)
				h := dt / f32(n)
				w := math.sqrt(j.stiff)
				for _ in 0 ..< n { j.vel += ((want - j.value) * j.stiff - j.vel * 2 * w * j.damping) * h; j.value += j.vel * h }
			}
			switch j.kind {
			case .Turn: m = m * linalg.matrix4_rotate_f32(j.value, j.axis)
			case .Slide: m = m * translate(j.axis * j.value)
			case .Stretch: m = m * scale_m(vec3(1) + j.axis * (j.value - 1))
			}
		}
		p.pose = p.parent >= 0 ? r.parts[p.parent].pose * m : m // parents come first
	}
}

Key :: struct { t, v: f32, ease: Ease }
Track :: struct { input: string, keys: []Key }
Clip :: struct { tracks: []Track, length: f32, loop: bool }
ease :: proc(e: Ease, t: f32) -> f32 {
	switch e {
	case .Linear: return t
	case .Smooth: return t * t * (3 - 2 * t)
	case .In: return t * t
	case .Out: return 1 - (1 - t) * (1 - t)
	case .Step: return t < 1 ? 0 : 1
	case .Back: u := t - 1; return 1 + u * u * (2.7 * u + 1.7)
	}
	return t
}
track_at :: proc(k: []Key, t: f32) -> f32 {
	if len(k) == 0 do return 0
	if t <= k[0].t do return k[0].v
	for i in 1 ..< len(k) do if t < k[i].t do return math.lerp(k[i - 1].v, k[i].v, ease(k[i].ease, (t - k[i - 1].t) / (k[i].t - k[i - 1].t)))
	return k[len(k) - 1].v
}
clip_play :: proc(r: ^Rig, c: Clip, t: f32) -> (done: bool) {
	u := c.loop ? math.mod(t, c.length) : min(t, c.length)
	for q in c.tracks do rig_set(r, q.input, track_at(q.keys, u))
	return !c.loop && t >= c.length
}
