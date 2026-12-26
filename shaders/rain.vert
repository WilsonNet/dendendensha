#version 450
#define FSET 1
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
layout(location = 0) out float vA;
void main() {
    int id = gl_InstanceIndex; vec3 r = h32(vec2(float(id), 3.7)); vec3 B = vec3(26, 16, 26), vel = vec3(1.2, -9.5 - r.x * 2.0, .6);
    vec3 p = mod(r * B + vel * cam.w - cam.xyz, B) - B * .5; float e = float(gl_VertexIndex & 1), s = float(gl_VertexIndex >> 1) * 2.0 - 1.0;
    vec3 t = normalize(vel), side = normalize(cross(t, p)); p += t * e * .55 + side * s * .0035 * max(1.0, length(p) * .25); vA = smoothstep(13.0, 6.0, length(p)) * smoothstep(.8, 2.5, length(p)) * step(float(id), wx.x * 9000.0);
    gl_Position = vA > 0.0 ? vp * vec4(p, 1.0) : vec4(0, 0, -1, 1);
}
