// Who works the doors. On the Enoden a conductor rides in the rear cab of every train and does it: the departure
// bell rings, the conductor watches the platform and closes, the driver's door lamp lights, the conductor's buzzer
// sounds, and only then does the driver go. See docs/doors.md. Working them yourself is an option on the title screen.
package enoden

import "core:fmt"

Cue :: enum { Riding, Open, Bell, Closing, Check, Cleared }
Door_Way :: struct { inside, coming: int } // people in a doorway, and on their way to one
doorway: [6]Door_Way // per train, counted by the crowd; empty in tests without one

BELL_TIME :: f32(4)
LAST_ON :: f32(10) // after this much bell nobody else steps aboard
BELL_LEAD :: 11 // seconds before departure at which the bell starts

own_doors :: proc() -> bool { return app.own_doors && !lesson.on && !autopilot }

@(private = "file")
cue_set :: proc(t: ^Train, c: Cue) { t.cue = c; t.cue_t = 0 }

@(private = "file")
doors_open :: proc(t: ^Train) {
	t.side = t.dir > 0 ? stops[t.next].side_down : stops[t.next].side_up
	t.door_cmd = true
	t.reopened, t.caught = 0, false
	cue_set(t, .Open)
}

// The conductor. `berthed`: stopped at the mark; `clear`: the signal ahead allows leaving.
conductor_step :: proc(t: ^Train, id: int, berthed, last, clear: bool, dt: f32) {
	t.cue_t += dt
	_, dep := sched(t, t.next)
	w := doorway[id]
	#partial switch t.cue {
	case .Riding: // looks for the stop mark, then opens; the driver keeps the brake on
		t.dwell = berthed && t.doors < .02 && t.bc > 40 ? t.dwell + dt : 0
		if t.dwell > .8 do doors_open(t)
	case .Open:
		t.dwell += dt
		due := clock >= dep - BELL_LEAD && t.dwell > (clock > dep ? 5 : 10) // a late train waits only for its passengers
		if lesson.on && t.player do due = lesson.step >= .Doors && t.dwell > 8
		if due && clear && !last do cue_set(t, .Bell)
	case .Bell: // nobody in a doorway; those still coming get a few seconds more
		t.dwell += dt
		if t.cue_t > (clock > dep ? BELL_TIME / 2 : BELL_TIME) && w.inside == 0 && (w.coming == 0 || t.cue_t > LAST_ON) || t.cue_t > 40 { t.door_cmd = false; cue_set(t, .Closing) }
	case .Closing:
		// now and then a strap or a bag is caught, and the doors open once more
		if crowd_on && !t.caught && t.doors < .15 && hash1(t.next * 31 + id * 7 + int(t.t0 / 60)) < .06 { t.caught = true; doors_again(t); break }
		if w.inside > 0 && t.doors > .15 && t.reopened < 3 { doors_again(t); break }
		if t.doors < .02 do cue_set(t, .Check)
	case .Check: // side lamps out, platform clear
		if t.cue_t > 1.4 && (clock >= dep - 2 || lesson.on && t.player) do cue_set(t, .Cleared)
	}
}
@(private = "file")
doors_again :: proc(t: ^Train) { t.reopened += 1; t.door_cmd = true; cue_set(t, .Bell); t.cue_t = LAST_ON - 1.5 }

// The driver alone. The cue only follows what the doors do.
own_doors_step :: proc(t: ^Train, id: int, dt: f32) {
	t.cue_t += dt
	if t.door_cmd do t.dwell += dt
	if t.cue == .Closing && t.doors > .15 && t.doors < .9 && doorway[id].inside > 0 {
		t.door_cmd = true
		duty.faults += 1
		say("Someone was in the doorway: doors opened again", 4)
	}
	c: Cue = t.door_cmd ? .Open : t.doors > .02 ? .Closing : duty.served == t.next ? .Cleared : .Riding
	if c != t.cue do cue_set(t, c)
}

door_toggle :: proc() {
	t := player
	if !own_doors() { say(t.door_cmd ? "The conductor closes the doors. Wait for the lamp and the buzzer" : "The conductor works the doors", 3); return }
	if t.v > .05 { say("Doors are locked while moving", 2); return }
	if t.door_cmd {
		_, dep := sched(t, t.next)
		if clock < dep - 12 && !duty.finished { say("Wait for departure time (hold T to pass time)", 3); return }
		t.door_cmd = false
		return
	}
	target := stop_target(t, t.next)
	if abs(t.s - target) > 3.6 {
		say((target - t.s) * t.dir > 0 ? "Short of the stop marker" : "Past the stop marker", 3)
		return
	}
	doors_open(t)
}

// What the driver should be waiting for while standing at a platform.
door_hint :: proc(t: ^Train) -> string {
	_, dep := sched(t, t.next)
	left := int(dep - clock)
	w := doorway[0]
	switch t.cue {
	case .Riding: return "Keep the brake on"
	case .Open:
		if t.going < 0 && left < BELL_LEAD do return "Waiting for the signal"
		if left > 12 || !own_doors() do return left > 0 ? fmt.tprintf("Boarding, %d s left", left) : "Boarding"
		n := w.inside + w.coming
		return n > 0 ? fmt.tprintf("%d still boarding", n) : "Clear: D closes doors"
	case .Bell: return "Departure bell"
	case .Closing: return "Doors closing"
	case .Check: return "Wait for the buzzer"
	case .Cleared: return t.going < 0 ? "Wait for green" : clock < dep ? fmt.tprintf("Leave in %d s", left + 1) : "Release brake"
	}
	return ""
}
