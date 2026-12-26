#version 450
layout(location = 0) in vec2 uv; layout(location = 0) out vec4 o; layout(set = 2, binding = 0) uniform sampler2D t;
layout(std140, set = 3, binding = 0) uniform U { vec4 p; };
void main() { vec3 s = vec3(0); for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) s += textureLod(t, uv + vec2(x, y) * p.xy, 0.0).rgb * float((2 - abs(x)) * (2 - abs(y))); o = vec4(s / 16.0, 1); }
