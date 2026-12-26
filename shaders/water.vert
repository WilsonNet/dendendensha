#version 450
#define FSET 1
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
layout(location = 0) in vec3 aPos;   // unit disc grid, scaled around the camera
layout(location = 0) out vec3 vRel;
void main() {
    vec2 xz = aPos.xz + floor(cam.xz / 8.0) * 8.0; float d = length(xz - cam.xz), k = exp(-d * .0016), y = 0.0, st = 1.0 + wx.x * 1.3;
    const vec4 W[4] = vec4[](vec4(.12, -.99, 46., .20), vec4(-.35, -.93, 27., .11), vec4(.52, -.85, 15., .055), vec4(-.05, -1., 8.5, .03));
    for (int i = 0; i < 4; i++) { float w = 6.283 / W[i].z; y += W[i].w * st * sin(dot(W[i].xy, xz) * w + cam.w * sqrt(9.8 * w)); }
    vRel = vec3(xz.x, y * k - d * d * 7.8e-8, xz.y) - cam.xyz;
    gl_Position = vp * vec4(vRel, 1.0);
}
