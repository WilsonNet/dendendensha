// The wardrobe: body parts, hair, clothes and belongings modelled on forge's resting figure, and the tailor that
// makes a different person from every seed. Faces, prints, collars and buttons are drawn in shaders/world.frag.
package enoden

import "../forge"
import "core:math"

Part :: enum u8 {
	Head, Neck, Hands, Arms_Bare, Legs_Bare, Socks, Shoes, Boots, Sandals, Zori,
	Tee, Shirt, Open_Shirt, Knit, Hoodie, Coach, Jacket, Blazer, Gakuran, Uniform, Staff_Shirt, Coat, Kimono, Haori,
	Trousers, Wide, Shorts, Pleats, Long_Skirt,
	Crop, Fringe, Bob, Long, Curls, Topknot, Tail, Twins, Bun, Bald, Beard,
	Glasses, Cap, Straw, Bucket, Beanie, Staff_Cap, Mask, Scarf, Headphones,
	Backpack, Randoseru, Satchel, Tote, Kinchaku, Kanzashi,
	Phone, Camera, Book, Umbrella, Cane, Fan, Cone,
}
Parts :: bit_set[Part; u64]
SMALL :: Parts{.Glasses, .Mask, .Phone, .Camera, .Book, .Fan, .Cone, .Headphones, .Beard, .Neck, .Kanzashi} // not drawn far away
Slot :: enum u8 { Skin, Hair, Top, Bottom, Shoe, Accent, Over, Prop }
FIXED :: u8(255)
LODS :: 3
part_mesh: [LODS][Part]Mesh

Person :: struct {
	parts: Parts,
	pal:   [8]vec4, // colour and pattern
	shape: forge.Shape,
	style: forge.Style,
	kind:  Folk,
	seed:  f32,
}
Folk :: enum u8 { Office, Student, Child, Local, Visitor, Kimono, Elder, Railfan, Staff }

@(private = "file")
hair_cut :: proc(b: ^Builder, q: int, front, side, back, puff, jag, clumps: f32, curl: f32 = 0) {
	n := pick(q, 48, 22, 12)
	m := pick(q, 12, 7, 5)
	P := make([]vec3, (m + 2) * n, context.temp_allocator)
	CY :: f32(1.605)
	rx, ry, rz := .094 + puff, .118 + puff, .101 + puff
	for i in 0 ..< n {
		a := f32(i) / f32(n) * math.TAU
		w := abs(a > math.PI ? a - math.TAU : a) // 0 in front, pi behind
		e := math.lerp(math.lerp(front, side, smooth(.80, 1.12, w)), back, smooth(1.55, 2.25, w))
		c := math.cos(a * clumps + .6)
		e += jag * (1 - abs(math.sin(a * clumps * .5 + .3))) * (w < .9 ? 1 : .8)
		up := math.acos(clamp((max(e, CY) - CY) / ry, -1, 1)) * ry
		total := up + max(CY - e, 0)
		for j in 0 ..= m {
			t := f32(j) / f32(m)
			s := t * total
			y, r: f32
			if s < up || e >= CY { an := s / ry; y = CY + math.cos(an) * ry; r = math.sin(an) } else { d := s - up; y = CY - d; r = 1 - .10 * smooth(0, .12, d) + curl * smooth(.05, .25, d) }
			r *= 1 + .045 * c * smooth(.15, 1, t) * (q == 2 ? 0 : 1)
			P[j * n + i] = {math.sin(a) * rx * r, y, math.cos(a) * rz * r - .004}
		}
		k := P[m * n + i]
		P[(m + 1) * n + i] = {k.x * .90, k.y + .012, k.z * .90} // turn the edge inwards for thickness
	}
	v0 := len(b.v)
	hull(b, P, m + 2, n)
	bind(b, v0, u8(Slot.Hair), .Hair, .Head, 1.36, 1.585)
}
@(private = "file")
blob :: proc(b: ^Builder, q: int, c, r: vec3, slot: u8, bone: Bone) { v0 := len(b.v); sphere(b, c, r, pick(q, 16, 9, 6), pick(q, 11, 6, 4)); bind(b, v0, slot, bone) }
@(private = "file")
body :: proc(b: ^Builder, q: int, s: []Section, square: f32 = 2.3) { loft(b, s, pick(q, 24, 14, 8), square) }
@(private = "file")
limb :: proc(b: ^Builder, q: int, s: []Section, square: f32 = 2) { loft(b, s, pick(q, 14, 8, 5), square) }

@(private = "file")
sleeves :: proc(b: ^Builder, q: int, slot: u8, end, r0, r1: f32, back: f32 = 0) {
	for sx in ([]f32{1, -1}) {
		o := sx > 0 ? 0 : 3
		x := sx * forge.AX
		s: [12]Section
		in_ := sx * -.014
		s[0] = {{x + in_, 1.424, 0}, .004}; s[1] = {{x + in_, 1.419, 0}, r0 * .55}; s[2] = {{x + in_ * .6, 1.402, 0}, r0 * .86}
		n := 3
		for t in ([]f32{0, .16, .34, .48, .58, .72, .88, 1}) {
			y := math.lerp(f32(1.385), end, t)
			w := smooth(.35, 1, t) * back
			s[n] = {{x, y, -w * .55}, {math.lerp(r0, r1, t), math.lerp(r0, r1, t) + w}}
			n += 1
		}
		s[n] = {{x, end + .006, -back * .55}, {r1 * .75, (r1 + back) * .8}}; n += 1
		v0 := len(b.v)
		limb(b, q, s[:n])
		if end > 1.18 do bind(b, v0, slot, Bone(int(Bone.Arm_L) + o)) 
		else do bind(b, v0, slot, Bone(int(Bone.Fore_L) + o), Bone(int(Bone.Arm_L) + o), 1.085, 1.175)
	}
}
@(private = "file")
legs :: proc(b: ^Builder, q: int, slot: u8, top, end, r0, r1, r2: f32) {
	for sx in ([]f32{1, -1}) {
		o := sx > 0 ? 0 : 3
		x := sx * forge.HX
		s: [12]Section
		n := 0
		for t in ([]f32{0, .15, .35, .46, .54, .68, .85, 1}) {
			y := math.lerp(top, end, t)
			r := y > .49 ? math.lerp(r1, r0, clamp((y - .49) / .41, 0, 1)) : math.lerp(r2, r1, clamp((y - .08) / .41, 0, 1))
			calf := math.exp(-math.pow((y - .36) / .08, 2)) * .10 * r
			s[n] = {{x, y, -calf * .6}, {r, r * 1.04 + calf}}; n += 1
		}
		s[n] = {{x, end + .008, 0}, s[n - 1].r * .7}; n += 1
		v0 := len(b.v)
		limb(b, q, s[:n])
		bind(b, v0, slot, Bone(int(Bone.Shin_L) + o), Bone(int(Bone.Thigh_L) + o), .435, .545)
	}
	if top > .8 { // seat of the trousers
		v0 := len(b.v)
		k := r0 / .078
		body(b, q, {{{0, .80, 0}, {.05, .05}}, {{0, .815, 0}, {.115 * k, .078}}, {{0, .87, -.004}, {.144, .098}}, {{0, .94, -.004}, {.143, .098}}, {{0, 1.01, 0}, {.134, .094}}, {{0, 1.045, 0}, {.12, .08}}})
		bind(b, v0, slot, .Hips)
	}
}
@(private = "file")
skirt :: proc(b: ^Builder, q: int, slot: u8, end, flare, pleats: f32) {
	n := pick(q, pleats > 0 ? 72 : 32, pleats > 0 ? 36 : 16, 10)
	M :: 10
	P := make([]vec3, (M + 1) * n, context.temp_allocator)
	for j in 0 ..= M do for i in 0 ..< n {
		t := f32(j) / M
		a := f32(i) / f32(n) * math.TAU
		w := 1 + (pleats > 0 && q < 2 ? .055 * math.abs(math.sin(a * pleats / 2)) : .03 * math.sin(a * 7)) * t
		u := smooth(0, .45, t)
		P[j * n + i] = {math.cos(a) * (.151 + .010 * u + flare * t * t) * w, math.lerp(f32(1.03), end, t), math.sin(a) * (.109 + .010 * u + flare * t * t * 1.05) * w}
	}
	v0 := len(b.v)
	hull(b, P, M + 1, n)
	for &v in b.v[v0:] { // hangs from the hips, pushed along by the thighs
		side := smooth(0, .07, abs(v.pos.x))
		low := v.pos.y < .49 // at the knee both pairs of bones agree, so the cloth stays whole
		k := (low ? 1 : smooth(.95, .62, v.pos.y)) * (.35 + .5 * side) * (end < .4 ? .62 : 1)
		v.uv = {f32(low ? Bone.Hem_Low : Bone.Hem) + 32 * f32(low ? (v.pos.x > 0 ? Bone.Shin_L : Bone.Shin_R) : (v.pos.x > 0 ? Bone.Thigh_L : Bone.Thigh_R)), k}
		v.mat.w = slot
	}
}
@(private = "file")
torso :: proc(b: ^Builder, q: int, slot: u8, hem, g: f32, collar: f32 = 0, over: f32 = 1) { // over: how far the hem stands off what is beneath
	s := [?]Section{
		{{0, hem + .012, 0}, {.136 * g * over, .092 * g * over}}, {{0, hem, 0}, {.152 * g * over, .104 * g * over}}, {{0, hem + .02, 0}, {.153 * g * over, .106 * g * over}}, {{0, 1.03, 0}, {.143 * g * (1 + (over - 1) * .8), .102 * g * (1 + (over - 1) * .8)}}, {{0, 1.11, 0}, {.141 * g, .101 * g}}, {{0, 1.20, .002}, {.151 * g, .107 * g}},
		{{0, 1.29, .003}, {.163 * g, .109 * g}}, {{0, 1.35, 0}, {.176 * g, .098 * g}}, {{0, 1.392, -.003}, {.172 * g, .084 * g}}, {{0, 1.426, -.006}, {.120 * g, .068 * g}}, {{0, 1.450 + collar, -.008}, {.058 + collar * .1, .054 + collar * .1}}, {{0, 1.442, -.008}, {.046, .042}},
	}
	v0 := len(b.v)
	body(b, q, s[:])
	bind_torso(b, v0, slot)
}

people_build :: proc(b: ^Builder) {
	crowd_on = true
	SKIN, HAIR, TOP, BOT, SHOE, ACC, OVER, PROP := u8(Slot.Skin), u8(Slot.Hair), u8(Slot.Top), u8(Slot.Bottom), u8(Slot.Shoe), u8(Slot.Accent), u8(Slot.Over), u8(Slot.Prop)
	cloth :: proc(b: ^Builder, cut: u8 = 0, c: vec3 = 1) { pen(b, .Garment, c); b.mat.y = cut }
	for q in 0 ..< LODS do for part in Part {
		if q == 2 && part in SMALL do continue
		m := mesh_begin(b)
		cloth(b)
		v0 := len(b.v)
		switch part {
		case .Head:
			n, r := pick(q, 36, 16, 9), pick(q, 24, 11, 6)
			P := make([]vec3, (r + 1) * n, context.temp_allocator)
			for j in 0 ..= r do for i in 0 ..< n {
				th, a := clamp(f32(j) / f32(r), .002, .998) * math.PI, f32(i) / f32(n) * math.TAU
				d := vec3{math.sin(th) * math.sin(a), math.cos(th), math.sin(th) * math.cos(a)}
				lo := max(-d.y, 0)
				p := vec3{d.x * .0935 * (1 - .30 * lo * lo), d.y * .118, d.z * .100 * (1 - .10 * lo)}
				p.z += .010 * lo * (d.z > 0 ? 1 : .2) // jaw comes forward
				p.x *= 1 + .05 * math.exp(-math.pow((d.y + .35) / .22, 2)) // cheeks
				P[j * n + i] = p + {0, 1.605, 0}
			}
			pen(b, .Skin, 1, .5, 1); hull(b, P, r + 1, n)
			pen(b, .Skin, {1, .97, .96}, .5, 0)
			if q < 2 { sphere(b, {0, 1.574, .1005}, {.0088, .0095, .0115}, 8, 6); for sx in ([]f32{-1, 1}) do sphere(b, {sx * .093, 1.590, -.004}, {.012, .025, .017}, 8, 6) }
			bind(b, v0, SKIN, .Head)
		case .Neck: pen(b, .Skin, {.95, .92, .91}, .5, 0, false, .8); limb(b, q, {{{0, 1.40, -.006}, .052}, {{0, 1.45, -.006}, .044}, {{0, 1.53, .002}, .043}}); bind(b, v0, SKIN, .Chest, .Head, 1.42, 1.51)
		case .Hands:
			pen(b, .Skin, 1, .5)
			for sx in ([]f32{1, -1}) {
				k, x := len(b.v), sx * forge.AX
				limb(b, q, {{{x, .905, 0}, .023}, {{x, .875, .002}, {.021, .030}}, {{x, .845, .006}, {.020, .036}}, {{x, .812, .010}, {.018, .034}}, {{x, .785, .014}, {.014, .025}}, {{x, .772, .016}, .004}})
				if q == 0 { pipe(b, {{x - sx * .006, .872, .022}, {x - sx * .013, .846, .044}, {x - sx * .014, .822, .048}}, .0095, 7); sphere(b, {x - sx * .014, .820, .048}, .0096, 7, 5) }
				bind(b, k, SKIN, sx > 0 ? .Hand_L : .Hand_R)
			}
		case .Arms_Bare: pen(b, .Skin, 1, .5); sleeves(b, q, SKIN, .885, .040, .024)
		case .Legs_Bare: pen(b, .Skin, 1, .5); legs(b, q, SKIN, .90, .07, .070, .050, .034)
		case .Socks: legs(b, q, OVER, .40, .06, .06, .0535, .040)
		case .Shoes, .Boots:
			for sx in ([]f32{1, -1}) {
				k, x := len(b.v), sx * forge.HX
				P: [6 * 24]vec3
				n := pick(q, 24, 12, 8)
				R := [6][3]f32{{.03, 0, .8}, {.95, 0, 1}, {1.03, .012, 1}, {1, .035, .97}, {.72, .066, .66}, {.42, .088, .34}} // width, height, length
				for r, j in R do for i in 0 ..< n { a := f32(i) / f32(n) * math.TAU; z := math.sin(a); P[j * n + i] = {x + math.cos(a) * .046 * r[0] * (1 + .10 * z), r[1] * (1 - (j > 2 ? .28 * max(z, 0) : 0)), .034 * (j > 3 ? .35 : 1) + z * .125 * r[2]} }
				cloth(b, 0, 1); hull(b, P[:6 * n], 6, n); bind(b, k, SHOE, sx > 0 ? .Foot_L : .Foot_R)
				if q == 0 { k = len(b.v); pen(b, .Plain, {.86, .85, .82}, .7); for j in 0 ..< 3 { r: f32 = pick(j, f32(1.04), 1.09, 1.05); y: f32 = pick(j, f32(0), .008, .018); for i in 0 ..< n { a := f32(i) / f32(n) * math.TAU; z := math.sin(a); P[j * n + i] = {x + math.cos(a) * .046 * r * (1 + .10 * z), y, .034 + z * .125 * r} } }; hull(b, P[:3 * n], 3, n); bind(b, k, FIXED, sx > 0 ? .Foot_L : .Foot_R) }
				if part == .Boots { k = len(b.v); cloth(b); limb(b, q, {{{x, .06, 0}, .044}, {{x, .12, -.002}, .046}, {{x, .24, -.004}, .054}, {{x, .245, -.004}, .046}}); bind(b, k, SHOE, sx > 0 ? .Shin_L : .Shin_R) }
			}
		case .Sandals, .Zori:
			for sx in ([]f32{1, -1}) {
				k, x := len(b.v), sx * forge.HX
				h: f32 = part == .Zori ? .030 : .016
				if part == .Zori do cloth(b, 0, {.95, .95, .94}); else do pen(b, .Skin, 1, .5)
				sphere(b, {x, h + .026, .062}, {.040, .026, .092}, pick(q, 14, 8, 6), pick(q, 9, 6, 4)); sphere(b, {x, h + .036, -.040}, {.032, .036, .042}, pick(q, 12, 8, 6), pick(q, 8, 6, 4))
				bind(b, k, part == .Zori ? FIXED : SKIN, sx > 0 ? .Foot_L : .Foot_R)
				k = len(b.v); cloth(b); rbox(b, {x, h / 2, .034}, {.046, h / 2, .130}, .008)
				if q == 0 do for s2 in ([]f32{-1, 1}) do pipe(b, {{x, h + .056, .125}, {x + s2 * .030, h + .050, .080}, {x + s2 * .043, h, .035}}, .006, 6)
				bind(b, k, SHOE, sx > 0 ? .Foot_L : .Foot_R)
			}
		case .Tee: torso(b, q, TOP, .90, 1); sleeves(b, q, TOP, 1.225, .054, .060)
		case .Shirt: cloth(b, 6); torso(b, q, TOP, .90, 1.01, .018); cloth(b); sleeves(b, q, TOP, .905, .050, .033)
		case .Knit: torso(b, q, TOP, .91, 1.05, .02, 1.09); sleeves(b, q, TOP, .905, .057, .038)
		case .Hoodie:
			cloth(b, 3); torso(b, q, TOP, .88, 1.10, .01, 1.09); cloth(b); sleeves(b, q, TOP, .90, .062, .041)
			k := len(b.v); body(b, q, {{{0, 1.33, -.105}, .02}, {{0, 1.35, -.105}, {.07, .035}}, {{0, 1.42, -.075}, {.105, .055}}, {{0, 1.47, -.045}, {.095, .062}}, {{0, 1.485, -.035}, {.075, .05}}, {{0, 1.46, -.03}, {.05, .04}}}); bind(b, k, TOP, .Chest)
		case .Jacket: cloth(b, 1); torso(b, q, OVER, .86, 1.07, .008, 1.09); cloth(b); sleeves(b, q, OVER, .90, .058, .037)
		case .Open_Shirt: cloth(b, 9); torso(b, q, OVER, .865, 1.09, .014, 1.09); cloth(b); sleeves(b, q, OVER, 1.19, .062, .070)
		case .Coach: cloth(b, 7); torso(b, q, OVER, .87, 1.11, .018, 1.09); cloth(b); sleeves(b, q, OVER, .90, .062, .040)
		case .Blazer: cloth(b, 2); torso(b, q, OVER, .86, 1.06, .008, 1.09); cloth(b); sleeves(b, q, OVER, .90, .057, .037)
		case .Gakuran: cloth(b, 8); torso(b, q, OVER, .86, 1.06, .030, 1.09); cloth(b); sleeves(b, q, OVER, .90, .057, .037)
		case .Staff_Shirt: cloth(b, 10); torso(b, q, TOP, .90, 1.03, .016); cloth(b); sleeves(b, q, TOP, 1.20, .056, .062)
		case .Haori: cloth(b, 9); torso(b, q, OVER, .92, 1.12, .012, 1.09); cloth(b); sleeves(b, q, OVER, .922, .064, .044, .105); skirt(b, q, OVER, .66, .02, 0)
		case .Uniform: cloth(b, 5); torso(b, q, OVER, .87, 1.06, .008, 1.09); cloth(b); sleeves(b, q, OVER, .90, .057, .037)
		case .Coat:
			cloth(b, 1); torso(b, q, OVER, .90, 1.12, .02, 1.09); cloth(b); sleeves(b, q, OVER, .895, .064, .043); skirt(b, q, OVER, .56, .055, 0)
		case .Kimono:
			cloth(b, 4); torso(b, q, TOP, .95, 1.05, .01); cloth(b); sleeves(b, q, TOP, .93, .056, .034, .095); skirt(b, q, TOP, .13, .025, 0)
			k := len(b.v); cloth(b); body(b, q, {{{0, .985, 0}, {.13, .09}}, {{0, .99, 0}, {.157, .117}}, {{0, 1.06, 0}, {.158, .118}}, {{0, 1.135, 0}, {.160, .120}}, {{0, 1.14, 0}, {.14, .10}}}); for sx in ([]f32{-1, 1}) { sphere(b, {sx * .065, 1.10, -.140}, {.075, .050, .030}, 10, 7) }; sphere(b, {0, 1.095, -.150}, {.025, .035, .028}, 8, 6); bind_torso(b, k, ACC)
		case .Trousers: legs(b, q, BOT, .90, .085, .078, .060, .048)
		case .Wide: legs(b, q, BOT, .90, .10, .082, .082, .086)
		case .Shorts: legs(b, q, BOT, .90, .54, .088, .082, .07)
		case .Pleats: skirt(b, q, BOT, .53, .070, 24)
		case .Long_Skirt: skirt(b, q, BOT, .28, .085, 0)
		case .Crop: pen(b, .Hair, 1); hair_cut(b, q, 1.655, 1.600, 1.535, .018, .014, 17)
		case .Fringe: pen(b, .Hair, 1); hair_cut(b, q, 1.640, 1.580, 1.520, .017, .018, 11)
		case .Bob: pen(b, .Hair, 1); hair_cut(b, q, 1.643, 1.500, 1.490, .019, .006, 15, .10)
		case .Long: pen(b, .Hair, 1); hair_cut(b, q, 1.648, 1.440, 1.300, .016, .014, 13, .04)
		case .Curls: pen(b, .Hair, 1); hair_cut(b, q, 1.655, 1.560, 1.500, .026, .012, 9, .05); if q < 2 do for i in 0 ..< 26 { a := f32(i) * 2.399; y := 1 - f32(i) / 26 * 1.25; r := math.sqrt(max(1 - y * y, 0)); p := vec3{math.sin(a) * r * .112, 1.612 + y * .13, math.cos(a) * r * .118 - .008}; if p.z > .05 && p.y < 1.665 do continue; blob(b, q, p, .030, HAIR, .Head) }
		case .Topknot, .Bun: pen(b, .Hair, 1); hair_cut(b, q, 1.672, 1.600, 1.550, .012, .004, 21); blob(b, q, part == .Bun ? vec3{0, 1.625, -.128} : vec3{0, 1.752, -.035}, part == .Bun ? vec3{.050, .048, .040} : vec3{.040, .042, .040}, HAIR, .Head)
		case .Tail:
			pen(b, .Hair, 1); hair_cut(b, q, 1.650, 1.600, 1.575, .012, .012, 13)
			k := len(b.v); limb(b, q, {{{0, 1.690, -.118}, .008}, {{0, 1.680, -.128}, .024}, {{0, 1.62, -.150}, {.040, .034}}, {{0, 1.52, -.155}, {.042, .034}}, {{0, 1.42, -.142}, {.030, .024}}, {{0, 1.34, -.128}, .005}}); bind(b, k, HAIR, .Hair)
		case .Twins:
			pen(b, .Hair, 1); hair_cut(b, q, 1.645, 1.585, 1.560, .013, .014, 13)
			for sx in ([]f32{-1, 1}) { k := len(b.v); limb(b, q, {{{sx * .100, 1.640, -.04}, .008}, {{sx * .118, 1.630, -.045}, .024}, {{sx * .138, 1.57, -.045}, .034}, {{sx * .135, 1.49, -.03}, .030}, {{sx * .122, 1.41, -.015}, .005}}); bind(b, k, HAIR, .Hair); blob(b, q, {sx * .108, 1.636, -.043}, .018, ACC, .Head) }
		case .Bald: pen(b, .Hair, 1); P: [5 * 24]vec3; n := pick(q, 24, 12, 8); for j in 0 ..< 5 do for i in 0 ..< n { a := .95 + f32(i) / f32(n - 1) * (math.TAU - 1.9); u := f32(j) / 4; r: f32 = j == 0 || j == 4 ? .94 : 1.05; P[j * n + i] = {math.sin(a) * .094 * r, math.lerp(f32(1.655), 1.555, u), math.cos(a) * .101 * r} }; hull(b, P[:5 * n], 5, n); bind(b, v0, HAIR, .Head)
		case .Beard: pen(b, .Hair, 1); sphere(b, {0, 1.508, .022}, {.070, .034, .078}, 18, 10); bind(b, v0, HAIR, .Head)
		case .Glasses:
			pen(b, .Plain, {.05, .045, .05}, .2)
			for sx in ([]f32{-1, 1}) { pts: [15]vec3; for &p, i in pts { a := f32(i) / 14 * math.TAU; p = {sx * .037 + math.cos(a) * .023, 1.594 + math.sin(a) * .020, .1075 - math.abs(sx * .037 + math.cos(a) * .023) * .16} }; pipe(b, pts[:], .0021, q == 0 ? 6 : 3); rod(b, {sx * .061, 1.598, .098}, {sx * .094, 1.600, .01}, .002, 4) }
			rod(b, {-.014, 1.598, .106}, {.014, 1.598, .106}, .002, 4); bind(b, v0, FIXED, .Head)
		case .Cap, .Staff_Cap:
			staff := part == .Staff_Cap
			w: f32 = staff ? 1.20 : 1.0
			body(b, q, {{{0, 1.660, -.004}, {.100, .108}}, {{0, 1.656, -.004}, {.112, .120}}, {{0, 1.692, -.004}, {.112, .119}}, {{0, 1.730 + (staff ? .01 : 0), -.004}, {.102 * w, .108 * w}}, {{0, 1.752, -.004}, {.070 * w, .075 * w}}, {{0, 1.760, -.004}, .004}}, 2); bind(b, v0, ACC, .Head)
			k := len(b.v); P: [3 * 24]vec3; n := pick(q, 24, 12, 8)
			for j in 0 ..< 3 do for i in 0 ..< n { a := f32(i) / f32(n) * math.TAU; r: f32 = j == 1 ? 1 : .3; f := max(math.cos(a), 0); P[j * n + i] = {math.sin(a) * .098 * r, 1.667 - f * .010 * r + (j == 2 ? .004 : 0), .055 + (math.cos(a) > 0 ? math.cos(a) * (staff ? .085 : .115) : math.cos(a) * .03) * r} }
			if staff { pen(b, .Plain, {.03, .03, .035}, .12) }; hull(b, P[:3 * n], 3, n); bind(b, k, staff ? FIXED : ACC, .Head)
			if staff { k = len(b.v); pen(b, .Brushed, {.86, .66, .26}, .2); body(b, q, {{{0, 1.668, -.004}, {.1135, .1215}}, {{0, 1.678, -.004}, {.1135, .1215}}}, 2); sphere(b, {0, 1.712, .119}, {.014, .016, .006}, 8, 6); bind(b, k, FIXED, .Head) }
		case .Straw, .Bucket:
			s := part == .Straw
			br: f32 = s ? .185 : .150
			slot := s ? FIXED : ACC
			if s { cloth(b, 0, {.80, .68, .44}); b.mat.z = 6 }
			body(b, q, {{{0, 1.655 - (s ? .008 : .035), -.004}, {br, br * 1.05}}, {{0, 1.660 - (s ? .008 : .035), -.004}, {br, br * 1.05}}, {{0, 1.668, -.004}, {.113, .121}}, {{0, 1.72, -.004}, {.106, .113}}, {{0, 1.765, -.004}, {.092, .098}}, {{0, 1.775, -.004}, {.075, .08}}, {{0, 1.776, -.004}, .003}}, 2); bind(b, v0, slot, .Head)
			k := len(b.v); cloth(b, 0, s ? vec3{.30, .12, .12} : vec3{.8, .8, .8}); body(b, q, {{{0, 1.672, -.004}, {.1145, .1225}}, {{0, 1.70, -.004}, {.111, .1185}}}, 2); bind(b, k, s ? FIXED : ACC, .Head)
			k = len(b.v); cloth(b, 0, s ? vec3{.55, .45, .30} : .6); body(b, q, {{{0, 1.654 - (s ? .008 : .035), -.004}, {br * .99, br * 1.04}}, {{0, 1.664, -.004}, {.10, .108}}}, 2); bind(b, k, slot, .Head)
		case .Beanie: body(b, q, {{{0, 1.645, -.004}, {.104, .112}}, {{0, 1.645, -.004}, {.118, .126}}, {{0, 1.682, -.004}, {.118, .126}}, {{0, 1.690, -.004}, {.110, .118}}, {{0, 1.73, -.006}, {.100, .108}}, {{0, 1.765, -.010}, {.060, .065}}, {{0, 1.778, -.012}, .003}}, 2); sphere(b, {0, 1.795, -.012}, .030, 10, 7); bind(b, v0, ACC, .Head)
		case .Mask: cloth(b, 0, {.93, .95, .97}); P: [5 * 24]vec3; n := q == 0 ? 24 : 12; for j in 0 ..< 5 do for i in 0 ..< n { a := (f32(i) / f32(n - 1) - .5) * 2.5; if i == n - 1 do a -= .001; u := f32(j) / 4; y := math.lerp(f32(1.580), 1.518, u); r := 1.09 - .16 * u + .05 * math.sin(u * math.PI); P[j * n + i] = {math.sin(a) * .094 * r, y, math.cos(a) * .101 * r + .008} }
			for j in 0 ..< 4 do for i in 0 ..< n - 1 { quad(b, P[j * n + i], P[j * n + i + 1], P[(j + 1) * n + i + 1], P[(j + 1) * n + i]) }; bind(b, v0, FIXED, .Head)
		case .Scarf: body(b, q, {{{0, 1.415, .0}, {.07, .06}}, {{0, 1.420, .0}, {.100, .088}}, {{0, 1.455, .0}, {.104, .094}}, {{0, 1.490, .0}, {.092, .086}}, {{0, 1.498, .0}, {.065, .06}}}); rbox(b, {.045, 1.31, .118}, {.032, .115, .011}, .010); bind(b, v0, ACC, .Chest)
		case .Headphones: pen(b, .Plain, 1, .35); pts: [13]vec3; for &p, i in pts { a := (f32(i) / 12 - .5) * math.PI * 1.08; p = {math.sin(a) * .120, 1.602 + math.cos(a) * .148, -.006} }; pipe(b, pts[:], .0075, 6); for sx in ([]f32{-1, 1}) do sphere(b, {sx * .113, 1.592, -.004}, {.020, .036, .032}, 10, 7); bind(b, v0, ACC, .Head)
		case .Backpack, .Randoseru:
			hard := part == .Randoseru
			if hard do pen(b, .Plain, 1, .28)
			d: f32 = hard ? .075 : .065
			rbox(b, {0, 1.215, -.115 - d}, {hard ? .125 : .135, hard ? .15 : .195, d}, hard ? .030 : .055); if !hard { cloth(b, 0, .8); rbox(b, {0, 1.12, -.135 - d * 2}, {.095, .075, .024}, .022) } else { pen(b, .Plain, .85, .25); rbox(b, {0, 1.26, -.118 - d * 2}, {.127, .115, .008}, .007) }
			bind(b, v0, ACC, .Bag)
			k := len(b.v); cloth(b, 0, .75); for sx in ([]f32{-1, 1}) do pipe(b, {{sx * .085, 1.37, -.12}, {sx * .095, 1.440, -.04}, {sx * .100, 1.425, .055}, {sx * .108, 1.33, .121}, {sx * .115, 1.20, .117}, {sx * .135, 1.09, .04}, {sx * .12, 1.06, -.10}}, .013, q == 0 ? 8 : 4); bind(b, k, ACC, .Chest)
		case .Satchel: rbox(b, {.205, .93, .0}, {.040, .095, .135}, .025); bind(b, v0, ACC, .Bag); k := len(b.v); pipe(b, {{.190, 1.01, .10}, {.12, 1.18, .125}, {-.02, 1.36, .115}, {-.10, 1.442, .02}, {-.05, 1.38, -.10}, {.10, 1.18, -.125}, {.190, 1.01, -.10}}, .010, 5); bind(b, k, ACC, .Bag, .Chest, 1.0, 1.35)
		case .Tote: X := -forge.AX; rbox(b, {X, .49, .01}, {.045, .150, .165}, .020); for sz in ([]f32{-1, 1}) do pipe(b, {{X + sz * .02, .63, -.08}, {X + sz * .012, .78, -.02}, {X, .815, .01}, {X + sz * .012, .78, .04}, {X + sz * .02, .63, .10}}, .006, 5); bind(b, v0, PROP, .Prop_R)
		case .Kinchaku: X := -forge.AX; limb(b, q, {{{X, .575, .01}, .004}, {{X, .578, .01}, .060}, {{X, .62, .01}, .075}, {{X, .67, .01}, .060}, {{X, .705, .01}, .026}, {{X, .735, .01}, .045}, {{X, .73, .01}, .02}}); rod(b, {X, .70, .01}, {X, .815, .01}, .005, 5); bind(b, v0, PROP, .Prop_R)
		case .Kanzashi: for i in 0 ..< 3 { c := vec3{-.052 + f32(i) * .020, 1.672 - f32(i) * .014, -.110 - f32(i) * .012}; pen(b, .Plain, i == 1 ? vec3{.98, .94, .90} : vec3{.92, .52, .50}, .7); for k in 0 ..< 5 { a := f32(k) / 5 * math.TAU; sphere(b, c + {math.cos(a) * .014, math.sin(a) * .014, 0}, {.011, .011, .006}, 6, 4) } }; bind(b, v0, FIXED, .Head)
		case .Phone: X := -forge.AX; pen(b, .Plain, 1, .25); rbox(b, {X, .806, .040}, {.037, .0045, .075}, .004); bind(b, v0, PROP, .Prop_R); k := len(b.v); pen(b, .Light, {.45, .62, .85}, .05, 1); box(b, {X, .8108, .040}, {.033, .0004, .069}); bind(b, k, FIXED, .Prop_R)
		case .Camera: X := -forge.AX + .075; pen(b, .Plain, {.05, .05, .055}, .4); rbox(b, {X, .812, .020}, {.072, .032, .048}, .010); rbox(b, {X, .815, .075}, {.026, .024, .016}, .008); lathe(b, {X, .785, .020}, {0, -1, 0}, {{.036, 0}, {.036, .05}, {.040, .055}, {.040, .085}, {.030, .088}, {.028, .07}, {0, .07}}, q == 0 ? 20 : 10); bind(b, v0, FIXED, .Prop_R)
		case .Book: X := -forge.AX + .09; for sx in ([]f32{-1, 1}) { b.xf = translate({X, .800, .055}) * rot_z(sx * .22) * translate({sx * .062, 0, 0}); cloth(b); rbox(b, {0, -.006, 0}, {.063, .003, .088}, .003); b.xf = 1 }; bind(b, v0, PROP, .Prop_R); k := len(b.v); pen(b, .Plain, {.93, .91, .84}, .9); for sx in ([]f32{-1, 1}) { b.xf = translate({X, .800, .055}) * rot_z(sx * .22) * translate({sx * .060, 0, 0}); box(b, {0, .002, 0}, {.058, .005, .083}); b.xf = 1 }; bind(b, k, FIXED, .Prop_R)
		case .Umbrella:
			X, Y := -forge.AX, f32(.815)
			n := q == 2 ? 8 : 32
			P := make([]vec3, 7 * n, context.temp_allocator)
			for j in 0 ..< 7 do for i in 0 ..< n { a := f32(i) / f32(n) * math.TAU; u := max(f32(j) / 6, .01); sc := math.abs(math.sin(a * 4)); P[j * n + i] = {X + math.cos(a) * u * .50 * (1 - .05 * sc), Y + .88 - u * u * .20 + sc * .028 * u, math.sin(a) * u * .50 * (1 - .05 * sc)} }
			hull(b, P, 7, n); bind(b, v0, PROP, .Prop_R)
			k := len(b.v); pen(b, .Metal, {.7, .7, .7}, .3); rod(b, {X, Y - .05, 0}, {X, Y + .93, 0}, .005, 6); if q == 0 do for i in 0 ..< 8 { a := f32(i) / 8 * math.TAU; rod(b, {X, Y + .56, 0}, {X + math.cos(a) * .27, Y + .815, math.sin(a) * .27}, .0018, 3) }; pen(b, .Plain, {.32, .20, .12}, .4); pipe(b, {{X, Y + .03, 0}, {X, Y - .08, 0}, {X, Y - .115, .02}, {X, Y - .10, .045}}, .010, 7); bind(b, k, FIXED, .Prop_R)
		case .Cane: X := -forge.AX; pen(b, .Plain, {.34, .20, .11}, .35); pipe(b, {{X, .03, .02}, {X, .80, .01}, {X, .835, .0}, {X, .84, -.05}}, .010, 8); bind(b, v0, FIXED, .Prop_R)
		case .Fan: X := -forge.AX; b.xf = translate({X, .80, .13}); cloth(b); sphere(b, 0, {.085, .004, .085}, 18, 6); b.xf = 1; bind(b, v0, PROP, .Prop_R); k := len(b.v); pen(b, .Wood, {.72, .55, .32}, .5); rod(b, {X, .80, -.03}, {X, .80, .14}, .006, 5); bind(b, k, FIXED, .Prop_R)
		case .Cone: X := -forge.AX; pen(b, .Plain, {.80, .56, .30}, .8); lathe(b, {X, .81, -.03}, {0, 0, 1}, {{.004, 0}, {.026, .095}, {.030, .10}}, 12, true); pen(b, .Plain, 1, .5); lathe(b, {X, .81, .07}, {0, 0, 1}, {{.030, 0}, {.034, .012}, {.026, .028}, {.027, .036}, {.017, .052}, {.018, .058}, {.002, .078}}, 14, true); bind(b, v0, PROP, .Prop_R)
		}
		mesh_end(b, &m, 1.2)
		part_mesh[q][part] = m
	}
}

// ---------------------------------------------------------------- the tailor
@(private = "file")
SKINS := [?]vec3{{.95, .82, .73}, {.93, .78, .67}, {.90, .74, .62}, {.85, .67, .54}, {.72, .53, .41}, {.50, .35, .27}}
@(private = "file")
HAIRS := [?]vec3{{.17, .14, .14}, {.21, .16, .14}, {.27, .19, .15}, {.38, .25, .17}, {.52, .34, .21}, {.70, .52, .30}, {.20, .19, .23}}
@(private = "file")
BRIGHT := [?]vec3{{.93, .91, .86}, {.90, .43, .33}, {.95, .73, .32}, {.33, .60, .62}, {.44, .62, .44}, {.95, .66, .62}, {.36, .46, .70}, {.72, .30, .36}, {.60, .52, .76}, {.98, .86, .60}, {.55, .76, .84}, {.30, .31, .36}}
@(private = "file")
SHORE := [?]vec3{{.94, .93, .90}, {.94, .93, .90}, {.90, .87, .79}, {.24, .29, .40}, {.56, .67, .77}, {.76, .70, .58}, {.52, .60, .53}, {.80, .82, .83}, {.86, .60, .46}, {.36, .52, .58}}
@(private = "file")
SAND := [?]vec3{{.78, .70, .56}, {.70, .62, .49}, {.36, .46, .62}, {.27, .35, .50}, {.88, .85, .77}, {.42, .45, .38}, {.25, .28, .36}}
@(private = "file")
VITAMIN := [?]vec3{{.98, .66, .22}, {.24, .66, .68}, {.93, .42, .32}, {.98, .86, .34}, {.26, .44, .72}}
@(private = "file")
CALM := [?]vec3{{.27, .32, .44}, {.52, .46, .39}, {.36, .37, .40}, {.70, .64, .54}, {.23, .23, .27}, {.44, .48, .38}, {.56, .38, .33}, {.40, .48, .58}}
@(private = "file")
of :: proc(r: ^Rng, a: []$T) -> T { return a[min(int(rnd(r) * f32(len(a))), len(a) - 1)] }
@(private = "file")
tint4 :: proc(c: vec3, p := 0) -> vec4 { return {c.x, c.y, c.z, f32(p)} }

person_make :: proc(seed: int, kind: Folk, season: Season, rain: bool) -> (p: Person) {
	r := Rng{u32(seed) * 2654435761 + 977}
	for _ in 0 ..< 3 do rnd(&r)
	p.kind = kind
	p.seed = rnd(&r) * 50
	cold, hot := season == .Winter, season == .Summer
	fem := rnd(&r) < .52
	g := (rnd(&r) + rnd(&r) + rnd(&r)) / 3 // most people are middling
	p.shape = {fem ? rr(&r, .885, .985) : rr(&r, .955, 1.075), rr(&r, .95, 1.07), rr(&r, .95, 1.05), rr(&r, .96, 1.05), fem ? rr(&r, .84, .95) : rr(&r, .98, 1.13), fem ? rr(&r, .98, 1.10) : rr(&r, .90, 1.0), .82 + g * .46, rr(&r, 1.27, 1.40)}
	p.style = {rr(&r, .92, 1.10), rr(&r, .7, 1.6), fem ? rr(&r, 1.0, 1.7) : rr(&r, .5, 1.1), rr(&r, .6, 1.35), rr(&r, -.02, .10), rr(&r, .02, .24), rr(&r, .5, 1.3)}
	skin := SKINS[kind == .Visitor ? min(int(math.pow(rnd(&r), 1.4) * 6), 5) : int(math.pow(rnd(&r), 2.4) * 4.2)]
	hair := HAIRS[kind == .Visitor ? min(int(rnd(&r) * 7), 6) : kind == .Local ? int(math.pow(rnd(&r), 1.8) * 5) : int(math.pow(rnd(&r), 1.5) * 3)]
	p.pal[Slot.Shoe] = tint4(of(&r, []vec3{{.90, .89, .86}, {.20, .19, .20}, {.42, .28, .20}, {.80, .30, .28}, {.30, .38, .52}}))
	p.pal[Slot.Accent] = tint4(of(&r, BRIGHT[:])); p.pal[Slot.Prop] = tint4(of(&r, BRIGHT[:]))
	p.parts = {.Head, .Neck, .Hands, .Shoes}
	p.parts += {fem ? of(&r, []Part{.Bob, .Long, .Long, .Tail, .Bun, .Fringe, .Curls, .Topknot, .Bob}) : of(&r, []Part{.Crop, .Crop, .Fringe, .Fringe, .Curls, .Crop, .Topknot})}
	top := tint4(of(&r, BRIGHT[:]), of(&r, []int{0, 0, 0, 1, 1, 3, 4, 9, 7}))
	bot := tint4(of(&r, CALM[:]), of(&r, []int{0, 0, 5, 0, 2, 0}))
	over := tint4(of(&r, CALM[:]), of(&r, []int{0, 0, 7, 0}))
	shore :: proc(p: ^Person, r: ^Rng, fem, hot, cold: bool, top, bot, over: ^vec4) { // Shonan: washed colours, easy layers
		top^ = tint4(of(r, SHORE[:]), of(r, []int{0, 0, 0, 0, 1, 1}))
		bot^ = tint4(of(r, SAND[:])); if bot.z > bot.x do bot.w = 5
		over^ = tint4(of(r, SHORE[:]), of(r, []int{0, 0, 0, 3, 2}))
		p.pal[Slot.Accent] = tint4(of(r, SHORE[2:])); p.pal[Slot.Prop] = tint4(of(r, SHORE[:]))
		p.pal[Slot.Shoe] = tint4(of(r, []vec3{{.93, .92, .89}, {.28, .32, .42}, {.72, .62, .48}, {.30, .29, .29}}))
		if hot {
			p.parts += {.Tee, .Arms_Bare}
			if rnd(r) < .35 do p.parts += {.Open_Shirt}
			if rnd(r) < .65 { p.parts -= {.Shoes}; p.parts += {.Sandals} }
			if fem && rnd(r) < .45 { p.parts += {.Long_Skirt, .Legs_Bare}; bot.w = 0 } else if rnd(r) < .55 { p.parts += {.Shorts, .Legs_Bare}; if rnd(r) < .4 do bot^ = tint4(of(r, VITAMIN[:]), of(r, []int{0, 9, 1})) } else do p.parts += {.Wide}
		} else {
			switch x := rnd(r); true {
			case x < .30: p.parts += {.Hoodie}; top.w = 0
			case x < .60: p.parts += {.Coach}; over.w = 0
			case x < .80: p.parts += {.Knit}; if top.w == 0 do top.w = 6
			case: p.parts += {.Shirt}; top.w = f32(of(r, []int{0, 2, 3}))
			}
			if fem && rnd(r) < .4 { p.parts += {.Long_Skirt, .Legs_Bare, .Socks}; bot.w = 0 } else do p.parts += {rnd(r) < .5 ? .Wide : .Trousers}
			if cold && .Coach not_in p.parts && .Hoodie not_in p.parts do p.parts += {.Coat}
		}
		if .Neck in p.parts && rnd(r) < .28 do p.parts += {.Cap}
	}
	casual :: proc(p: ^Person, r: ^Rng, fem, hot, cold: bool, top: ^vec4) {
		if hot { p.parts += {.Tee, .Arms_Bare} } else if rnd(r) < .45 { p.parts += {.Hoodie}; top.w = 0 } else if rnd(r) < .5 { p.parts += {.Knit}; top.w = top.w == 1 ? 1 : 6 } else do p.parts += {.Shirt}
		if fem && rnd(r) < .55 { p.parts += {of(r, []Part{.Long_Skirt, .Long_Skirt, .Pleats}), .Legs_Bare}; if !hot { p.parts += {.Socks} } }
		else if hot && rnd(r) < .5 do p.parts += {.Shorts, .Legs_Bare}
		else do p.parts += {rnd(r) < .4 ? .Wide : .Trousers}
		if cold do p.parts += {.Coat}
	}
	switch kind {
	case .Office:
		p.parts += {.Neck}
		if hot { p.parts += {.Shirt}; top = tint4({.93, .95, .97}, of(&r, []int{0, 0, 2})) } else { p.parts += {cold ? .Coat : .Jacket, .Shirt}; if .Jacket in p.parts do p.parts -= {.Shirt}; top = tint4({.93, .95, .97}) }
		over = tint4(of(&r, []vec3{{.22, .25, .34}, {.30, .30, .33}, {.17, .17, .20}, {.42, .37, .32}}), of(&r, []int{0, 2, 0})); bot = over
		if fem && rnd(&r) < .5 { p.parts += {.Pleats, .Legs_Bare}; bot.w = 0 } else do p.parts += {.Trousers}
		p.parts += {rnd(&r) < .5 ? .Satchel : .Tote}
		p.pal[Slot.Accent] = tint4(of(&r, []vec3{{.16, .15, .16}, {.42, .27, .17}, {.30, .31, .36}})); p.pal[Slot.Prop] = p.pal[Slot.Accent]; p.pal[Slot.Shoe] = tint4({.14, .12, .12})
	case .Student:
		p.shape.size *= .955; p.shape.head *= 1.04; p.shape.girth *= .93
		p.style.lively = rr(&r, 1, 1.8)
		p.pal[Slot.Shoe] = tint4({.22, .13, .10})
		top = tint4({.95, .96, .97}); bot = tint4(fem ? vec3{.20, .23, .34} : vec3{.15, .15, .17}); over = bot
		if fem { p.parts += {hot ? .Shirt : .Blazer}; if rnd(&r) < .15 { p.parts += {.Trousers} } else { p.parts += {.Pleats, .Legs_Bare, .Socks}; if !hot do p.pal[Slot.Over] = over } }
		else do p.parts += {hot ? .Shirt : .Gakuran, .Trousers}
		p.parts += {rnd(&r) < .5 ? .Backpack : .Satchel}
		p.pal[Slot.Accent] = tint4(of(&r, []vec3{{.20, .23, .36}, {.24, .23, .24}, {.62, .20, .24}, {.24, .44, .42}}))
		if rnd(&r) < .2 do p.parts += {.Headphones}
	case .Child:
		p.shape.size = rr(&r, .64, .80); p.shape.head = rr(&r, 1.60, 1.76); p.shape.leg *= .88; p.shape.girth *= 1.14
		p.style = {.9, 1.9, 1.2, 1.7, -.02, .08, rr(&r, 1.5, 2.2)}
		p.parts += {fem ? .Pleats : .Shorts, .Legs_Bare, .Socks}
		if hot { p.parts += {.Tee, .Arms_Bare} } else { p.parts += {.Hoodie}; top.w = 0 }
		over = tint4({.94, .94, .93})
		if fem do p.parts = p.parts - {.Bob, .Long, .Tail, .Bun, .Fringe, .Curls, .Topknot} + {of(&r, []Part{.Twins, .Twins, .Bob, .Tail})}
		if rnd(&r) < .65 { p.parts += {.Randoseru}; p.pal[Slot.Accent] = tint4(of(&r, []vec3{{.82, .18, .20}, {.18, .18, .22}, {.45, .30, .20}, {.55, .70, .88}, {.76, .58, .80}})); if rnd(&r) < .7 && .Twins not_in p.parts { p.parts += {.Cap}; p.pal[Slot.Accent] = tint4({.98, .82, .22}) } } else if rnd(&r) < .5 && .Twins not_in p.parts do p.parts += {.Cap}
	case .Local:
		shore(&p, &r, fem, hot, cold, &top, &bot, &over)
		if rnd(&r) < .45 do p.parts += {of(&r, []Part{.Backpack, .Satchel, .Tote, .Satchel})}
		if rnd(&r) < .16 do p.parts += {.Headphones} 
		if !fem && rnd(&r) < .14 do p.parts += {.Beard}
	case .Visitor:
		casual(&p, &r, fem, hot, cold, &top)
		p.parts += {.Backpack}
		if hot || season == .Spring do p.parts += {of(&r, []Part{.Straw, .Bucket, .Cap, .Straw})}
		if !fem && rnd(&r) < .35 do p.parts += {.Beard}
	case .Kimono: // rental kimono about town: muted, lace or small patterns, hair up
		p.parts += {.Kimono, .Zori}; p.parts -= {.Shoes, .Long, .Bob, .Curls, .Fringe, .Tail, .Topknot, .Bun, .Crop}
		if fem { p.parts += {.Bun, .Kanzashi, .Kinchaku} } else { p.parts += {.Crop}; if !hot || rnd(&r) < .3 do p.parts += {.Haori} }
		top = fem ? tint4(of(&r, []vec3{{.90, .86, .80}, {.72, .66, .62}, {.80, .66, .62}, {.62, .66, .60}, {.56, .58, .66}, {.86, .76, .62}, {.52, .40, .42}}), of(&r, []int{10, 10, 10, 9, 9, 8, 4, 0})) : tint4(of(&r, []vec3{{.30, .34, .42}, {.44, .44, .44}, {.46, .42, .36}, {.32, .36, .34}}), of(&r, []int{0, 0, 2}))
		over = tint4(of(&r, []vec3{{.24, .26, .32}, {.34, .33, .33}, {.36, .30, .27}}))
		p.pal[Slot.Accent] = tint4(of(&r, []vec3{{.93, .89, .80}, {.62, .34, .32}, {.80, .64, .40}, {.36, .42, .46}, {.48, .52, .42}}), of(&r, []int{0, 0, 8})); p.pal[Slot.Prop] = p.pal[Slot.Accent]; p.pal[Slot.Shoe] = tint4({.72, .60, .46})
		p.style.stride = .66; p.style.sway = 1.1; p.style.arms *= .45; p.shape.shoulder = min(p.shape.shoulder, 1.02)
	case .Elder:
		p.shape.size *= .95; p.style.stoop = rr(&r, .12, .30); p.style.lively = .4; p.style.stride = .82; p.style.arms = .5
		hair = of(&r, []vec3{{.80, .80, .80}, {.62, .62, .63}, {.90, .89, .86}})
		if !fem && rnd(&r) < .5 { p.parts -= {.Crop, .Fringe, .Curls, .Topknot}; p.parts += {.Bald} } else if fem { p.parts -= {.Long, .Tail, .Fringe, .Topknot, .Bob, .Bun}; p.parts += {rnd(&r) < .6 ? .Curls : .Bun} }
		p.parts += {.Knit, fem && rnd(&r) < .4 ? .Long_Skirt : .Wide}; top = tint4(of(&r, []vec3{{.62, .46, .52}, {.56, .58, .48}, {.70, .62, .50}, {.46, .50, .60}}), of(&r, []int{6, 0, 3}))
		if .Long_Skirt in p.parts do p.parts += {.Legs_Bare, .Socks}
		if cold do p.parts += {.Coat}
		if .Curls not_in p.parts && rnd(&r) < .6 do p.parts += {.Bucket}
		if rnd(&r) < .6 do p.parts += {.Cane}
		if rnd(&r) < .5 do p.parts += {.Glasses}
	case .Railfan:
		p.parts += {.Shirt, .Trousers, .Backpack, .Cap}; top = tint4(of(&r, BRIGHT[:]), of(&r, []int{3, 7, 1}))
		p.pal[Slot.Accent] = tint4({.32, .42, .34})
	case .Staff:
		p.parts += {.Trousers, .Staff_Cap}; p.parts += {hot ? .Staff_Shirt : .Uniform}; if hot do p.parts += {.Arms_Bare}; top = tint4({.88, .93, .97}); p.parts -= {.Curls, .Long, .Topknot, .Tail, .Fringe}
		if .Bob not_in p.parts && .Bun not_in p.parts do p.parts += {.Crop}
		over = tint4({.19, .22, .31}); bot = over; p.pal[Slot.Accent] = over; p.pal[Slot.Shoe] = tint4({.12, .11, .12}); p.style.stoop = 0; p.shape.girth = clamp(p.shape.girth, .92, 1.08)
	}
	if .Curls in p.parts && p.parts & {.Cap, .Straw, .Bucket, .Beanie, .Staff_Cap} != {} do p.parts = p.parts - {.Curls} + {.Crop}
	if p.parts & {.Cap, .Straw, .Bucket, .Beanie, .Staff_Cap} != {} && .Topknot in p.parts do p.parts = p.parts - {.Topknot} + {.Crop}
	if cold && kind != .Staff && kind != .Kimono { if rnd(&r) < .5 do p.parts += {.Scarf}; if rnd(&r) < .3 && p.parts & {.Cap, .Bucket, .Straw, .Curls, .Topknot} == {} do p.parts += {.Beanie}; if .Tail in p.parts do p.parts -= {.Beanie} }
	if .Coat in p.parts do p.parts -= {.Jacket, .Hoodie, .Coach}
	if .Coat in p.parts && .Pleats in p.parts do p.parts = p.parts - {.Pleats} + {.Long_Skirt}
	if .Beard not_in p.parts && kind != .Child && rnd(&r) < .13 do p.parts += {.Mask}
	if kind != .Child && rnd(&r) < .17 do p.parts += {.Glasses}
	if .Headphones in p.parts do p.parts -= {.Bun, .Topknot}
	if .Headphones in p.parts && p.parts & {.Tail, .Bob, .Long, .Fringe, .Crop, .Curls} == {} do p.parts += {.Fringe}
	if p.parts & {.Trousers, .Wide, .Shorts, .Pleats, .Long_Skirt, .Kimono} == {} do p.parts += {.Trousers}
	p.pal[Slot.Skin], p.pal[Slot.Hair], p.pal[Slot.Top], p.pal[Slot.Bottom], p.pal[Slot.Over] = tint4(skin), tint4(hair), top, bot, over
	return
}
