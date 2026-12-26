#version 450
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
#include "lib.frag.glsl"
layout(location = 0) in vec4 vC; layout(location = 1) in vec3 vRel; layout(location = 0) out vec4 o; layout(location = 1) out float z;
void main() { float d = length(vRel); o = vec4(fog(vC.rgb * (skyLod(vec3(0, 1, 0), 5.0) + suncol.rgb * .35), vRel, d), vC.a); z = d; }
