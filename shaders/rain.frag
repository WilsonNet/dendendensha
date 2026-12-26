#version 450
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
#include "lib.frag.glsl"
layout(location = 0) in float vA; layout(location = 0) out vec4 o; layout(location = 1) out float z;
void main() { o = vec4(skyLod(vec3(0, 1, 0), 4.0) * 1.3 + suncol.rgb * .1, vA * .22 * (1.0 - headd.w)); z = 0.0; }
