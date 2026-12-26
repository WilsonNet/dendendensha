#version 450
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
layout(set = 2, binding = 2) uniform sampler2D tNoise;
#include "leaf.glsl"
// Depth of the trees first, with their cut-outs; the shading pass then runs only where a leaf is seen.
layout(location = 0) in vec3 vRel; layout(location = 1) in vec3 vN; layout(location = 3) in vec2 vUV; layout(location = 4) flat in uvec4 vMat; layout(location = 5) in vec3 vObj;
layout(location = 0) out vec4 oCol; layout(location = 1) out float oDepth;
void main() {
    int mask = 15; oCol = vec4(0); oDepth = 0.0; vec2 uv = vUV; float k; vec4 t = leafCard(uv, vMat.w, k);
    if (vMat.x == 13u) {
        if (vMat.z == 1u) mask = t.r < .12 ? 0 : (1 << int(t.r * 4.0 + h12(gl_FragCoord.xy) * .9 + .1)) - 1;
        else { float d = length(vRel); vec3 v = -vRel / d, n = normalize(vN); if (coreGone(vObj, n, v, d)) mask = 0; }
    }
    if (mask == 0) discard;
    gl_SampleMask[0] = mask;
}
