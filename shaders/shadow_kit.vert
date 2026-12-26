#version 450
#extension GL_GOOGLE_include_directive : require
#include "kit.glsl"
layout(std140, set = 1, binding = 0) uniform S { mat4 lvp; vec4 scam; vec4 sdir; };
void main() { vec3 n; vec2 uv; gl_Position = lvp * vec4(kitCorner(sdir.xyz, true, n, uv) + kPos.xyz - scam.xyz, 1.0); }
