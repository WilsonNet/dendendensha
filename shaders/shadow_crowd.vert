#version 450
#extension GL_GOOGLE_include_directive : require
#include "crowd.glsl"
layout(location = 0) in vec3 aPos; layout(location = 3) in vec2 aUV;
layout(std140, set = 1, binding = 0) uniform S { mat4 lvp; vec4 scam; };
void main() {
    vec4 a, b, c, p = vec4(aPos, 1.0); bones(ids[gl_InstanceIndex] * STRIDE, aUV, a, b, c);
    gl_Position = lvp * vec4(dot(a, p), dot(b, p), dot(c, p), 1.0);
}
