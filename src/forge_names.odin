// Short names for the modelling framework, so world code reads without a prefix.
package enoden

import "../forge"

Bake :: forge.Bake
Band :: forge.Band
Builder :: forge.Builder
Mat :: forge.Mat
RR :: forge.RR
Rng :: forge.Rng
Smap :: forge.Smap
Vertex :: forge.Vertex
bake_all :: forge.bake_all
basis :: forge.basis
bend :: forge.bend
box :: forge.box
box2 :: forge.box2
builder_free :: forge.builder_free
builder_make :: forge.builder_make
coil :: forge.coil
damp :: forge.damp
ear_clip :: forge.ear_clip
frame_mat :: forge.frame_mat
gasket :: forge.gasket
hash1 :: forge.hash1
lathe :: forge.lathe
mat4 :: forge.mat4
normal_of :: forge.normal_of
pane :: forge.pane
panel :: forge.panel
pen :: forge.pen
pipe :: forge.pipe
quad :: forge.quad
quad_n :: forge.quad_n
rbox :: forge.rbox
rbox2 :: forge.rbox2
reveal :: forge.reveal
rnd :: forge.rnd
rod :: forge.rod
rot_x :: forge.rot_x
rot_y :: forge.rot_y
rot_z :: forge.rot_z
rr :: forge.rr
rr_grow :: forge.rr_grow
rr_path :: forge.rr_path
rr_sdf :: forge.rr_sdf
scale_m :: forge.scale_m
screw :: forge.screw
skin :: forge.skin
Surface :: forge.Surface
smap :: forge.smap
smooth :: forge.smooth
sphere :: forge.sphere
translate :: forge.translate
tri :: forge.tri
trim :: forge.trim
tube :: forge.tube
vec2 :: forge.vec2
vec3 :: forge.vec3
vec4 :: forge.vec4
vert :: forge.vert
decal :: proc(b: ^Builder, m: Smap, key: string, u, v, w, h, off: f32, lit: f32 = 0, sub: u8 = 0) { forge.decal(b, m, sign_uv(key), u, v, w, h, off, lit, sub) }
Range :: forge.Range
Mesh :: forge.Mesh
