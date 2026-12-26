// Sign atlas: every board, plate, dial and shop sign is drawn here at start-up and shared by the world shader.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:strings"
import "../forge"

ATLAS :: 4096
ATLAS_H :: 2048
FONT_SANS := #load("../assets/fonts/NotoSansJP-Bold.otf")
FONT_SERIF := #load("../assets/fonts/NotoSerifJP-Bold.otf")

signs: forge.Atlas
HIRA := [15]string{"ふじさわ", "いしがみ", "やなぎこうじ", "くげぬま", "しょうなんかいがんこうえん", "えのしま", "こしごえ", "かまくらこうこうまえ", "しちりがはま", "いなむらがさき", "ごくらくじ", "はせ", "ゆいがはま", "わだづか", "かまくら"}
SHOPS := [?]string{"しらす", "珈琲", "食堂", "酒", "鮮魚", "薬局", "理容", "和菓子", "そば", "寿司", "釣具", "喫茶", "干物", "書店", "写真", "青果", "米", "電器", "雑貨", "居酒屋"}

@(private = "file") cell :: proc(key: string, w, h: int) { forge.cell(&signs, key, w, h) }
@(private = "file") ghost :: proc(key: string, w, h: int, c: vec3) { forge.ghost(&signs, key, w, h, c) }
@(private = "file") blend :: proc(x, y: int, c: vec3, a: f32) { forge.blend(&signs, x, y, c, a) }
@(private = "file") fill :: proc(x0, y0, x1, y1: int, c: vec3) { forge.fill(&signs, x0, y0, x1, y1, c) }
@(private = "file") disc :: proc(cx, cy, r: f32, c: vec3, ring: f32 = 0) { forge.disc(&signs, cx, cy, r, c, ring) }
@(private = "file") stroke :: proc(a, b: vec2, w: f32, c: vec3) { forge.stroke(&signs, a, b, w, c) }
@(private = "file") text :: proc(str: string, cx, cy, size: f32, c: vec3, max_w: f32 = 0, serif := false, left := false) { forge.text(&signs, str, cx, cy, size, c, max_w, serif ? 1 : 0, left) }
@(private = "file") vtext :: proc(str: string, cx, y0, size: f32, c: vec3) { forge.vtext(&signs, str, cx, y0, size, c) }
@(private = "file") text_w :: proc(n: string, size: f32) -> f32 { return forge.text_w(&signs.fonts[0], n, size) }

GREEN :: vec3{0.04, 0.36, 0.22}
CREAM :: vec3{0.95, 0.89, 0.72}
INK :: vec3{0.08, 0.09, 0.09}
WHITE :: vec3{0.96, 0.96, 0.94}

signs_build :: proc() {
	forge.atlas_init(&signs, ATLAS, ATLAS_H, FONT_SANS, FONT_SERIF)
	vehicle_signs()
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
		if i < 14 { n := world.stations[i + 1].ja; text(n, 388 - min(text_w(n, 18), 150), 165, 18, INK, 150, false, true) }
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
	train_signs()
}

LAMPS := [6]string{"戸閉", "ATS", "非常", "空転", "過速", "予備灯"}
SWITCHES := [6]string{"前灯", "尾灯", "室内灯", "計器灯", "ワイパ", "扇風機"}
@(private = "file")
train_signs :: proc() {
	IVORY :: vec3{.925, .905, .835}
	BLK :: vec3{.055, .055, .055}
	RED :: vec3{.72, .07, .05}
	// printed instrument faces, 240 degree sweep
	dial :: proc(key: string, n: int, maxv, big, small: int, unit, name, serial: string, red: f32, div := 1) {
		N := f32(n)
		c, k := N / 2, N / 512
		cell(key, n, n)
		for y in 0 ..< n do for x in 0 ..< n { // aged card: warmer towards the rim, faint mottling
			d := math.hypot(f32(x) - c, f32(y) - c) / c
			if d > 1 do continue
			m := hash1((x / 3) * 7919 + (y / 3) * 104729) * .012 + hash1((x / 40) * 31 + (y / 40) * 977) * .010
			blend(x, y, IVORY * (1 - .10 * d * d * d - m) * vec3{1, 1 - .015 * d, 1 - .05 * d}, 1)
		}
		disc(c, c, 236 * k, BLK, 2.2 * k)
		arc_from := red
		for v := 0; v <= maxv; v += small {
			a := (-210 + 240 * f32(v) / f32(maxv)) * math.RAD_PER_DEG
			d := vec2{math.cos(a), math.sin(a)}
			b := v % big == 0
			h := !b && v % (big / 2) == 0
			ink := BLK
			stroke(c + d * (b ? 188 : h ? 200 : 210) * k, c + d * 235 * k, (b ? 7 : h ? 4 : 2.4) * k, ink)
			if b do text(fmt.tprint(v / div), c + d.x * 152 * k, c + d.y * 152 * k, (v / div >= 1000 ? 42 : 52) * k, ink)
		}
		if arc_from > 0 do for i in 0 ..< 60 { a0 := (-210 + 240 * math.lerp(arc_from / f32(maxv), 1, f32(i) / 60)) * math.RAD_PER_DEG; a1 := (-210 + 240 * math.lerp(arc_from / f32(maxv), 1, f32(i + 1) / 60)) * math.RAD_PER_DEG; stroke(c + vec2{math.cos(a0), math.sin(a0)} * 226 * k, c + vec2{math.cos(a1), math.sin(a1)} * 226 * k, 9 * k, RED) }
		text(unit, c, c + 96 * k, 40 * k, BLK)
		text(name, c, c - 74 * k, 25 * k, BLK, 190 * k)
		text(serial, c, c + 190 * k, 15 * k, {.25, .25, .24})
	}
	dial("speedo", 512, 60, 10, 1, "km/h", "速度計", "No. 30517  昭和35年", 45)
	dial("press", 400, 1000, 200, 20, "kPa", "圧力計", "赤 制動筒  黒 元空気溜", 0)
	dial("amp", 320, 600, 100, 20, "A", "電流計", "No. 1184", 480)
	dial("volt", 320, 800, 200, 20, "V", "架線電圧", "No. 1187", 0)
	{ // pocket watch
		cell("watch", 256, 256); disc(128, 128, 127, {.95, .945, .92}); disc(128, 128, 120, BLK, 1.4)
		for i in 0 ..< 60 { a := f32(i) * 6 * math.RAD_PER_DEG; d := vec2{math.sin(a), -math.cos(a)}; stroke(128 + d * (i % 5 == 0 ? 106 : 113), 128 + d * 119, i % 5 == 0 ? 4 : 1.6, BLK) }
		for i in 1 ..= 12 { a := f32(i) * 30 * math.RAD_PER_DEG; if i != 6 do text(fmt.tprint(i), 128 + math.sin(a) * 88, 128 - math.cos(a) * 88, 33, BLK) }
		disc(128, 186, 30, BLK, 1.4); for i in 0 ..< 12 { a := f32(i) * 30 * math.RAD_PER_DEG; d := vec2{math.sin(a), -math.cos(a)}; stroke({128, 186} + d * 25, {128, 186} + d * 29, 1.6, BLK) }
		text("鉄道時計", 128, 82, 13, BLK)
	}
	for t, i in LAMPS { cell(fmt.tprintf("lamp%d", i), 104, 32); fill(0, 0, 104, 32, {.93, .92, .88}); fill(2, 2, 102, 30, BLK); text(t, 52, 16, 21, WHITE, 94) }
	for t, i in SWITCHES { cell(fmt.tprintf("sw%d", i), 104, 32); fill(0, 0, 104, 32, {.93, .92, .88}); fill(2, 2, 102, 30, BLK); text(t, 52, 16, 21, WHITE, 94) }
	// controller and brake valve plates: engraved brass-rimmed discs, letters stand where the handle points
	plate :: proc(key: string, lab: []string, a0, da: f32, title: string) {
		cell(key, 384, 384)
		for y in 0 ..< 384 do for x in 0 ..< 384 { d := math.hypot(f32(x) - 192, f32(y) - 192); if d < 191 { m := hash1(int(d * 1.3) * 71) * .05; blend(x, y, vec3{.60, .59, .56} * (1 - m), 1) } }
		disc(192, 192, 186, BLK, 2.5); disc(192, 192, 120, BLK, 2)
		for t, i in lab {
			a := a0 + da * f32(i)
			d := vec2{-math.sin(a), math.cos(a)} // image down is towards the driver
			text(t, 192 + d.x * 153, 192 + d.y * 153, 42, i == len(lab) - 1 && len(lab) > 7 ? RED : BLK, 62)
			stroke(192 + d * 118, 192 + d * 131, 4, BLK)
		}
		text(title, 192, 64, 24, BLK, 200)
	}
	plate("mc", {"切", "1", "2", "3", "4", "5"}, -.5, .36, "")
	plate("bv", {"緩", "1", "2", "3", "4", "5", "6", "7", "非"}, -.9, .27, "")
	{ // working timetable card
		cell("card", 300, 440); fill(0, 0, 300, 440, {.945, .935, .89}); fill(0, 0, 300, 40, {.90, .87, .76}); text("運転士時刻表", 150, 20, 24, BLK)
		for st, i in world.stations {
			y := f32(58 + i * 25)
			m := int(DOWN_ARR[i]) / 60
			text(st.ja, 14, y, 18, BLK, 128, false, true)
			text(fmt.tprintf("%02d %02d", m, int(DOWN_ARR[i]) % 60), 186, y, 18, BLK)
			text(i == 14 ? "=" : fmt.tprintf("%02d %02d", int(DOWN_DEP[i]) / 60, int(DOWN_DEP[i]) % 60), 258, y, 18, i == 5 || i == 9 || i == 11 ? RED : BLK)
			fill(8, int(y) + 12, 292, int(y) + 13, {.55, .53, .48})
		}
		for x in ([]int{146, 224}) do fill(x, 44, x + 1, 430, {.55, .53, .48})
	}
	cell("maker", 200, 84); fill(0, 0, 200, 84, {.70, .58, .30}); fill(4, 4, 196, 80, {.10, .09, .07}); text("江ノ島電鉄", 100, 26, 28, {.86, .74, .42}); text("極楽寺検車区 整備", 100, 58, 17, {.86, .74, .42})
	cell("hv", 160, 120); fill(0, 0, 160, 120, {.95, .78, .08}); fill(4, 4, 156, 116, BLK); fill(7, 7, 153, 113, {.95, .78, .08}); stroke({84, 14}, {66, 44}, 9, RED); stroke({66, 44}, {92, 42}, 7, RED); stroke({92, 42}, {74, 74}, 8, RED); text("高圧危険", 80, 95, 31, BLK)
	cell("notice", 220, 150); fill(0, 0, 220, 150, {.94, .93, .88}); fill(0, 0, 220, 34, {.10, .30, .22}); text("運転士へ", 110, 17, 22, WHITE); for r in 0 ..< 5 { w := 150 + int(hash1(r + 5) * 50); fill(14, 48 + r * 19, 14 + w, 53 + r * 19, {.35, .35, .34}) }
	cell("board305", 480, 96); fill(0, 0, 480, 96, {.86, .85, .80}); fill(5, 5, 475, 91, BLK); text("藤沢 - 鎌倉", 240, 38, 52, WHITE); text("FUJISAWA      KAMAKURA", 240, 77, 19, WHITE)
	for d in ([][3]string{{"鎌倉", "Kamakura", "k"}, {"藤沢", "Fujisawa", "f"}}) { cell(fmt.tprintf("roll%s", d[2]), 300, 110); fill(0, 0, 300, 110, {.03, .035, .05}); text(d[0], 150, 42, 62, WHITE); text(d[1], 150, 90, 24, WHITE) }
	for L in LIVERIES do for n in L.no { ghost(fmt.tprintf("big%s", n), 240, 90, {.95, .90, .72}); text(n, 120, 45, 88, {.95, .90, .72}, 230, true) }
	ghost("emblem2", 160, 160, {.86, .72, .36}); disc(80, 80, 76, {.86, .72, .36}, 7); disc(80, 80, 62, {.86, .72, .36}, 2.5); text("江", 80, 80, 82, {.86, .72, .36}, 0, true)
	ghost("stencil", 260, 60, {.90, .86, .72}); text("自重 18.5t  定員 84", 130, 17, 20, {.90, .86, .72}); text("検査  8-10  極楽寺", 130, 44, 20, {.90, .86, .72})
	ghost("cock", 120, 34, {.80, .10, .06}); text("▼ 非常コック", 60, 17, 18, {.80, .10, .06}, 116)
	cell("doorst", 110, 130); fill(0, 0, 110, 130, {.96, .82, .12}); disc(55, 44, 34, WHITE); disc(55, 44, 34, RED, 6); stroke({33, 66}, {77, 22}, 6, RED); text("手を挟まれ", 55, 92, 18, BLK); text("ないように", 55, 114, 18, BLK)
	cell("prio", 160, 110); fill(0, 0, 160, 110, {.12, .36, .66}); fill(5, 5, 155, 105, WHITE); text("優先席", 80, 32, 38, {.12, .36, .66}); for i in 0 ..< 4 { x := f32(28 + i * 35); disc(x, 66, 7, {.12, .36, .66}); stroke({x, 78}, {x, 94}, 14, {.12, .36, .66}) }
	{ // route strip above the doors
		cell("route", 900, 120); fill(0, 0, 900, 120, {.95, .945, .92}); fill(0, 0, 900, 22, {.05, .36, .22}); text("江ノ島電鉄線 路線図", 450, 11, 16, WHITE)
		stroke({40, 44}, {860, 44}, 9, {.80, .64, .28})
		for st, i in world.stations { x := 40 + f32(i) * 820 / 14; disc(x, 44, 9, {.05, .36, .22}); disc(x, 44, 6, WHITE); c := f32(strings.rune_count(st.ja)); vtext(st.ja, x, 58, min(15, 56 / (c * 1.08)), BLK) }
	}
	AD := [6][3]string{{"湘南の海", "江ノ島 夏祭り", "七月二十日"}, {"しらす丼", "朝どれ直送", "腰越漁港"}, {"鎌倉 紅葉", "寺めぐり", "長谷・極楽寺"}, {"海の見える", "駅から歩く", "鎌倉高校前"}, {"和菓子", "季節の上生", "由比ヶ浜通り"}, {"一日乗車券", "のりおりくん", "各駅で発売"}}
	for a, i in AD { // hanging advertisements
		cell(fmt.tprintf("ad%d", i), 340, 236)
		h := hash1(i * 13 + 4)
		sky := linalg.lerp(vec3{.30, .62, .80}, vec3{.95, .62, .38}, h)
		for y in 0 ..< 236 do for x in 0 ..< 340 { t := f32(y) / 236; c := linalg.lerp(sky, WHITE, t * .7); if t > .60 + .02 * math.sin(f32(x) * .05 + f32(i)) do c = linalg.lerp(vec3{.06, .34, .46}, vec3{.12, .52, .56}, f32(x) / 340); blend(x, y, c, 1) }
		disc(f32(60 + i * 40), 52, 26, {.98, .90, .72}); if i % 2 == 0 do for x in 0 ..< 200 { hh := int(34 * math.sin(f32(x) / 200 * math.PI)); fill(120 + x, 142 - hh, 121 + x, 146, {.13, .30, .20}) }
		text(a[0], 170, 88, 58, i % 2 == 0 ? WHITE : {.12, .10, .10}, 310, i % 3 == 0); text(a[1], 170, 172, 32, WHITE, 300); text(a[2], 170, 212, 22, {.98, .92, .72}, 300)
	}
	{ // ribbed resistor / louvre sheet and a vent grille, drawn as pictures for distant parts
		cell("grille", 128, 128); fill(0, 0, 128, 128, {.05, .05, .05}); for y := 0; y < 128; y += 8 do fill(0, y, 128, y + 3, {.42, .42, .41})
	}
}
sign_uv :: proc(key: string) -> vec4 { return forge.atlas_uv(&signs, key) }

// Double-sided board; `face` is the outward normal of its front.
sign_board :: proc(b: ^Builder, key: string, c, face: vec3, w, h: f32, lit: f32 = 0.35, both := true) {
	pen(b, .Sign, 1, lit)
	r := linalg.normalize(linalg.cross(vec3{0, 1, 0}, face)) * (w / 2)
	panel(b, c + face * 0.02, r, {0, h / 2, 0}, sign_uv(key))
	if both do panel(b, c - face * 0.02, -r, {0, h / 2, 0}, sign_uv(key))
}
