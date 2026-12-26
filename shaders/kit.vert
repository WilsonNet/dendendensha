#version 450
#define FSET 1
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
#include "kit.glsl"
layout(location = 0) out vec3 vRel; layout(location = 1) out vec3 vN; layout(location = 2) out vec4 vCol;
layout(location = 3) out vec2 vUV; layout(location = 4) flat out uvec4 vMat; layout(location = 5) out vec3 vObj; layout(location = 6) flat out vec4 vPar;
invariant gl_Position;              // the depth pass and the shading pass must agree to the last bit
void main() {
    vec3 q = kitCorner(cam.xyz - kPos.xyz, false, vN, vUV); vRel = q + kPos.xyz - cam.xyz; vObj = q; vPar = vec4(0);
    vCol = unpackUnorm4x8(kDat.z); vMat = uvec4(kDat.w & 255u, kDat.w >> 8 & 255u, kDat.w >> 16 & 255u, 0u);
    gl_Position = vp * vec4(vRel, 1.0);
}
