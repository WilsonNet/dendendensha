#version 450
// Enlarges the graded picture with a small Lanczos-like kernel that stretches along edges, without ringing.
layout(location = 0) in vec2 uv; layout(location = 0) out vec4 o;
layout(set = 2, binding = 0) uniform sampler2D tSrc;
float luma(vec3 c) { return dot(c, vec3(.299, .587, .114)); }
float kern(float r2) { r2 = min(r2, 4.0); float w = 1.0 - r2 * .25; w *= w; return (1.0 - r2) * w * w; }
void main() {
    ivec2 sz = textureSize(tSrc, 0), hi = sz - 1; vec2 p = uv * vec2(sz) - .5, f = fract(p); ivec2 b = ivec2(floor(p));
    vec3 c[16]; float l[16];
    for (int i = 0; i < 16; i++) { c[i] = texelFetch(tSrc, clamp(b + ivec2(i & 3, i >> 2) - 1, ivec2(0), hi), 0).rgb; l[i] = luma(c[i]); }
    vec3 J = vec3(0);                                             // structure tensor of the four nearest texels
    for (int k = 0; k < 4; k++) { ivec2 q = ivec2(k & 1, k >> 1); int i = 5 + q.x + q.y * 4; vec2 g = vec2(l[i + 1] - l[i - 1], l[i + 4] - l[i - 4]), m = mix(1.0 - f, f, vec2(q)); J += vec3(g.x * g.x, g.y * g.y, g.x * g.y) * m.x * m.y; }
    float d = J.x - J.y, e = sqrt(d * d + 4.0 * J.z * J.z), coh = e / (J.x + J.y + 1e-3);
    vec2 n = e > 1e-6 ? (d > 0.0 ? vec2(d + e, 2.0 * J.z) : vec2(2.0 * J.z, e - d)) : vec2(1, 0); n = normalize(n + vec2(1e-9, 0));
    float along = mix(1.0, .45, coh * coh);                       // squared scale along the edge: a longer kernel there
    vec3 s = vec3(0); float ws = 0.0;
    for (int i = 0; i < 16; i++) { vec2 r = vec2(i & 3, i >> 2) - 1.0 - f; float x = dot(r, n), y = dot(r, vec2(-n.y, n.x)), w = kern(x * x + y * y * along); s += c[i] * w; ws += w; }
    o = vec4(clamp(s / ws, min(min(c[5], c[6]), min(c[9], c[10])), max(max(c[5], c[6]), max(c[9], c[10]))), 1);
}
