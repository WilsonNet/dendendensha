// SDL_GPU renderer: cascaded shadows, sky LUT, MSAA HDR world pass, water, AO, god rays, bloom, AgX.
package enoden

import "core:fmt"
import "core:math"
import "core:math/linalg"
import "core:mem"
import "core:slice"
import sdl "vendor:sdl3"

HDR :: sdl.GPUTextureFormat.R16G16B16A16_FLOAT
SCENE :: sdl.GPUTextureFormat.R11G11B10_UFLOAT // the lit picture: half the size, which 4x multisampling feels
DIST :: ZF // 1 / distance; 16 bits would streak the ambient occlusion of far walls
ZF :: sdl.GPUTextureFormat.R32_FLOAT
DEPTH :: sdl.GPUTextureFormat.D32_FLOAT
SHADOW_SIZE :: 4096
CHUNK :: f32(160)
BLOOM_LEVELS :: 6

Frame_U :: struct {
	vp:      mat4,
	shadow:  [3]mat4,
	cam:     vec4,
	right:   vec4,
	up:      vec4,
	fwd:     vec4,
	sun:     vec4,
	suncol:  vec4,
	wx:      vec4,
	headp:   vec4,
	headd:   vec4,
	misc:    vec4,
	maprect: vec4,
	truesun: vec4,
	cabp:    vec4,
	lights:  [32]vec4,
}
Obj_U :: struct { model: mat4, tint: vec4, par: vec4 }

Layer :: enum { Far, Near }           // Near geometry is dropped past NEAR_DIST
NEAR_DIST :: f32(340)
Chunk :: struct { lo, hi: vec3, rng: [Layer]Range }
Draw :: struct { m: Mesh, model: mat4, tint: vec3, par: vec4, shadow, hidden: bool } // hidden: casts a shadow only
Instance :: struct { pos: vec4, par: vec4 }
Tree_Chunk :: struct { lo, hi: vec3, kind: [3]Range }
Wire :: struct { a, b: vec4 }
Wire_Chunk :: struct { lo, hi: vec3, rng: Range }

Scene_Part :: enum { Moving, Crowd, Town, Kits, Trees, Strewn, Sky, Water, Wires, Glass, Rain }
Pipe :: enum { World, Moving, Inst, Leaf_Z, Blind, Strewn, Glass, Sky, Water, Wire, Rain, Shadow, Shadow_Inst, Crowd, Shadow_Crowd, Crowd_Z, Kit, Shadow_Kit, Shadow_Clear, Sky_Lut, Ao, Down, Up_Add, Post, Post_Small, Upscale, Sharpen }

Gpu :: struct {
	dev:                                       ^sdl.GPUDevice,
	win:                                       ^sdl.Window,
	out_fmt:                                   sdl.GPUTextureFormat,
	msaa:                                      sdl.GPUSampleCount,
	pipe:                                      [Pipe]^sdl.GPUGraphicsPipeline,
	w, h:                                      u32,
	ow, oh:                                    u32, // size of the picture on the screen; w and h are what is drawn
	ms_col, ms_z, ms_depth, col, z, ao, ldr, big, shadow_tex, sky, noise, leaf, sign, land, road, height, horizon: ^sdl.GPUTexture,
	bloom:                                     [BLOOM_LEVELS]^sdl.GPUTexture,
	s_lin, s_rep, s_cmp, s_near, s_sky, s_aniso: ^sdl.GPUSampler,
	vb, ib, inst, wires, kits, water_vb, water_ib: ^sdl.GPUBuffer,
	water_n:                                   u32,
	chunks:                                    [dynamic]Chunk,
	trees:                                     [dynamic]Tree_Chunk,
	kit_cells:                                 [dynamic]Kit_Cell,
	strew:                                     [dynamic]Strew_Cell,
	strewn:                                    [Strewn]Mesh,
	wire_chunks:                               [dynamic]Wire_Chunk,
	tree_mesh:                                 [3][5]Mesh, // kind, lod (2 = near shadow caster, 3 = far, 4 = farther)
	draws:                                     [dynamic]Draw,
	tris: [12]u32, tk: int, // triangles by pass: shadow cascade ground 0-2, trees 3-5, moving 6, world 7, trees 8
	drawn_tris:                                u32,
	far_age:                                   int, // frames since the far shadow cascade was drawn, 0 when it holds nothing
	far_m:                                     mat4,
	far_pos, far_ctr, far_sun:                 vec3,
	skip:                                      bit_set[Scene_Part], // left out, to find what each costs
}
gpu: Gpu

@(private = "file") S_WORLD_V := #load("../shaders/spv/world.vert.spv")
@(private = "file") S_WORLD_F := #load("../shaders/spv/world.frag.spv")
@(private = "file") S_LEAF_F := #load("../shaders/spv/world_leaf.frag.spv")
@(private = "file") S_LEAF_Z := #load("../shaders/spv/leaf_z.frag.spv")
@(private = "file") S_CROWD_Z := #load("../shaders/spv/crowd_z.frag.spv")
@(private = "file") S_BLIND_F := #load("../shaders/spv/blind.frag.spv")
@(private = "file") S_TRAIN_F := #load("../shaders/spv/world_train.frag.spv")
@(private = "file") S_PERSON_F := #load("../shaders/spv/world_crowd.frag.spv")
@(private = "file") S_INST_V := #load("../shaders/spv/inst.vert.spv")
@(private = "file") S_SHADOW_V := #load("../shaders/spv/shadow.vert.spv")
@(private = "file") S_SHADOW_I := #load("../shaders/spv/shadow_inst.vert.spv")
@(private = "file") S_CROWD_V := #load("../shaders/spv/crowd.vert.spv")
@(private = "file") S_SHADOW_C := #load("../shaders/spv/shadow_crowd.vert.spv")
@(private = "file") S_KIT_V := #load("../shaders/spv/kit.vert.spv")
@(private = "file") S_SHADOW_K := #load("../shaders/spv/shadow_kit.vert.spv")
@(private = "file") S_SHADOW_F := #load("../shaders/spv/shadow.frag.spv")
@(private = "file") S_WATER_V := #load("../shaders/spv/water.vert.spv")
@(private = "file") S_WATER_F := #load("../shaders/spv/water.frag.spv")
@(private = "file") S_FULL := #load("../shaders/spv/full.vert.spv")
@(private = "file") S_SKY := #load("../shaders/spv/sky.frag.spv")
@(private = "file") S_LUT := #load("../shaders/spv/skylut.frag.spv")
@(private = "file") S_WIRE_V := #load("../shaders/spv/wire.vert.spv")
@(private = "file") S_WIRE_F := #load("../shaders/spv/wire.frag.spv")
@(private = "file") S_RAIN_V := #load("../shaders/spv/rain.vert.spv")
@(private = "file") S_RAIN_F := #load("../shaders/spv/rain.frag.spv")
@(private = "file") S_AO := #load("../shaders/spv/ao.frag.spv")
@(private = "file") S_DOWN := #load("../shaders/spv/down.frag.spv")
@(private = "file") S_UP := #load("../shaders/spv/up.frag.spv")
@(private = "file") S_UPSCALE := #load("../shaders/spv/upscale.frag.spv")
@(private = "file") S_SHARPEN := #load("../shaders/spv/sharpen.frag.spv")
@(private = "file") S_POST := #load("../shaders/spv/post.frag.spv")

die :: proc(what: string) { fmt.panicf("%s: %s", what, sdl.GetError()) }

@(private = "file")
Pipe_Desc :: struct {
	vs, fs:            []u8,
	vu, fsmp, fu, vsb: u32, // vsb: vertex storage buffers
	verts, inst, wire, kit, pos_only: bool,
	color:             sdl.GPUTextureFormat, // INVALID = depth only
	mrt, blend, add, blind: bool, // blind: depth only, within a pass that has colour targets
	depth, write:      bool,
	cmp:               sdl.GPUCompareOp,
	strip, shadow, ms: bool,
}

@(private = "file")
make_pipe :: proc(d: Pipe_Desc) -> ^sdl.GPUGraphicsPipeline {
	sh :: proc(code: []u8, stage: sdl.GPUShaderStage, smp, uni: u32, sb: u32 = 0) -> ^sdl.GPUShader {
		s := sdl.CreateGPUShader(gpu.dev, {code_size = len(code), code = raw_data(code), entrypoint = "main", format = {.SPIRV}, stage = stage, num_samplers = smp, num_uniform_buffers = uni, num_storage_buffers = sb})
		if s == nil do die("shader")
		return s
	}
	vs, fs := sh(d.vs, .VERTEX, 0, d.vu, d.vsb), sh(d.fs, .FRAGMENT, d.fsmp, d.fu)
	defer { sdl.ReleaseGPUShader(gpu.dev, vs); sdl.ReleaseGPUShader(gpu.dev, fs) }
	bufs: [2]sdl.GPUVertexBufferDescription
	at_: [8]sdl.GPUVertexAttribute
	nb, na: u32
	if d.verts {
		bufs[0] = {slot = 0, pitch = size_of(Vertex)}
		nb = 1
		at_[0] = {0, 0, .FLOAT3, 0}
		na = 1
		if !d.pos_only {
			at_[1] = {1, 0, .SHORT2_NORM, u32(offset_of(Vertex, nrm))}
			at_[2] = {2, 0, .UBYTE4_NORM, u32(offset_of(Vertex, col))}
			at_[3] = {3, 0, .FLOAT2, u32(offset_of(Vertex, uv))}
			at_[4] = {4, 0, .UBYTE4, u32(offset_of(Vertex, mat))}
			na = 5
		}
	}
	if d.inst || d.wire || d.kit {
		bufs[nb] = {slot = nb, pitch = 32, input_rate = .INSTANCE}
		l: u32 = d.inst ? 5 : 0
		at_[na] = {l, nb, .FLOAT4, 0}
		at_[na + 1] = {l + 1, nb, d.kit ? .UINT4 : .FLOAT4, 16}
		na += 2
		nb += 1
	}
	ct: [2]sdl.GPUColorTargetDescription
	ct[0].format = d.color
	if d.blend || d.add {
		ct[0].blend_state = {enable_blend = true, src_color_blendfactor = d.add ? .ONE : .SRC_ALPHA, dst_color_blendfactor = d.add ? .ONE : .ONE_MINUS_SRC_ALPHA, color_blend_op = .ADD, src_alpha_blendfactor = .ONE, dst_alpha_blendfactor = .ONE, alpha_blend_op = .ADD}
	}
	ct[1].format = DIST
	if d.blend && !d.write do ct[1].blend_state = {enable_color_write_mask = true, color_write_mask = {}}
	if d.blind do for &c in ct do c.blend_state = {enable_color_write_mask = true, color_write_mask = {}}
	p := sdl.CreateGPUGraphicsPipeline(gpu.dev, {
		vertex_shader = vs, fragment_shader = fs,
		vertex_input_state = {vertex_buffer_descriptions = &bufs[0], num_vertex_buffers = nb, vertex_attributes = &at_[0], num_vertex_attributes = na},
		primitive_type = d.strip ? .TRIANGLESTRIP : .TRIANGLELIST,
		rasterizer_state = {fill_mode = .FILL, cull_mode = .NONE, enable_depth_bias = d.shadow, depth_bias_constant_factor = d.shadow ? 1.5 : 0, depth_bias_slope_factor = d.shadow ? 2.2 : 0, enable_depth_clip = !d.shadow},
		multisample_state = {sample_count = d.ms ? gpu.msaa : ._1},
		depth_stencil_state = {enable_depth_test = d.depth, enable_depth_write = d.write, compare_op = d.cmp},
		target_info = {color_target_descriptions = &ct[0], num_color_targets = d.color == .INVALID ? 0 : d.mrt ? 2 : 1, depth_stencil_format = DEPTH, has_depth_stencil_target = d.depth},
	})
	if p == nil do die("pipeline")
	return p
}

tex_make :: proc(w, h: u32, f: sdl.GPUTextureFormat, usage: sdl.GPUTextureUsageFlags, levels: u32 = 1, ms: sdl.GPUSampleCount = ._1) -> ^sdl.GPUTexture {
	t := sdl.CreateGPUTexture(gpu.dev, {type = .D2, format = f, usage = usage, width = w, height = h, layer_count_or_depth = 1, num_levels = levels, sample_count = ms})
	if t == nil do die("texture")
	return t
}
mips_for :: proc(w, h: u32) -> (n: u32) { n = 1; m := max(w, h); for m > 1 { m /= 2; n += 1 }; return }

tex_upload :: proc(t: ^sdl.GPUTexture, data: []u8, w, h: u32, mips := false) {
	x := sdl.CreateGPUTransferBuffer(gpu.dev, {usage = .UPLOAD, size = u32(len(data))})
	mem.copy(sdl.MapGPUTransferBuffer(gpu.dev, x, false), raw_data(data), len(data))
	sdl.UnmapGPUTransferBuffer(gpu.dev, x)
	cmd := sdl.AcquireGPUCommandBuffer(gpu.dev)
	cp := sdl.BeginGPUCopyPass(cmd)
	sdl.UploadToGPUTexture(cp, {transfer_buffer = x, pixels_per_row = w, rows_per_layer = h}, {texture = t, w = w, h = h, d = 1}, false)
	sdl.EndGPUCopyPass(cp)
	if mips do sdl.GenerateMipmapsForGPUTexture(cmd, t)
	_ = sdl.SubmitGPUCommandBuffer(cmd)
	sdl.ReleaseGPUTransferBuffer(gpu.dev, x)
}
buf_make :: proc(data: rawptr, size: int, usage: sdl.GPUBufferUsageFlags) -> ^sdl.GPUBuffer {
	b := sdl.CreateGPUBuffer(gpu.dev, {usage = usage, size = u32(max(size, 32))})
	if b == nil do die("buffer")
	STEP :: 32 << 20 // staged in pieces to keep peak memory low
	for o := 0; o < size; o += STEP {
		n := min(STEP, size - o)
		x := sdl.CreateGPUTransferBuffer(gpu.dev, {usage = .UPLOAD, size = u32(n)})
		mem.copy(sdl.MapGPUTransferBuffer(gpu.dev, x, false), rawptr(uintptr(data) + uintptr(o)), n)
		sdl.UnmapGPUTransferBuffer(gpu.dev, x)
		cmd := sdl.AcquireGPUCommandBuffer(gpu.dev)
		cp := sdl.BeginGPUCopyPass(cmd)
		sdl.UploadToGPUBuffer(cp, {transfer_buffer = x}, {buffer = b, offset = u32(o), size = u32(n)}, false)
		sdl.EndGPUCopyPass(cp)
		_ = sdl.SubmitGPUCommandBuffer(cmd)
		sdl.ReleaseGPUTransferBuffer(gpu.dev, x)
		_ = sdl.WaitForGPUIdle(gpu.dev) // frees this piece before the next
	}
	return b
}

gpu_init :: proc(win: ^sdl.Window, msaa: int) {
	g := &gpu
	g.win = win
	g.dev = sdl.CreateGPUDevice({.SPIRV}, false, nil)
	if g.dev == nil do die("SDL_GPU needs a Vulkan device")
	g.out_fmt = .R8G8B8A8_UNORM
	if win != nil {
		if !sdl.ClaimWindowForGPUDevice(g.dev, win) do die("claim window")
		g.out_fmt = sdl.GetGPUSwapchainTextureFormat(g.dev, win)
	}
	g.msaa = msaa >= 4 ? ._4 : msaa == 2 ? ._2 : ._1
	if g.msaa != ._1 && (!sdl.GPUTextureSupportsSampleCount(g.dev, SCENE, g.msaa) || !sdl.GPUTextureSupportsSampleCount(g.dev, DIST, g.msaa)) do g.msaa = ._1

	smp :: proc(f: sdl.GPUFilter, a: sdl.GPUSamplerAddressMode, aniso: f32 = 0, cmp := false) -> ^sdl.GPUSampler {
		return sdl.CreateGPUSampler(gpu.dev, {min_filter = f, mag_filter = f, mipmap_mode = f == .LINEAR ? .LINEAR : .NEAREST, address_mode_u = a, address_mode_v = a, address_mode_w = a, max_lod = 16, max_anisotropy = aniso, enable_anisotropy = aniso > 0, enable_compare = cmp, compare_op = .LESS_OR_EQUAL})
	}
	g.s_lin, g.s_rep, g.s_near = smp(.LINEAR, .CLAMP_TO_EDGE), smp(.LINEAR, .REPEAT, 4), smp(.NEAREST, .CLAMP_TO_EDGE)
	g.s_cmp, g.s_aniso = smp(.LINEAR, .CLAMP_TO_EDGE, 0, true), smp(.LINEAR, .CLAMP_TO_EDGE, 8)
	g.s_sky = sdl.CreateGPUSampler(g.dev, {min_filter = .LINEAR, mag_filter = .LINEAR, mipmap_mode = .LINEAR, address_mode_u = .REPEAT, address_mode_v = .CLAMP_TO_EDGE, address_mode_w = .REPEAT, max_lod = 16})

	W := Pipe_Desc{vs = S_WORLD_V, fs = S_WORLD_F, vu = 2, fsmp = 8, fu = 1, verts = true, color = SCENE, mrt = true, depth = true, write = true, cmp = .GREATER_OR_EQUAL, ms = true}
	g.pipe[.World] = make_pipe(W)
	d := W
	d.fs, d.blind = S_BLIND_F, true
	g.pipe[.Blind] = make_pipe(d)
	d.fs, d.blind, d.cmp, d.write = S_TRAIN_F, false, .EQUAL, false
	g.pipe[.Moving] = make_pipe(d)
	d.cmp, d.write = W.cmp, W.write
	d.fs = S_WORLD_F
	d.vs, d.vu, d.inst = S_INST_V, 1, true
	g.pipe[.Strewn] = make_pipe(d)
	d.fs, d.cmp, d.write = S_LEAF_F, .EQUAL, false
	g.pipe[.Inst] = make_pipe(d)
	d.fs, d.cmp, d.write, d.blind = S_LEAF_Z, .GREATER_OR_EQUAL, true, true
	g.pipe[.Leaf_Z] = make_pipe(d)
	d = W
	d.vs, d.fs, d.vu, d.vsb, d.cmp, d.write = S_CROWD_V, S_PERSON_F, 1, 2, .EQUAL, false
	g.pipe[.Crowd] = make_pipe(d)
	d.fs, d.cmp, d.write, d.blind = S_CROWD_Z, W.cmp, true, true
	g.pipe[.Crowd_Z] = make_pipe(d)
	d = W
	d.vs, d.vu, d.verts, d.kit = S_KIT_V, 1, false, true
	g.pipe[.Kit] = make_pipe(d)
	d = W
	d.fs = S_TRAIN_F
	d.blend, d.write = true, false
	g.pipe[.Glass] = make_pipe(d)
	d = {vs = S_FULL, fs = S_SKY, fsmp = 8, fu = 1, color = SCENE, mrt = true, depth = true, cmp = .GREATER_OR_EQUAL, ms = true}
	g.pipe[.Sky] = make_pipe(d)
	d = {vs = S_WATER_V, fs = S_WATER_F, vu = 1, fsmp = 8, fu = 1, verts = true, pos_only = true, color = SCENE, mrt = true, blend = true, depth = true, write = true, cmp = .GREATER_OR_EQUAL, ms = true}
	g.pipe[.Water] = make_pipe(d)
	d = {vs = S_WIRE_V, fs = S_WIRE_F, vu = 1, fsmp = 8, fu = 1, wire = true, strip = true, color = SCENE, mrt = true, blend = true, depth = true, cmp = .GREATER_OR_EQUAL, ms = true}
	g.pipe[.Wire] = make_pipe(d)
	d.vs, d.fs, d.wire = S_RAIN_V, S_RAIN_F, false
	g.pipe[.Rain] = make_pipe(d)
	d = {vs = S_SHADOW_V, fs = S_SHADOW_F, vu = 2, verts = true, pos_only = true, depth = true, write = true, cmp = .LESS, shadow = true}
	g.pipe[.Shadow] = make_pipe(d)
	d.vs, d.vu, d.inst = S_SHADOW_I, 1, true
	g.pipe[.Shadow_Inst] = make_pipe(d)
	d.vs, d.vsb, d.inst, d.pos_only = S_SHADOW_C, 2, false, false
	g.pipe[.Shadow_Crowd] = make_pipe(d)
	d.vs, d.vsb, d.verts, d.kit = S_SHADOW_K, 0, false, true
	g.pipe[.Shadow_Kit] = make_pipe(d)
	g.pipe[.Shadow_Clear] = make_pipe({vs = S_FULL, fs = S_SHADOW_F, depth = true, write = true, cmp = .ALWAYS})
	g.pipe[.Sky_Lut] = make_pipe({vs = S_FULL, fs = S_LUT, fu = 1, color = HDR})
	g.pipe[.Ao] = make_pipe({vs = S_FULL, fs = S_AO, fsmp = 1, fu = 1, color = .R8G8B8A8_UNORM})
	g.pipe[.Down] = make_pipe({vs = S_FULL, fs = S_DOWN, fsmp = 1, fu = 1, color = HDR})
	g.pipe[.Up_Add] = make_pipe({vs = S_FULL, fs = S_UP, fsmp = 1, fu = 1, color = HDR, add = true})
	g.pipe[.Upscale] = make_pipe({vs = S_FULL, fs = S_UPSCALE, fsmp = 1, fu = 1, color = .R8G8B8A8_UNORM})
	g.pipe[.Sharpen] = make_pipe({vs = S_FULL, fs = S_SHARPEN, fsmp = 1, fu = 1, color = g.out_fmt})
	g.pipe[.Post_Small] = make_pipe({vs = S_FULL, fs = S_POST, fsmp = 5, fu = 2, color = .R8G8B8A8_UNORM})
	g.pipe[.Post] = make_pipe({vs = S_FULL, fs = S_POST, fsmp = 5, fu = 2, color = g.out_fmt})

	g.shadow_tex = tex_make(SHADOW_SIZE, SHADOW_SIZE, DEPTH, {.DEPTH_STENCIL_TARGET, .SAMPLER})
	g.sky = tex_make(256, 128, HDR, {.COLOR_TARGET, .SAMPLER}, 8)
	noise_make()
	leaf_atlas_make()
	w := &world
	g.land = tex_make(u32(w.w), u32(w.h), .R8G8B8A8_UNORM, {.SAMPLER})
	tex_upload(g.land, w.land, u32(w.w), u32(w.h))
	g.height = tex_make(u32(w.w), u32(w.h), ZF, {.SAMPLER})
	tex_upload(g.height, mem.slice_data_cast([]u8, w.hgt), u32(w.w), u32(w.h))
	water_make()
}

// The town seen from above, for the shaders: distance to the road's edge and centre line, light of the street
// lamps, and how much of the sky the buildings around take away. Needs the scenery, so it is made after it.
town_map_build :: proc() {
	w := &world
	n := w.rw * w.rh
	px := make([]u8, n * 4)
	hid, tmp, glow := make([]f32, n), make([]f32, n), make([]f32, n)
	defer { delete(px); delete(hid); delete(tmp); delete(glow) }
	cell :: proc(v, o: f32) -> int { return int((v - o) / world.rcell) }
	for &b, bi in w.bld {
		_, _ = near_building(b.pts[0], 0)
		lo, hi := bld_box[bi][0], bld_box[bi][1]
		for j in max(cell(lo.y, w.z0), 0) ..= min(cell(hi.y, w.z0), w.rh - 1) do for i in max(cell(lo.x, w.x0), 0) ..= min(cell(hi.x, w.x0), w.rw - 1) {
			if polygon_has(b.pts, {w.x0 + f32(i) * w.rcell, w.z0 + f32(j) * w.rcell}) do hid[j * w.rw + i] = 1
		}
	}
	r := max(int(3.2 / w.rcell + .5), 1)
	for _ in 0 ..< 2 { // two box blurs each way
		for j in 0 ..< w.rh { s: f32; row := hid[j * w.rw:][:w.rw]; for i in 0 ..< w.rw + r { if i < w.rw do s += row[i]; if i > 2 * r do s -= row[i - 2 * r - 1]; if i >= r do tmp[j * w.rw + i - r] = s / f32(2 * r + 1) } }
		sum := make([]f32, w.rw, context.temp_allocator)
		for j in 0 ..< w.rh + r do for i in 0 ..< w.rw { if j < w.rh do sum[i] += tmp[j * w.rw + i]; if j > 2 * r do sum[i] -= tmp[(j - 2 * r - 1) * w.rw + i]; if j >= r do hid[(j - r) * w.rw + i] = sum[i] / f32(2 * r + 1) }
	}
	for l in lamps do if !l.always {
		R := int(16 / w.rcell)
		ci, cj := cell(l.pos.x, w.x0), cell(l.pos.z, w.z0)
		for j in max(cj - R, 0) ..= min(cj + R, w.rh - 1) do for i in max(ci - R, 0) ..= min(ci + R, w.rw - 1) {
			d := math.hypot(w.x0 + f32(i) * w.rcell - l.pos.x, w.z0 + f32(j) * w.rcell - l.pos.z)
			glow[j * w.rw + i] += math.pow(1 + d * d / (l.r * l.r / 7.7), -1.5) * smooth(16, 9, d) * min(l.r / 9, 1)
		}
	}
	for k in 0 ..< n { px[k * 4] = w.road[k * 2]; px[k * 4 + 1] = w.road[k * 2 + 1]; px[k * 4 + 2] = u8(min(glow[k], 1) * 255); px[k * 4 + 3] = u8(clamp(hid[k], 0, 1) * 255) }
	gpu.road = tex_make(u32(w.rw), u32(w.rh), .R8G8B8A8_UNORM, {.SAMPLER, .COLOR_TARGET}, 5)
	tex_upload(gpu.road, px, u32(w.rw), u32(w.rh), true)
	lit, top := 0, f32(0)
	for g in glow { if g > .1 do lit += 1; top = max(top, g) }
	fmt.printfln("town map: %d x %d, %.2f m, %d lamps, %d cells lit, peak %.2f, roads %d, parked %d", w.rw, w.rh, w.rcell, len(lamps), lit, top, len(w.roads), len(parked))
}

// Sprays of leaves for the cards of the tree crowns; see shaders/leaf.glsl.
@(private = "file")
leaf_atlas_make :: proc() {
	CELL, W, H :: 128, 1024, 512
	px := make([]u8, W * H * 4)
	defer delete(px)
	Leaf :: struct { c: vec2, ca, sa, tone, nx, ny: f32 }
	for cy in 0 ..< 4 do for cx in 0 ..< 8 {
		r := Rng{u32(cy * 8 + cx) * 7919 + 13}
		needle := cx >= 4
		n: f32 = needle ? 9 : 6
		leaves := make([dynamic]Leaf, 0, 81, context.temp_allocator)
		for y in 0 ..< int(n) do for x in 0 ..< int(n) {
			c := vec2{f32(x) + rr(&r, .1, .9), f32(y) + rr(&r, .1, .9)}
			a := rnd(&r) * math.TAU
			l := Leaf{c, math.cos(a), math.sin(a), rnd(&r), rnd(&r), rnd(&r)}
			if linalg.length(c / n - .5) < .46 do append(&leaves, l)
		}
		for j in 0 ..< CELL do for i in 0 ..< CELL {
			g := vec2{f32(i) + .5, f32(j) + .5} / CELL * n
			best: f32
			tone, nx, ny: f32 = .5, .5, .5
			for l in leaves {
				e := g - l.c
				if abs(e.x) > 1.3 || abs(e.y) > 1.3 do continue
				d := vec2{e.x * l.ca + e.y * l.sa, -e.x * l.sa + e.y * l.ca}
				if needle do d *= {.75, 3.2}
				m := smooth(.62 + n / CELL, .62 - n / CELL, math.hypot(d.x * .85, d.y * 1.7 + d.x * d.x * .5))
				if m > best { best = m; tone = l.tone * .7 + (d.y > 0 ? .3 : 0); nx, ny = l.nx, l.ny }
			}
			k := ((cy * CELL + j) * W + cx * CELL + i) * 4
			px[k] = u8(best * 255); px[k + 1] = u8(tone * 255); px[k + 2] = u8(nx * 255); px[k + 3] = u8(ny * 255)
		}
	}
	gpu.leaf = tex_make(W, H, .R8G8B8A8_UNORM, {.SAMPLER, .COLOR_TARGET}, 5)
	tex_upload(gpu.leaf, px, W, H, true)
}

NOISE_N :: 512
noise_fill :: proc() {
	N :: NOISE_N
	px := make([]u8, N * N * 4)
	noise_px = px
	lat :: proc(x, y, per, seed: int) -> f32 { // periodic lattice value
		h := u32((x %% per) * 374761393 + (y %% per) * 668265263 + seed * 1274126177)
		h = (h ~ (h >> 13)) * 1274126177
		return f32((h ~ (h >> 16)) & 0xffff) / 65535
	}
	val :: proc(u, v: f32, per, seed: int) -> f32 {
		x, y := int(math.floor(u)), int(math.floor(v))
		fx, fy := u - f32(x), v - f32(y)
		fx = fx * fx * fx * (fx * (fx * 6 - 15) + 10); fy = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
		return math.lerp(math.lerp(lat(x, y, per, seed), lat(x + 1, y, per, seed), fx), math.lerp(lat(x, y + 1, per, seed), lat(x + 1, y + 1, per, seed), fx), fy)
	}
	for y in 0 ..< N do for x in 0 ..< N {
		u, v := f32(x) / N, f32(y) / N
		f, g_, a: f32 = 0, 0, 0.5
		for o in 0 ..< 7 { per := 4 << uint(o); f += a * val(u * f32(per), v * f32(per), per, o); a *= 0.5 }
		a = 0.55
		for o in 0 ..< 3 { per := 64 << uint(o); g_ += a * val(u * f32(per), v * f32(per), per, 20 + o); a *= 0.55 }
		best: f32 = 9 // rounded cells, for ballast
		C :: 40
		cx, cy := int(u * C), int(v * C)
		id: f32
		for j in cy - 1 ..= cy + 1 do for i in cx - 1 ..= cx + 1 {
			px_, py_ := f32(i) + lat(i, j, C, 31), f32(j) + lat(i, j, C, 32)
			d := math.hypot(px_ - u * C, py_ - v * C)
			if d < best { best = d; id = lat(i, j, C, 33) }
		}
		k := (y * N + x) * 4
		px[k] = u8(clamp((f - 0.5) * 1.5 + 0.5, 0, 1) * 255)
		px[k + 1] = u8(clamp(g_ / 1.02, 0, 1) * 255)
		px[k + 2] = u8(clamp(1 - best * 1.1, 0, 1) * 255)
		px[k + 3] = u8(id * 255)
	}
}
@(private = "file")
noise_make :: proc() {
	noise_fill()
	N :: u32(NOISE_N)
	px := noise_px
	gpu.noise = tex_make(N, N, .R8G8B8A8_UNORM, {.SAMPLER, .COLOR_TARGET}, mips_for(N, N))
	tex_upload(gpu.noise, px, N, N, true)
}

@(private = "file")
water_make :: proc() { // polar grid, dense near the camera, out to the horizon
	RINGS, SEG :: 110, 160
	v := make([]Vertex, (RINGS + 1) * (SEG + 1), context.temp_allocator)
	ix := make([dynamic]u32, 0, RINGS * SEG * 6, context.temp_allocator)
	for r in 0 ..= RINGS do for s in 0 ..= SEG {
		d := 1.5 * (math.pow(f32(1.082), f32(r)) - 1) * 4
		a := f32(s) / SEG * math.TAU
		v[r * (SEG + 1) + s].pos = {math.cos(a) * d, 0, math.sin(a) * d}
		if r < RINGS && s < SEG {
			k := u32(r * (SEG + 1) + s)
			append(&ix, k, k + 1, k + SEG + 2, k, k + SEG + 2, k + SEG + 1)
		}
	}
	gpu.water_vb = buf_make(raw_data(v), len(v) * size_of(Vertex), {.VERTEX})
	gpu.water_ib = buf_make(raw_data(ix), len(ix) * 4, {.INDEX})
	gpu.water_n = u32(len(ix))
}

// Output size, and the share of it that is drawn.
targets_resize :: proc(ow, oh: u32, scale: f32 = 1) {
	w, h := max(u32(f32(ow) * scale + .5), 8), max(u32(f32(oh) * scale + .5), 8)
	g := &gpu
	if g.w == w && g.h == h && g.ow == ow && g.oh == oh do return
	for t in ([]^^sdl.GPUTexture{&g.ms_col, &g.ms_z, &g.ms_depth, &g.col, &g.z, &g.ao, &g.ldr, &g.big}) do if t^ != nil { sdl.ReleaseGPUTexture(g.dev, t^); t^ = nil }
	for &t in g.bloom do if t != nil { sdl.ReleaseGPUTexture(g.dev, t); t = nil }
	g.w, g.h, g.ow, g.oh = w, h, ow, oh
	if scale < 1 { g.ldr = tex_make(w, h, .R8G8B8A8_UNORM, {.COLOR_TARGET, .SAMPLER}); g.big = tex_make(ow, oh, .R8G8B8A8_UNORM, {.COLOR_TARGET, .SAMPLER}) }
	if g.msaa != ._1 {
		g.ms_col, g.ms_z = tex_make(w, h, SCENE, {.COLOR_TARGET}, 1, g.msaa), tex_make(w, h, DIST, {.COLOR_TARGET}, 1, g.msaa)
	}
	g.ms_depth = tex_make(w, h, DEPTH, {.DEPTH_STENCIL_TARGET}, 1, g.msaa)
	g.col, g.z = tex_make(w, h, SCENE, {.COLOR_TARGET, .SAMPLER}), tex_make(w, h, DIST, {.COLOR_TARGET, .SAMPLER})
	g.ao = tex_make(max(w / 2, 1), max(h / 2, 1), .R8G8B8A8_UNORM, {.COLOR_TARGET, .SAMPLER})
	for &t, i in g.bloom do t = tex_make(max(w >> uint(i + 1), 1), max(h >> uint(i + 1), 1), HDR, {.COLOR_TARGET, .SAMPLER})
}

View :: struct {
	pos, dir, up:     vec3,
	fov:              f32, // vertical, radians
	near:             f32,
	cab:              bool,
	rain_glass, fade, sat, wiper: f32,
}

@(private = "file")
planes_of :: proc(v: View, aspect: f32) -> (p: [5]vec4) {
	f := linalg.normalize(v.dir); r := linalg.normalize(linalg.cross(f, v.up)); u := linalg.cross(r, f)
	ty := math.tan(v.fov / 2); tx := ty * aspect
	n := [5]vec3{f, linalg.normalize(f * tx + r), linalg.normalize(f * tx - r), linalg.normalize(f * ty + u), linalg.normalize(f * ty - u)}
	for k, i in n do p[i] = {k.x, k.y, k.z, -linalg.dot(k, v.pos)}
	return
}
@(private = "file")
visible :: proc(p: []vec4, lo, hi: vec3) -> bool {
	for k in p {
		q := vec3{k.x > 0 ? hi.x : lo.x, k.y > 0 ? hi.y : lo.y, k.z > 0 ? hi.z : lo.z}
		if linalg.dot(k.xyz, q) + k.w < 0 do return false
	}
	return true
}
box_dist :: proc(p, lo, hi: vec3) -> f32 {
	d := vec3{max(lo.x - p.x, 0, p.x - hi.x), 0, max(lo.z - p.z, 0, p.z - hi.z)}
	return linalg.length(d)
}

push_draw :: proc(m: Mesh, model: mat4, tint: vec3 = 1, par: vec4 = 0, shadow := true) { append(&gpu.draws, Draw{m, model, tint, par, shadow, false}) }
push_caster :: proc(m: Mesh, model: mat4) { append(&gpu.draws, Draw{m, model, 1, 0, true, true}) }

CASCADE_R := [3]f32{16, 70, 330}
CASCADE_CAB := [3]f32{3.2, 60, 330} // sharp shadows on the desk

// Fills the camera and shadow part of the frame block and renders everything into `out`.
render_world :: proc(cmdp: ^^sdl.GPUCommandBuffer, f: ^Frame_U, v: View, out: ^sdl.GPUTexture, shadows: bool) {
	g := &gpu
	cmd := cmdp^
	prof_mark(cmdp, .Upload); cmd = cmdp^
	conceal_begin(v.pos)
	aspect := f32(g.w) / f32(g.h)
	fw := linalg.normalize(v.dir)
	r := linalg.normalize(linalg.cross(fw, v.up))
	u := linalg.cross(r, fw)
	ty := math.tan(v.fov / 2)
	tx := ty * aspect
	f.vp = mat4{r.x / tx, r.y / tx, r.z / tx, 0, u.x / ty, u.y / ty, u.z / ty, 0, 0, 0, 0, v.near, fw.x, fw.y, fw.z, 0}
	f.cam.xyz = v.pos
	f.right = {r.x, r.y, r.z, tx}
	f.up = {u.x, u.y, u.z, ty}
	f.fwd.xyz = fw
	f.misc.xy = {f32(g.w), f32(g.h)}
	w := &world
	f.maprect = {w.x0 - w.cell / 2, w.z0 - w.cell / 2, f32(w.w) * w.cell, f32(w.h) * w.cell}
	g.drawn_tris = 0
	g.tris = 0

	crowd_upload(cmd)
	// ---- sky lookup
	{
		ct := sdl.GPUColorTargetInfo{texture = g.sky, load_op = .DONT_CARE, store_op = .STORE, cycle = true}
		p := sdl.BeginGPURenderPass(cmd, &ct, 1, nil)
		sdl.BindGPUGraphicsPipeline(p, g.pipe[.Sky_Lut])
		sdl.PushGPUFragmentUniformData(cmd, 0, f, size_of(Frame_U))
		sdl.DrawGPUPrimitives(p, 3, 1, 0, 0)
		sdl.EndGPURenderPass(p)
		sdl.GenerateMipmapsForGPUTexture(cmd, g.sky)
	}
	prof_mark(cmdp, .Sky); cmd = cmdp^
	bind_geo :: proc(p: ^sdl.GPURenderPass) {
		b := sdl.GPUBufferBinding{buffer = gpu.vb}
		sdl.BindGPUVertexBuffers(p, 0, &b, 1)
		sdl.BindGPUIndexBuffer(p, {buffer = gpu.ib}, ._32BIT)
	}
	draw_range :: proc(p: ^sdl.GPURenderPass, q: Range, n: u32 = 1, first_inst: u32 = 0) {
		if q.count == 0 do return
		sdl.DrawGPUIndexedPrimitives(p, q.count, n, q.first, 0, first_inst)
		gpu.drawn_tris += q.count / 3 * n
		gpu.tris[gpu.tk] += q.count / 3 * n
	}
	draw_kits :: proc(p: ^sdl.GPURenderPass, pl: []vec4, eye: vec3, far: f32, casting := true) {
		b := sdl.GPUBufferBinding{buffer = gpu.kits}
		sdl.BindGPUVertexBuffers(p, 0, &b, 1)
		for &k in gpu.kit_cells do if box_dist(eye, k.lo, k.hi) < far && visible(pl, k.lo, k.hi) && (casting || !concealed(k.lo, k.hi)) {
			sdl.DrawGPUPrimitives(p, 18, k.rng.count, 0, k.rng.first)
			gpu.drawn_tris += k.rng.count * 6
			gpu.tris[gpu.tk] += k.rng.count * 6
		}
	}
	still := Obj_U{model = translate(-v.pos), tint = 1}

	// ---- shadow cascades, one quadrant each. The far one starts 100 m away, where a texel is a third of a metre:
	// it is drawn every third frame, and between times read with the matrix it was drawn with.
	{
		far_ctr := v.pos + fw * CASCADE_R[2] * .72
		keep := shadows && g.far_age > 0 && g.far_age < 3 && linalg.length(far_ctr - g.far_ctr) < 12 && linalg.dot(f.sun.xyz, g.far_sun) > .99999
		if !keep && shadows do g.far_ctr, g.far_sun = far_ctr, f.sun.xyz
		defer g.far_age = !shadows ? 0 : keep ? g.far_age + 1 : 1
		dt := sdl.GPUDepthStencilTargetInfo{texture = g.shadow_tex, clear_depth = 1, load_op = g.far_age == 0 ? .CLEAR : .LOAD, store_op = .STORE, stencil_load_op = .DONT_CARE, stencil_store_op = .DONT_CARE}
		p := sdl.BeginGPURenderPass(cmd, nil, 0, &dt)
		l := f.sun.xyz
		ls, lt := basis(l)
		for c in 0 ..< 3 {
			if c == 2 && keep { f.shadow[2] = g.far_m * translate(v.pos - g.far_pos); continue }
			R := v.cab ? CASCADE_CAB[c] : CASCADE_R[c]
			ctr := v.pos + fw * R * (c == 0 ? 0.55 : 0.72)
			texel := 2 * R / (SHADOW_SIZE / 2)
			a, b := linalg.dot(ctr, ls), linalg.dot(ctr, lt) // snap to texels so shadows do not crawl
			ctr += ls * (math.floor(a / texel) * texel - a) + lt * (math.floor(b / texel) * texel - b)
			o := ctr - v.pos
			D: f32 = 500
			m := mat4{ls.x / R, ls.y / R, ls.z / R, -linalg.dot(ls, o) / R, lt.x / R, lt.y / R, lt.z / R, -linalg.dot(lt, o) / R, -l.x / (2 * D), -l.y / (2 * D), -l.z / (2 * D), linalg.dot(l, o) / (2 * D) + 0.5, 0, 0, 0, 1}
			qx, qy := f32(c & 1) * 0.5, f32(c >> 1) * 0.5
			f.shadow[c] = mat4{0.25, 0, 0, qx + 0.25, 0, -0.25, 0, qy + 0.25, 0, 0, 1, 0, 0, 0, 0, 1} * m
			if !shadows do continue
			if c == 2 do g.far_m, g.far_pos = f.shadow[2], v.pos
			sdl.SetGPUViewport(p, {qx * SHADOW_SIZE, qy * SHADOW_SIZE, SHADOW_SIZE / 2, SHADOW_SIZE / 2, 1, 1})
			sdl.SetGPUScissor(p, {i32(qx * SHADOW_SIZE), i32(qy * SHADOW_SIZE), SHADOW_SIZE / 2, SHADOW_SIZE / 2})
			sdl.BindGPUGraphicsPipeline(p, g.pipe[.Shadow_Clear])
			sdl.DrawGPUPrimitives(p, 3, 1, 0, 0)
			sdl.SetGPUViewport(p, {qx * SHADOW_SIZE, qy * SHADOW_SIZE, SHADOW_SIZE / 2, SHADOW_SIZE / 2, 0, 1})
			pl := [4]vec4{}
			for s, i in ([4]vec3{ls, -ls, lt, -lt}) do pl[i] = {s.x, s.y, s.z, R - linalg.dot(s, ctr)}
			su := struct { m: mat4, cam, dir: vec4 }{m, {v.pos.x, v.pos.y, v.pos.z, 0}, {l.x, l.y, l.z, 0}}
			sdl.BindGPUGraphicsPipeline(p, g.pipe[.Shadow])
			bind_geo(p)
			sdl.PushGPUVertexUniformData(cmd, 0, &su, size_of(su))
			sdl.PushGPUVertexUniformData(cmd, 1, &still, size_of(Obj_U))
			g.tk = c
			for &k in g.chunks do if visible(pl[:], k.lo, k.hi) {
				draw_range(p, k.rng[.Far])
				if c < 2 do draw_range(p, k.rng[.Near])
			}
			g.tk = 6
			for &d in g.draws {
				if !d.shadow do continue
				o3 := vec3{d.model[0, 3], d.model[1, 3], d.model[2, 3]}
				if !visible(pl[:], o3 - d.m.r, o3 + d.m.r) do continue
				ob := Obj_U{model = translate(-v.pos) * d.model}
				sdl.PushGPUVertexUniformData(cmd, 1, &ob, size_of(Obj_U))
				draw_range(p, d.m.solid)
			}
			if c < 2 {
				sdl.BindGPUGraphicsPipeline(p, g.pipe[.Shadow_Crowd])
				bind_geo(p)
				crowd_render(p, true)
				sdl.BindGPUGraphicsPipeline(p, g.pipe[.Shadow_Kit])
				draw_kits(p, pl[:], v.pos, KIT_SHADOW_DIST)
			}
			g.tk = 3 + c
			sdl.BindGPUGraphicsPipeline(p, g.pipe[.Shadow_Inst])
			bind_geo(p)
			ib := sdl.GPUBufferBinding{buffer = g.inst}
			sdl.BindGPUVertexBuffers(p, 1, &ib, 1)
			for &k in g.trees do if visible(pl[:], k.lo, k.hi) do for q, i in k.kind do draw_range(p, g.tree_mesh[i][c < 2 ? 2 : 3].solid, q.count, q.first)
		}
		sdl.EndGPURenderPass(p)
	}

	prof_mark(cmdp, .Shadow); cmd = cmdp^
	// ---- world
	ct: [2]sdl.GPUColorTargetInfo
	ct[0] = {texture = g.col, load_op = .DONT_CARE, store_op = .STORE, cycle = true}
	ct[1] = {texture = g.z, clear_color = {}, load_op = .CLEAR, store_op = .STORE, cycle = true}
	if g.msaa != ._1 {
		ct[0] = {texture = g.ms_col, load_op = .DONT_CARE, store_op = .RESOLVE, resolve_texture = g.col, cycle = true, cycle_resolve_texture = true}
		ct[1] = {texture = g.ms_z, clear_color = {}, load_op = .CLEAR, store_op = .RESOLVE, resolve_texture = g.z, cycle = true, cycle_resolve_texture = true}
	}
	dt := sdl.GPUDepthStencilTargetInfo{texture = g.ms_depth, clear_depth = 0, load_op = .CLEAR, store_op = .DONT_CARE, stencil_load_op = .DONT_CARE, stencil_store_op = .DONT_CARE, cycle = true}
	p := sdl.BeginGPURenderPass(cmd, &ct[0], 2, &dt)
	pl := planes_of(v, aspect)
	bind_env :: proc(p: ^sdl.GPURenderPass) {
		g := &gpu
		b := [8]sdl.GPUTextureSamplerBinding{{g.shadow_tex, g.s_cmp}, {g.sky, g.s_sky}, {g.noise, g.s_rep}, {g.sign, g.s_aniso}, {g.land, g.s_lin}, {g.road, g.s_aniso}, {g.height, g.s_lin}, {g.horizon, g.s_lin}}
		sdl.BindGPUFragmentSamplers(p, 0, &b[0], 8)
	}
	sdl.PushGPUVertexUniformData(cmd, 0, f, size_of(Frame_U))
	sdl.PushGPUFragmentUniformData(cmd, 0, f, size_of(Frame_U))
	put :: proc(cmd: ^sdl.GPUCommandBuffer, p: ^sdl.GPURenderPass, d: ^Draw, v: View, glass: bool) {
		ob := Obj_U{model = translate(-v.pos) * d.model, tint = {d.tint.x * d.tint.x, d.tint.y * d.tint.y, d.tint.z * d.tint.z, 1}, par = d.par}
		sdl.PushGPUVertexUniformData(cmd, 1, &ob, size_of(Obj_U))
		draw_range(p, glass ? d.m.glass : d.m.solid)
	}
	seen :: proc(d: ^Draw, pl: []vec4) -> bool { o := vec3{d.model[0, 3], d.model[1, 3], d.model[2, 3]}; return visible(pl, o - d.m.r, o + d.m.r) && (d.m.r > 5 || !concealed(o - d.m.r, o + d.m.r)) }
	g.tk = 9
	for pipe in ([]Pipe{.Blind, .Moving}) { // depth first: a train hides most of its own inside
		sdl.BindGPUGraphicsPipeline(p, g.pipe[pipe])
		bind_env(p)
		bind_geo(p)
		if .Moving not_in g.skip do for &d in g.draws do if !d.hidden && seen(&d, pl[:]) do put(cmd, p, &d, v, false)
	}
	if .Crowd not_in g.skip do for pipe in ([]Pipe{.Crowd_Z, .Crowd}) {
		sdl.BindGPUGraphicsPipeline(p, g.pipe[pipe])
		bind_env(p)
		bind_geo(p)
		crowd_render(p, false)
	}
	sdl.BindGPUGraphicsPipeline(p, g.pipe[.World])
	bind_env(p)
	bind_geo(p)
	sdl.PushGPUVertexUniformData(cmd, 1, &still, size_of(Obj_U))
	g.tk = 7
	order := make([dynamic][2]f32, 0, len(g.chunks), context.temp_allocator) // near to far for early z
	for &k, i in g.chunks do if visible(pl[:], k.lo, k.hi) && !concealed(k.lo, k.hi) do append(&order, [2]f32{box_dist(v.pos, k.lo, k.hi), f32(i)})
	sort_pairs(order[:])
	if .Town not_in g.skip { // depth first here too: streets hide most of what is behind them
		sdl.BindGPUGraphicsPipeline(p, g.pipe[.Blind])
		bind_env(p)
		bind_geo(p)
		for o in order do if o.x < 60 { k := &g.chunks[int(o.y)]; draw_range(p, k.rng[.Far]); draw_range(p, k.rng[.Near]) }
		sdl.BindGPUGraphicsPipeline(p, g.pipe[.World])
		bind_env(p)
		bind_geo(p)
	}
	if .Town not_in g.skip do for o in order {
		k := &g.chunks[int(o.y)]
		draw_range(p, k.rng[.Far])
		if o.x < NEAR_DIST do draw_range(p, k.rng[.Near])
	}
	sdl.BindGPUGraphicsPipeline(p, g.pipe[.Kit])
	bind_env(p)
	if .Kits not_in g.skip do draw_kits(p, pl[:], v.pos, KIT_DIST, false)
	g.tk = 8
	ib := sdl.GPUBufferBinding{buffer = g.inst}
	if .Trees not_in g.skip do for pipe in ([]Pipe{.Leaf_Z, .Inst}) {
	sdl.BindGPUGraphicsPipeline(p, g.pipe[pipe])
	bind_env(p)
	{ b := sdl.GPUTextureSamplerBinding{g.leaf, g.s_lin}; sdl.BindGPUFragmentSamplers(p, 3, &b, 1) }
	bind_geo(p)
	sdl.BindGPUVertexBuffers(p, 1, &ib, 1)
	for &k in g.trees do if visible(pl[:], k.lo, k.hi) && !concealed(k.lo, k.hi) {
		dist := box_dist(v.pos, k.lo, k.hi)
		lod := dist < 62 ? 0 : dist < 170 ? 1 : dist < 520 ? 3 : 4
		for q, i in k.kind do draw_range(p, g.tree_mesh[i][lod].solid, q.count, q.first)
	}
	}
	sdl.BindGPUGraphicsPipeline(p, g.pipe[.Strewn])
	bind_env(p)
	if .Strewn not_in g.skip do for &k in g.strew { // thinner with distance; what is left out has already shrunk
		dist := box_dist(v.pos, k.lo, k.hi)
		if dist > 70 || abs(v.pos.y - k.hi.y) > 60 || !visible(pl[:], k.lo, k.hi) || concealed(k.lo, k.hi) do continue
		for q, i in k.rng do if dist < STREWN_REACH[i] do draw_range(p, g.strewn[i].solid, u32(f32(q.count) * clamp(1.25 - dist / STREWN_REACH[i], .2, 1)), q.first)
	}
	sdl.BindGPUGraphicsPipeline(p, g.pipe[.Sky])
	bind_env(p)
	if .Sky not_in g.skip do sdl.DrawGPUPrimitives(p, 3, 1, 0, 0)
	sdl.BindGPUGraphicsPipeline(p, g.pipe[.Water])
	bind_env(p)
	wb := sdl.GPUBufferBinding{buffer = g.water_vb}
	sdl.BindGPUVertexBuffers(p, 0, &wb, 1)
	sdl.BindGPUIndexBuffer(p, {buffer = g.water_ib}, ._32BIT)
	if .Water not_in g.skip do sdl.DrawGPUIndexedPrimitives(p, g.water_n, 1, 0, 0, 0)
	sdl.BindGPUGraphicsPipeline(p, g.pipe[.Wire])
	bind_env(p)
	wb = {buffer = g.wires}
	sdl.BindGPUVertexBuffers(p, 0, &wb, 1)
	if .Wires not_in g.skip do for &k in g.wire_chunks do if box_dist(v.pos, k.lo, k.hi) < 420 && visible(pl[:], k.lo, k.hi) do sdl.DrawGPUPrimitives(p, 4, k.rng.count, 0, k.rng.first)
	sdl.BindGPUGraphicsPipeline(p, g.pipe[.Glass])
	bind_env(p)
	bind_geo(p)
	if .Glass not_in g.skip do for &d in g.draws do if !d.hidden && d.m.glass.count > 0 && seen(&d, pl[:]) do put(cmd, p, &d, v, true)
	if f.wx.x > 0.02 && .Rain not_in g.skip {
		sdl.BindGPUGraphicsPipeline(p, g.pipe[.Rain])
		bind_env(p)
		sdl.DrawGPUPrimitives(p, 4, 9000, 0, 0)
	}
	sdl.EndGPURenderPass(p)

	prof_mark(cmdp, .World); cmd = cmdp^
	// ---- ambient occlusion + god rays (half resolution)
	pass :: proc(cmd: ^sdl.GPUCommandBuffer, t: ^sdl.GPUTexture, pipe: Pipe, src: ^sdl.GPUTexture, smp: ^sdl.GPUSampler, u: rawptr, n: u32, load := false) {
		c := sdl.GPUColorTargetInfo{texture = t, load_op = load ? .LOAD : .DONT_CARE, store_op = .STORE, cycle = !load}
		p := sdl.BeginGPURenderPass(cmd, &c, 1, nil)
		sdl.BindGPUGraphicsPipeline(p, gpu.pipe[pipe])
		b := sdl.GPUTextureSamplerBinding{src, smp}
		sdl.BindGPUFragmentSamplers(p, 0, &b, 1)
		sdl.PushGPUFragmentUniformData(cmd, 0, u, n)
		sdl.DrawGPUPrimitives(p, 3, 1, 0, 0)
		sdl.EndGPURenderPass(p)
	}
	s := f.truesun.xyz
	sz := linalg.dot(s, fw)
	au := [3]vec4{{tx, ty, 1 / f32(g.w), 1 / f32(g.h)}, {0.5 + 0.5 * linalg.dot(s, r) / max(sz, 0.01) / tx, 0.5 - 0.5 * linalg.dot(s, u) / max(sz, 0.01) / ty, sz > 0.05 && s.y > -0.02 ? 1 : 0, 0}, {linalg.dot(f.sun.xyz, r), linalg.dot(f.sun.xyz, u), linalg.dot(f.sun.xyz, fw), v.cab ? 1 : 0}}
	pass(cmd, g.ao, .Ao, g.z, g.s_near, &au, size_of(au))
	prof_mark(cmdp, .Ao); cmd = cmdp^
	// ---- bloom
	for i in 0 ..< BLOOM_LEVELS {
		k := uint(i)
		pu := vec4{0.75 / f32(max(g.w >> k, 1)), 0.75 / f32(max(g.h >> k, 1)), i == 0 ? 1 : 0, f.fwd.w}
		pass(cmd, g.bloom[i], .Down, i == 0 ? g.col : g.bloom[i - 1], g.s_lin, &pu, 16)
	}
	for i := BLOOM_LEVELS - 2; i >= 0; i -= 1 {
		k := uint(i + 2)
		pu := vec4{1 / f32(max(g.w >> k, 1)), 1 / f32(max(g.h >> k, 1)), 0, 0}
		pass(cmd, g.bloom[i], .Up_Add, g.bloom[i + 1], g.s_lin, &pu, 16, true)
	}
	prof_mark(cmdp, .Bloom); cmd = cmdp^
	// ---- final grade, and the way up to full size
	small := g.ldr != nil
	c := sdl.GPUColorTargetInfo{texture = small ? g.ldr : out, load_op = .DONT_CARE, store_op = .STORE, cycle = small}
	p = sdl.BeginGPURenderPass(cmd, &c, 1, nil)
	sdl.BindGPUGraphicsPipeline(p, g.pipe[small ? .Post_Small : .Post])
	b := [5]sdl.GPUTextureSamplerBinding{{g.col, g.s_lin}, {g.z, g.s_near}, {g.ao, g.s_lin}, {g.bloom[0], g.s_lin}, {g.noise, g.s_rep}}
	sdl.BindGPUFragmentSamplers(p, 0, &b[0], 5)
	sdl.PushGPUFragmentUniformData(cmd, 0, f, size_of(Frame_U))
	qu := [2]vec4{{v.rain_glass, 0, v.fade, v.sat}, {v.wiper, small ? 0 : .012, small ? 0 : .22, 0}}
	sdl.PushGPUFragmentUniformData(cmd, 1, &qu, size_of(qu))
	sdl.DrawGPUPrimitives(p, 3, 1, 0, 0)
	sdl.EndGPURenderPass(p)
	if small {
		su := vec4{.45, .012, f.cam.w, 0}
		pass(cmd, g.big, .Upscale, g.ldr, g.s_near, &su, 16)
		pass(cmd, out, .Sharpen, g.big, g.s_near, &su, 16, true)
	}
	prof_mark(cmdp, .Post)
	clear(&g.draws)
}

sort_pairs :: proc(a: [][2]f32) { slice.sort_by(a, proc(p, q: [2]f32) -> bool { return p.x < q.x }) }
