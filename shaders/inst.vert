#version 450
#define FSET 1
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
layout(location = 0) in vec3 aPos; layout(location = 1) in vec2 aNrm; layout(location = 2) in vec4 aCol;
layout(location = 3) in vec2 aUV; layout(location = 4) in uvec4 aMat;
layout(location = 5) in vec4 iPos;   // xyz, scale
layout(location = 6) in vec4 iPar;   // rotation, height stretch, tint, phase
layout(location = 0) out vec3 vRel; layout(location = 1) out vec3 vN; layout(location = 2) out vec4 vCol;
layout(location = 3) out vec2 vUV; layout(location = 4) flat out uvec4 vMat; layout(location = 5) out vec3 vObj; layout(location = 6) flat out vec4 vPar;
invariant gl_Position;              // the depth pass and the shading pass must agree to the last bit
void main() {
    vec3 nrm = unoct(aNrm);
    float c = cos(iPar.x), s = sin(iPar.x); mat3 r = mat3(c, 0, s, 0, 1, 0, -s, 0, c);
    float fade = 1.0; if (aMat.w == 2u) { float R = float(aMat.y); fade = smoothstep(R, R * .62, length(iPos.xyz - cam.xyz)); }
    vec3 q = r * (aPos * vec3(1, iPar.y, 1)) * iPos.w * fade;
    float bend = aPos.y * aPos.y * (.012 + wx.x * .03);
    q.xz += vec2(sin(cam.w * 1.1 + iPar.w), cos(cam.w * .83 + iPar.w * 1.7)) * bend * iPos.w;
    if (aMat.x == 36u) { vec2 w = iPos.xz * .22 + cam.w * vec2(1.3, .9); q.xz += (vec2(sin(w.x + sin(w.y)), cos(w.y * 1.3)) + .5) * (.10 + wx.x * .16) * aPos.y * aPos.y * iPos.w * fade; }
    q += r * nrm * sin(cam.w * 2.6 + dot(aPos, vec3(5.1, 3.3, 4.7)) + iPar.w) * .012 * iPos.w * float(aMat.x == 13u);
    vRel = q + iPos.xyz - cam.xyz; vN = r * nrm; vObj = aPos * iPos.w; vPar = vec4(iPar.z, iPar.w, 0, 0);
    vCol = aCol; vUV = aUV; vMat = aMat;
    gl_Position = vp * vec4(vRel, 1.0);
}
