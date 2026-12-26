#version 450
#define FSET 1
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
#include "crowd.glsl"
layout(location = 0) in vec3 aPos; layout(location = 1) in vec2 aNrm; layout(location = 2) in vec4 aCol;
layout(location = 3) in vec2 aUV; layout(location = 4) in uvec4 aMat;
layout(location = 0) out vec3 vRel; layout(location = 1) out vec3 vN; layout(location = 2) out vec4 vCol;
layout(location = 3) out vec2 vUV; layout(location = 4) flat out uvec4 vMat; layout(location = 5) out vec3 vObj; layout(location = 6) flat out vec4 vPar;
invariant gl_Position;              // the depth pass and the shading pass must agree to the last bit
void main() {
    vec3 nrm = unoct(aNrm);
    uint o = ids[gl_InstanceIndex] * STRIDE; vec4 a, b, c; bones(o, aUV, a, b, c);
    vec4 p = vec4(aPos, 1.0); vRel = vec3(dot(a, p), dot(b, p), dot(c, p));
    vN = vec3(dot(a.xyz, nrm), dot(b.xyz, nrm), dot(c.xyz, nrm));
    vObj = aPos; vMat = aMat; vCol = aCol;
    if (aMat.w < 8u) { vec4 pal = ppl[o + 69u + aMat.w]; vCol.rgb *= pal.rgb; if (aMat.x == 31u) vMat.z = uint(pal.w + .5); }
    vMat.w = 0u; vPar = ppl[o + 77u]; vUV = ppl[o + 78u].xy;
    gl_Position = vp * vec4(vRel, 1.0);
}
