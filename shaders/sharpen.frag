#version 450
// Contrast-limited sharpening after the upscale, and the film grain, which must not be enlarged.
layout(location = 0) in vec2 uv; layout(location = 0) out vec4 o;
layout(set = 2, binding = 0) uniform sampler2D tSrc;
layout(std140, set = 3, binding = 0) uniform U { vec4 par; };     // strength 0..1, grain, time, -
float h12(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
void main() {
    ivec2 p = ivec2(gl_FragCoord.xy), m = textureSize(tSrc, 0) - 1;
    vec3 c = texelFetch(tSrc, p, 0).rgb, a = texelFetch(tSrc, max(p - ivec2(1, 0), ivec2(0)), 0).rgb, b = texelFetch(tSrc, min(p + ivec2(1, 0), m), 0).rgb, d = texelFetch(tSrc, max(p - ivec2(0, 1), ivec2(0)), 0).rgb, e = texelFetch(tSrc, min(p + ivec2(0, 1), m), 0).rgb;
    vec3 lo = min(min(a, b), min(d, e)), hi = max(max(a, b), max(d, e));
    vec3 sum = a + b + d + e, k3 = min(c / max(sum, 1e-3), (1.0 - c) / max(4.0 - sum, 1e-3));   // the largest ring weight that stays inside 0..1
    float k = min(min(k3.r, min(k3.g, k3.b)), .17) * par.x * smoothstep(.004, .03, max(hi.g - lo.g, abs(c.g - sum.g * .25)));
    o = vec4((c - k * sum) / (1.0 - 4.0 * k) + (h12(gl_FragCoord.xy + fract(par.z) * 91.0) - .5) * par.y, 1);
}
