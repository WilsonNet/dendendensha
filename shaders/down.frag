#version 450
layout(location = 0) in vec2 uv; layout(location = 0) out vec4 o; layout(set = 2, binding = 0) uniform sampler2D t;
layout(std140, set = 3, binding = 0) uniform U { vec4 p; };   // texel xy, first pass flag, exposure
void main() { vec3 s = vec3(0); const vec2 K[5] = vec2[](vec2(0), vec2(-1), vec2(1, -1), vec2(-1, 1), vec2(1));
    float w = 0.0; for (int i = 0; i < 5; i++) { vec3 c = textureLod(t, uv + K[i] * p.xy, 0.0).rgb; float k = i == 0 ? 2.0 : 1.0; if (p.z > .5) { c = min(c * p.w, vec3(40.0)); float l = max(c.r, max(c.g, c.b)); c *= smoothstep(.9, 2.6, l); k /= 1.0 + l * .4; } s += c * k; w += k; } o = vec4(s / w, 1); }
