// Boxes drawn as instances: 32 bytes each instead of some 900 for the same box as a mesh. Frames, rails, sills,
// pipes and slats of the modelled facades are made of these; the vertex shader builds the box.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"

KIT_CELL :: f32(40)
KIT_DIST :: f32(150)        // past this a window frame is thinner than a pixel
KIT_SHADOW_DIST :: f32(60)
Kit_Box :: struct { pos: vec3, turn: f32, size: [2]u32, col, mat: [4]u8 } // size: half extents and spare as four half floats
Kit_Cell :: struct { lo, hi: vec3, rng: Range }
kit_cells: map[[2]i32]^[dynamic]Kit_Box

@(private = "file")
half2 :: proc(a, b: f32) -> u32 { return u32(transmute(u16)f16(a)) | u32(transmute(u16)f16(b)) << 16 }

// Adds the box lo..hi of the builder's current space and pen. The space may only be turned about the vertical;
// the face towards -z is left out, as it lies on the wall.
kit :: proc(b: ^Builder, lo, hi: vec3) {
	c, h := (lo + hi) / 2, (hi - lo) / 2
	p := b.xf * vec4{c.x, c.y, c.z, 1}
	k := [2]i32{i32(math.floor(p.x / KIT_CELL)), i32(math.floor(p.z / KIT_CELL))}
	l, ok := kit_cells[k]
	if !ok { l = new([dynamic]Kit_Box); kit_cells[k] = l }
	append(l, Kit_Box{p.xyz, math.atan2(b.xf[0, 2], b.xf[2, 2]), {half2(h.x, h.y), half2(h.z, 0)}, b.col, b.mat})
}
kit_flatten :: proc() {
	all := make([dynamic]Kit_Box)
	defer delete(all)
	for _, l in kit_cells {
		c := Kit_Cell{lo = 1e9, hi = -1e9, rng = {u32(len(all)), u32(len(l))}}
		for q in l { c.lo = linalg.min(c.lo, q.pos - 2); c.hi = linalg.max(c.hi, q.pos + 2) }
		append(&all, ..l[:])
		append(&gpu.kit_cells, c)
		delete(l^); free(l)
	}
	delete(kit_cells)
	gpu.kits = buf_make(raw_data(all), len(all) * size_of(Kit_Box), {.VERTEX})
	fmt.printfln("kit: %.2fM boxes, %d MB", f32(len(all)) / 1e6, len(all) * size_of(Kit_Box) >> 20)
}
