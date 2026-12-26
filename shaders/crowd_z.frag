#version 450
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
// Depth of the people first, less what person() in world.frag cuts away: those fading in or out, and coats worn open.
layout(location = 3) in vec2 vUV; layout(location = 4) flat in uvec4 vMat; layout(location = 5) in vec3 vObj;
layout(location = 0) out vec4 oCol; layout(location = 1) out float oDepth;
void main() {
    vec3 oN = normalize(cross(dFdx(vObj), dFdy(vObj)) + 1e-12);
    if (vUV.y < .99 && h12(floor(gl_FragCoord.xy)) > vUV.y) discard;
    if (vMat.x == 31u && vMat.y == 9u && vObj.z > .03 && abs(oN.z) > .3 && abs(vObj.x) < .034 + .03 * smoothstep(1.1, 1.40, vObj.y)) discard;
    oCol = vec4(0); oDepth = 0.0;
}
