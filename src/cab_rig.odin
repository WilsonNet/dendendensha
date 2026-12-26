// The driver's moving controls, built as a forge rig: inputs are plain numbers, joints and springs do the rest.
package enoden

import "../forge"
import "core:math"

cab_rig: forge.Rig

LAMP_TINT := [6]vec3{{1, .62, .12}, {.25, 1, .35}, {1, .10, .05}, {1, .55, .08}, {1, .10, .05}, {.95, .95, .85}}

cab_rig_build :: proc() {
	r := &cab_rig
	M := &models
	HAND :: vec3{0, 1, 0}
	FACE :: vec3{0, 0, 1} // out of the instrument panel, towards the driver
	lever := forge.rig_part(r, "controller", M.lever, translate(MC_POS))
	forge.rig_joint(r, lever, .Turn, HAND, "notch", {0, 5}, {.5, .5 - 5 * .36}, 700, .75)
	brake := forge.rig_part(r, "brake valve", M.brake, translate(BV_POS))
	forge.rig_joint(r, brake, .Turn, HAND, "brake", {0, 8}, {.9, .9 - 8 * .27}, 500, .8)

	panel := forge.rig_part(r, "panel", {}, panel_mat())
	SWEEP :: 120 * math.RAD_PER_DEG
	needle :: proc(r: ^forge.Rig, panel: int, input: string, dial: int, tint: vec3, lift, size, stiff, damping: f32) {
		d := DIALS[dial]
		p := forge.rig_part(r, input, models.needle, translate({d.x, d.y, .012 + lift}), panel, tint, "", scale_m(vec3{d.z * size, d.z * size, d.z * .6}))
		forge.rig_joint(r, p, .Turn, {0, 0, 1}, input, {0, 1}, {SWEEP, -SWEEP}, stiff, damping)
	}
	INK :: vec3{.08, .08, .08}
	needle(r, panel, "speed", 0, INK, 0, 1, 160, .55)
	needle(r, panel, "reservoir", 1, INK, 0, 1, 90, .6)
	needle(r, panel, "cylinder", 1, {.85, .10, .06}, .004, .92, 90, .6)
	needle(r, panel, "amps", 2, INK, 0, 1, 220, .45)
	needle(r, panel, "volts", 3, INK, 0, 1, 60, .5)
	for name, i in ([]string{"lamp doors", "lamp ats", "lamp emergency", "lamp slip", "lamp over", "lamp spare"}) {
		forge.rig_part(r, name, M.pilot, translate(LAMP_POS(i)), panel, LAMP_TINT[i], name)
	}
	w := WATCH_POS + {0, 0, .008}
	hour := forge.rig_part(r, "hour hand", M.needle, translate(w), panel, INK, "", scale_m(vec3{.034, .024, .010}))
	forge.rig_joint(r, hour, .Turn, FACE, "hour", {0, 12}, {0, -math.TAU})
	minute := forge.rig_part(r, "minute hand", M.needle, translate(w + {0, 0, .001}), panel, INK, "", scale_m(vec3{.026, .037, .010}))
	forge.rig_joint(r, minute, .Turn, FACE, "minute", {0, 60}, {0, -math.TAU})
	second := forge.rig_part(r, "second hand", M.needle, translate(w + {0, -.0197, 0}), panel, {.6, .08, .05}, "", scale_m(vec3{.010, .0095, .006}))
	forge.rig_joint(r, second, .Turn, FACE, "second", {0, 60}, {0, -math.TAU})
}

cab_rig_step :: proc(t: ^Train, dt: f32) {
	r := &cab_rig
	set := forge.rig_set
	set(r, "notch", t.doors > .5 ? 0 : f32(t.notch))
	set(r, "brake", f32(t.brake))
	shake := math.sin(env.time * 41) * math.sin(env.time * 13.7) * min(t.v / 10, 1)
	set(r, "speed", t.v * 3.6 / 60 + shake * .004)
	set(r, "cylinder", t.bc / 1000)
	set(r, "reservoir", t.mr / 1000)
	set(r, "amps", t.amps / 600 + shake * (t.amps > 20 ? .006 : 0))
	set(r, "volts", (600 - t.amps * .09) / 800 + shake * .004)
	flash: f32 = math.mod(env.time, .6) < .35 ? 1 : 0
	set(r, "lamp doors", t.doors < .02 ? 1 : 0)
	set(r, "lamp ats", t.ats ? flash : 1)
	set(r, "lamp emergency", t.emg || t.brake == BRAKES ? 1 : 0)
	set(r, "lamp slip", t.slip > .3 ? flash : 0)
	set(r, "lamp over", t.v > limit_at(t) + .6 ? flash : 0)
	s := f32(math.mod(clock, 43200))
	set(r, "hour", s / 3600); set(r, "minute", math.mod(s / 60, 60)); set(r, "second", math.floor(math.mod(s, 60)))
	forge.rig_step(r, dt)
}

cab_rig_draw :: proc(m: mat4, lamp: f32, cast_shadow: bool) {
	for p in cab_rig.parts {
		if p.mesh.solid.count == 0 do continue
		push_draw(p.mesh, m * p.pose * p.fit, p.tint, {p.glow >= 0 ? cab_rig.inputs[p.glow] : 0, lamp, 0, 0}, cast_shadow)
	}
}
