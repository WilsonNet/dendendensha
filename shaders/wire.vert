#version 450
#define FSET 1
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
// Overhead lines and power lines as camera-facing ribbons, never thinner than a pixel (coverage goes to alpha).
layout(location = 0) in vec4 aA; layout(location = 1) in vec4 aB;   // end points, w = radius / shade
layout(location = 0) out vec4 vC; layout(location = 1) out vec3 vRel;
void main() {
    vec3 a = aA.xyz - cam.xyz, b = aB.xyz - cam.xyz; float e = float(gl_VertexIndex & 1), side = float(gl_VertexIndex >> 1) * 2.0 - 1.0;
    vec3 p = mix(a, b, e), t = normalize(b - a), s = cross(t, p); s = normalize(s + 1e-5); float d = max(dot(p, fwd.xyz), .05), px = d * up.w * 2.0 / misc.y, w = max(aA.w, px * .6);
    vRel = p + s * side * w; vC = vec4(vec3(aB.w), sat(aA.w / w) * smoothstep(420.0, 260.0, length(p))); gl_Position = vp * vec4(vRel, 1.0);
}
