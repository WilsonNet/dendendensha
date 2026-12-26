// Sign atlas: every board, plate, dial and shop sign is drawn here at start-up and shared by the world shader.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:strings"
import tt "vendor:stb/truetype"

ATLAS :: 2048
FONT_SANS := #load("../assets/fonts/NotoSansJP-Bold.otf")
FONT_SERIF := #load("../assets/fonts/NotoSerifJP-Bold.otf")

Signs :: struct {
	px:            []u8,
	uv:            map[string]vec4,
	x, y, row:     int,
	sans, serif:   tt.fontinfo,
	ox, oy, w, h:  int, // current cell
}
signs: Signs
HIRA := [15]string{"ふじさわ", "いしがみ", "やなぎこうじ", "くげぬま", "しょうなんかいがんこうえん", "えのしま", "こしごえ", "かまくらこうこうまえ", "しちりがはま", "いなむらがさき", "ごくらくじ", "はせ", "ゆいがはま", "わだづか", "かまくら"}
SHOPS := [?]string{"しらす", "珈琲", "食堂", "酒", "鮮魚", "薬局", "理容", "和菓子", "そば", "寿司", "釣具", "喫茶", "干物", "書店", "写真", "青果", "米", "電器", "雑貨", "居酒屋"}

@(private = "file")
cell :: proc(key: string, w, h: int) {
	s := &signs
	if s.x + w + 2 > ATLAS { s.x = 0; s.y += s.row + 2; s.row = 0 }
	if s.y + h > ATLAS do fmt.panicf("sign atlas full at %s", key)
	s.ox, s.oy, s.w, s.h = s.x, s.y, w, h
	s.uv[strings.clone(key)] = {(f32(s.x) + 0.7) / ATLAS, (f32(s.y) + 0.7) / ATLAS, (f32(s.x + w) - 0.7) / ATLAS, (f32(s.y + h) - 0.7) / ATLAS}
	s.x += w + 2
	s.row = max(s.row, h)
}
@(private = "file")
blend :: proc(x, y: int, c: vec3, a: f32) {
	s := &signs
	if x < 0 || y < 0 || x >= s.w || y >= s.h || a <= 0 do return
	p := s.px[((s.oy + y) * ATLAS + s.ox + x) * 4:]
	k := min(a, 1)
	for i in 0 ..< 3 do p[i] = u8(math.lerp(f32(p[i]), c[i] * 255, k))
	p[3] = max(p[3], u8(k * 255))
}
@(private = "file")
fill :: proc(x0, y0, x1, y1: int, c: vec3) { for y in max(y0, 0) ..< min(y1, signs.h) do for x in max(x0, 0) ..< min(x1, signs.w) do blend(x, y, c, 1) }
@(private = "file")
disc :: proc(cx, cy, r: f32, c: vec3, ring: f32 = 0) {
	for y in int(cy - r - 1) ..= int(cy + r + 1) do for x in int(cx - r - 1) ..= int(cx + r + 1) {
		d := math.hypot(f32(x) + 0.5 - cx, f32(y) + 0.5 - cy)
		a := clamp(r - d + 0.5, 0, 1)
		if ring > 0 do a = min(a, clamp(d - (r - ring) + 0.5, 0, 1))
		blend(x, y, c, a)
	}
}
@(private = "file")
stroke :: proc(a, b: vec2, w: f32, c: vec3) {
	lo, hi := linalg.min(a, b) - w - 1, linalg.max(a, b) + w + 1
	d := b - a
	for y in int(lo.y) ..= int(hi.y) do for x in int(lo.x) ..= int(hi.x) {
		p := vec2{f32(x) + 0.5, f32(y) + 0.5}
		t := clamp(linalg.dot(p - a, d) / max(linalg.dot(d, d), 1e-5), 0, 1)
		blend(x, y, c, clamp(w / 2 - linalg.length(p - a - d * t) + 0.5, 0, 1))
	}
}
@(private = "file")
text_w :: proc(f: ^tt.fontinfo, str: string, size: f32) -> (w: f32) {
	k := tt.ScaleForMappingEmToPixels(f, size)
	for r in str { a, l: i32; tt.GetCodepointHMetrics(f, r, &a, &l); w += f32(a) * k }
	return
}
// Text centred on cx with its cap centre at cy; max_w squeezes long names.
@(private = "file")
text :: proc(str: string, cx, cy, size: f32, c: vec3, max_w: f32 = 0, serif := false, left := false) {
	f := serif ? &signs.serif : &signs.sans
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
			for j in 0 ..< gh do for i in 0 ..< gw do blend(int(x + 0.5) + int(x0) + i, int(base + 0.5) + int(y0) + j, c, f32(bmp[j * gw + i]) / 255)
		}
		x += f32(a) * k
	}
}
@(private = "file")
vtext :: proc(str: string, cx, y0, size: f32, c: vec3) { y := y0 + size / 2; for r in str { text(fmt.tprintf("%r", r), cx, y, size, c); y += size * 1.08 } }

GREEN :: vec3{0.04, 0.36, 0.22}
CREAM :: vec3{0.95, 0.89, 0.72}
INK :: vec3{0.08, 0.09, 0.09}
WHITE :: vec3{0.96, 0.96, 0.94}

signs_build :: proc() {
	s := &signs
	s.px = make([]u8, ATLAS * ATLAS * 4)
	if !tt.InitFont(&s.sans, raw_data(FONT_SANS), 0) || !tt.InitFont(&s.serif, raw_data(FONT_SERIF), 0) do fmt.panicf("bundled fonts are damaged")
	for st, i in world.stations { // station name boards
		cell(fmt.tprintf("st%d", i), 400, 180)
		fill(0, 0, 400, 180, WHITE)
		fill(0, 128, 400, 150, GREEN)
		disc(38, 38, 27, GREEN); disc(38, 38, 22, WHITE)
		text("EN", 38, 28, 17, GREEN); text(fmt.tprintf("%02d", i + 1), 38, 47, 21, GREEN)
		text(st.ja, 205, 52, 58, INK, 265)
		text(HIRA[i], 200, 100, 20, INK, 300)
		text(st.en, 200, 139, 19, WHITE, 300)
		if i > 0 { text(world.stations[i - 1].ja, 12, 165, 18, INK, 150, false, true) }
		if i < 14 { n := world.stations[i + 1].ja; text(n, 388 - min(text_w(&s.sans, n, 18), 150), 165, 18, INK, 150, false, true) }
	}
	for d in ([]string{"鎌倉", "藤沢"}) {
		cell(fmt.tprintf("dest%s", d), 200, 52); fill(0, 0, 200, 52, {0.05, 0.09, 0.20}); text(d, 100, 26, 38, WHITE)
	}
	for n in ([]string{"305", "355", "1001", "1051", "2001", "2051", "10", "60", "22", "62"}) { cell(fmt.tprintf("no%s", n), 88, 40); text(n, 44, 20, 34, {0.93, 0.80, 0.42}) }
	cell("emblem", 64, 64); disc(32, 32, 30, {0.93, 0.80, 0.42}, 4); text("江", 32, 32, 34, {0.93, 0.80, 0.42})
	for v in ([]int{15, 20, 25, 30, 35, 40, 45}) { cell(fmt.tprintf("lim%d", v), 72, 72); fill(0, 0, 72, 72, INK); fill(3, 3, 69, 69, WHITE); text(fmt.tprint(v), 36, 36, 46, INK) }
	for i in 0 ..= 20 { cell(fmt.tprintf("km%d", i), 48, 72); fill(0, 0, 48, 72, WHITE); text(fmt.tprint(i / 2), 24, i % 2 == 0 ? 36 : 22, 40, INK); if i % 2 == 1 do text("½", 24, 54, 24, INK) }
	cell("stop4", 56, 72); fill(0, 0, 56, 72, {0.95, 0.78, 0.05}); text("4", 28, 30, 46, INK); text("停", 28, 60, 18, INK)
	cell("stop2", 56, 72); fill(0, 0, 56, 72, WHITE); text("2", 28, 30, 46, INK); text("停", 28, 60, 18, INK)
	cell("whistle", 72, 72); fill(0, 0, 72, 72, WHITE); disc(36, 36, 32, {0.75, 0.1, 0.08}, 5); text("笛", 36, 36, 40, INK)
	cell("xing", 128, 128)
	for q in 0 ..< 2 { a, b := vec2{10, q == 0 ? 34 : 94}, vec2{118, q == 0 ? 94 : 34}; stroke(a, b, 26, {0.92, 0.72, 0.04}); for t in 0 ..< 4 { u := (f32(t) + 0.5) / 4; m := linalg.lerp(a, b, u); e := (b - a) * 0.06; stroke(m - e, m + e, 22, INK) } }
	cell("fumikiri", 128, 40); fill(0, 0, 128, 40, {0.95, 0.80, 0.05}); text("踏切注意", 64, 20, 28, INK)
	cell("tomare", 96, 96); for y in 0 ..< 88 do for x in 0 ..< 96 { w := (88 - f32(y)) * 0.55; if abs(f32(x) - 48) < w do blend(x, y, {0.78, 0.06, 0.08}, 1) }; text("止まれ", 48, 26, 22, WHITE)
	cell("rear", 256, 44); fill(0, 0, 256, 44, {0.72, 0.06, 0.05}); text("後方注意", 128, 22, 36, {1, 0.92, 0.85})
	cell("tunnel", 320, 64); fill(0, 0, 320, 64, {0.62, 0.60, 0.55}); fill(4, 4, 316, 60, {0.45, 0.43, 0.40}); text("極楽洞", 160, 32, 46, {0.9, 0.88, 0.82}, 0, true)
	cell("signal", 200, 40); fill(0, 0, 200, 40, WHITE); text("峰ヶ原信号場", 100, 20, 28, INK, 190)
	for n, i in SHOPS { // hanging shop signs
		cell(fmt.tprintf("shop%d", i), 56, 176)
		h := hash1(i * 7 + 3)
		bg := h < 0.25 ? WHITE : h < 0.45 ? vec3{0.62, 0.10, 0.08} : h < 0.62 ? vec3{0.08, 0.20, 0.42} : h < 0.8 ? vec3{0.10, 0.34, 0.24} : vec3{0.88, 0.66, 0.16}
		fill(0, 0, 56, 176, bg); fill(3, 3, 53, 173, bg * 1.08)
		cnt := f32(strings.rune_count(n)); z := min(46, 160 / (cnt * 1.08))
		vtext(n, 28, (176 - z * 1.08 * cnt) / 2, z, h < 0.25 || h >= 0.8 ? INK : WHITE)
	}
	cell("vend", 96, 176); fill(0, 0, 96, 176, {0.80, 0.09, 0.08}); fill(7, 14, 89, 104, {0.93, 0.95, 0.97})
	for r in 0 ..< 3 do for c in 0 ..< 7 { hh := hash1(r * 7 + c + 90); fill(11 + c * 11, 22 + r * 28, 19 + c * 11, 42 + r * 28, {hh, 0.35 + 0.5 * hash1(c + r * 3), 1 - hh * 0.8}) }
	fill(14, 142, 82, 164, {0.12, 0.12, 0.13}); fill(66, 112, 86, 132, {0.2, 0.2, 0.22})
	cell("poster", 88, 120); fill(0, 0, 88, 120, {0.55, 0.78, 0.86}); disc(62, 30, 13, {0.98, 0.55, 0.30}); fill(0, 66, 88, 120, {0.10, 0.36, 0.52}); fill(16, 58, 72, 78, GREEN); fill(16, 52, 72, 62, CREAM); text("湘南", 44, 98, 26, WHITE)
	cell("table", 120, 88); fill(0, 0, 120, 88, WHITE); fill(0, 0, 120, 16, GREEN); text("時刻表", 60, 8, 13, WHITE); for r in 0 ..< 8 do for c in 0 ..< 10 do if c < 1 || hash1(r * 13 + c) > 0.25 do fill(6 + c * 11, 21 + r * 8, 13 + c * 11, 25 + r * 8, c == 0 ? GREEN : INK)
	cell("out", 128, 44); fill(0, 0, 128, 44, {0.95, 0.80, 0.05}); text("出口 →", 64, 22, 28, INK)
	// speedometer: 0..60 km/h over 240 degrees, pressure gauge 0..1000 kPa, ammeter
	dial :: proc(key: string, maxv, big, small: int, unit: string, red: f32) {
		cell(key, 256, 256)
		disc(128, 128, 126, {0.10, 0.10, 0.10}); disc(128, 128, 118, {0.93, 0.92, 0.86})
		for v := 0; v <= maxv; v += small {
			a := (-210 + 240 * f32(v) / f32(maxv)) * math.RAD_PER_DEG
			d := vec2{math.cos(a), math.sin(a)}
			b := v % big == 0
			c := f32(v) > red ? vec3{0.75, 0.05, 0.04} : INK
			stroke(128 + d * (b ? 90 : 98), 128 + d * 111, b ? 5 : 2.5, c)
			if b do text(fmt.tprint(v), 128 + d.x * 70, 128 + d.y * 70, 26, c)
		}
		text(unit, 128, 182, 20, INK)
	}
	dial("speedo", 60, 10, 2, "km/h", 45)
	dial("press", 1000, 200, 50, "kPa", 820)
	dial("amp", 600, 100, 20, "A", 480)
	cell("ats", 160, 72); fill(0, 0, 160, 72, {0.12, 0.13, 0.13}); for t, i in ([]string{"ATS", "戸閉", "非常", "空転"}) { fill(6 + (i % 2) * 77, 6 + (i / 2) * 32, 77 + (i % 2) * 77, 34 + (i / 2) * 32, i == 2 ? vec3{0.5, 0.1, 0.08} : vec3{0.32, 0.30, 0.18}); text(t, f32(41 + (i % 2) * 77), f32(20 + (i / 2) * 32), 18, WHITE) }
}
sign_uv :: proc(key: string) -> vec4 { v, ok := signs.uv[key]; if !ok do fmt.panicf("no sign %s", key); return v }

// Double-sided board; `face` is the outward normal of its front.
sign_board :: proc(b: ^Builder, key: string, c, face: vec3, w, h: f32, lit: f32 = 0.35, both := true) {
	pen(b, .Sign, 1, lit)
	r := linalg.normalize(linalg.cross(vec3{0, 1, 0}, face)) * (w / 2)
	panel(b, c + face * 0.02, r, {0, h / 2, 0}, sign_uv(key))
	if both do panel(b, c - face * 0.02, -r, {0, h / 2, 0}, sign_uv(key))
}
