// Painting on a texture atlas: cells, shapes, brushed ground and typeset text, all in pixels of the current cell.
package forge

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:strings"
import tt "vendor:stb/truetype"

Atlas :: struct {
	px:           []u8, // rgba8
	aw, ah:       int,
	uv:           map[string]vec4, // u0 v0 u1 v1 by cell name
	x, y, row:    int,
	ox, oy, w, h: int, // current cell
	fonts:        [4]tt.fontinfo,
}
atlas_init :: proc(s: ^Atlas, w, h: int, fonts: ..[]u8) {
	s.aw, s.ah = w, h
	s.px = make([]u8, w * h * 4)
	for f, i in fonts do if !tt.InitFont(&s.fonts[i], raw_data(f), 0) do fmt.panicf("font %d is damaged", i)
}
atlas_uv :: proc(s: ^Atlas, key: string) -> vec4 { v, ok := s.uv[key]; if !ok do fmt.panicf("no picture named %s", key); return v }
cell :: proc(s: ^Atlas, key: string, w, h: int) {
	if s.x + w + 2 > s.aw { s.x = 0; s.y += s.row + 2; s.row = 0 }
	if s.y + h > s.ah do fmt.panicf("sign atlas full at %s", key)
	s.ox, s.oy, s.w, s.h = s.x, s.y, w, h
	s.uv[strings.clone(key)] = {(f32(s.x) + 0.7) / f32(s.aw), (f32(s.y) + 0.7) / f32(s.ah), (f32(s.x + w) - 0.7) / f32(s.aw), (f32(s.y + h) - 0.7) / f32(s.ah)}
	s.x += w + 2
	s.row = max(s.row, h)
}
blend :: proc(s: ^Atlas, x, y: int, c: vec3, a: f32) {
	if x < 0 || y < 0 || x >= s.w || y >= s.h || a <= 0 do return
	p := s.px[((s.oy + y) * s.aw + s.ox + x) * 4:]
	k := min(a, 1)
	for i in 0 ..< 3 do p[i] = u8(math.lerp(f32(p[i]), c[i] * 255, k))
	p[3] = max(p[3], u8(k * 255))
}
fill :: proc(s: ^Atlas, x0, y0, x1, y1: int, c: vec3) { for y in max(y0, 0) ..< min(y1, s.h) do for x in max(x0, 0) ..< min(x1, s.w) do blend(s, x, y, c, 1) }
disc :: proc(s: ^Atlas, cx, cy, r: f32, c: vec3, ring: f32 = 0) {
	for y in int(cy - r - 1) ..= int(cy + r + 1) do for x in int(cx - r - 1) ..= int(cx + r + 1) {
		d := math.hypot(f32(x) + 0.5 - cx, f32(y) + 0.5 - cy)
		a := clamp(r - d + 0.5, 0, 1)
		if ring > 0 do a = min(a, clamp(d - (r - ring) + 0.5, 0, 1))
		blend(s, x, y, c, a)
	}
}
stroke :: proc(s: ^Atlas, a, b: vec2, w: f32, c: vec3) {
	lo, hi := linalg.min(a, b) - w - 1, linalg.max(a, b) + w + 1
	d := b - a
	for y in int(lo.y) ..= int(hi.y) do for x in int(lo.x) ..= int(hi.x) {
		p := vec2{f32(x) + 0.5, f32(y) + 0.5}
		t := clamp(linalg.dot(p - a, d) / max(linalg.dot(d, d), 1e-5), 0, 1)
		blend(s, x, y, c, clamp(w / 2 - linalg.length(p - a - d * t) + 0.5, 0, 1))
	}
}
text_w :: proc(f: ^tt.fontinfo, str: string, size: f32) -> (w: f32) {
	k := tt.ScaleForMappingEmToPixels(f, size)
	for r in str { a, l: i32; tt.GetCodepointHMetrics(f, r, &a, &l); w += f32(a) * k }
	return
}
// Text centred on cx with its cap centre at cy; max_w squeezes long names.
text :: proc(s: ^Atlas, str: string, cx, cy, size: f32, c: vec3, max_w: f32 = 0, font := 0, left := false) {
	f := &s.fonts[font]
	size := size
	w := text_w(f, str, size)
	if max_w > 0 && w > max_w { size *= max_w / w; w = max_w }
	k := tt.ScaleForMappingEmToPixels(f, size)
	x := left ? cx : cx - w / 2
	base := cy + size * 0.36
	for r in str {
		a, l, x0, y0, x1, y1: i32
		tt.GetCodepointHMetrics(f, r, &a, &l)
		tt.GetCodepointBitmapBox(f, r, k, k, &x0, &y0, &x1, &y1)
		gw, gh := int(x1 - x0), int(y1 - y0)
		if gw > 0 && gh > 0 {
			bmp := make([]u8, gw * gh, context.temp_allocator)
			tt.MakeCodepointBitmap(f, raw_data(bmp), i32(gw), i32(gh), i32(gw), k, k, r)
			for j in 0 ..< gh do for i in 0 ..< gw do blend(s, int(x + 0.5) + int(x0) + i, int(base + 0.5) + int(y0) + j, c, f32(bmp[j * gw + i]) / 255)
		}
		x += f32(a) * k
	}
}
vtext :: proc(s: ^Atlas, str: string, cx, y0, size: f32, c: vec3) { y := y0 + size / 2; for r in str { text(s, fmt.tprintf("%r", r), cx, y, size, c); y += size * 1.08 } }

// Clear cell whose pixels already carry the ink colour, so cut-out lettering has no dark fringe.
ghost :: proc(s: ^Atlas, key: string, w, h: int, c: vec3) {
	cell(s, key, w, h)
	for y in 0 ..< h do for x in 0 ..< w { p := s.px[((s.oy + y) * s.aw + s.ox + x) * 4:]; for i in 0 ..< 3 do p[i] = u8(c[i] * 255) }
}
// Mottled ground: `grain` fine and `blotch` broad variation.
mottle :: proc(s: ^Atlas, c: vec3, grain: f32 = .012, blotch: f32 = .02, cellsize := 40) {
	for y in 0 ..< s.h do for x in 0 ..< s.w do blend(s, x, y, c * (1 - hash1((x / 2) * 7919 + (y / 2) * 104729) * grain - hash1((x / cellsize) * 31 + (y / cellsize) * 977) * blotch), 1)
}
