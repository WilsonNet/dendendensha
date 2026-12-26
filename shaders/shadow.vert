#version 450
layout(location = 0) in vec3 aPos;
layout(std140, set = 1, binding = 0) uniform S { mat4 lvp; vec4 scam; };
layout(std140, set = 1, binding = 1) uniform Obj { mat4 model; vec4 tint; vec4 par; };
void main() { gl_Position = lvp * vec4((model * vec4(aPos, 1.0)).xyz, 1.0); }
