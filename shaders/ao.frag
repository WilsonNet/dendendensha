#version 450
// Half-resolution ambient occlusion from linear distance; also outputs the god-ray mask.
layout(location = 0) in vec2 uv; layout(location = 0) out vec2 o;
layout(set = 2, binding = 0) uniform sampler2D tZ;
layout(std140, set = 3, binding = 0) uniform U { vec4 proj; vec4 sunuv; vec4 par; };   // tan fov xy, 1/res ; sun uv, strength ; time
vec3 pos(vec2 q) { float d = textureLod(tZ, q, 0.0).r; vec3 r = vec3((q * 2.0 - 1.0) * vec2(proj.x, -proj.y), 1.0); return normalize(r) * d; }
float h(vec2 p) { return fract(52.9829189 * fract(dot(p, vec2(.06711056, .00583715)))); }
void main() {
    vec3 p = pos(uv); float ao = 0.0, d = length(p);
    if (d < 400.0) {
        vec2 e = proj.zw; vec3 r = pos(uv + vec2(e.x, 0)) - p, l = p - pos(uv - vec2(e.x, 0)), u = pos(uv + vec2(0, e.y)) - p, b = p - pos(uv - vec2(0, e.y));
        vec3 dx = dot(r, r) < dot(l, l) ? r : l, dy = dot(u, u) < dot(b, b) ? u : b, n = normalize(cross(dx, dy)); if (dot(n, p) > 0.0) n = -n;
        float a = h(gl_FragCoord.xy) * 6.283, R = clamp(.9 / d / proj.y * .5, .004, .10), W = 1.1 + d * .02;
        for (int i = 0; i < 12; i++) { float t = (float(i) + .5) / 12.0, g = a + float(i) * 2.4; vec2 q = uv + vec2(cos(g) * proj.y / proj.x, sin(g)) * R * sqrt(t); vec3 v = pos(q) - p; float L = length(v); ao += max(dot(v / max(L, 1e-4), n) - .10 - d * .0004, 0.0) * smoothstep(W, W * .2, L); }
        ao = ao / 12.0 * 2.3 * smoothstep(400.0, 200.0, d);
    }
    float ray = 0.0; if (sunuv.z > 0.0) { vec2 s = (sunuv.xy - uv) / 20.0; float j = h(gl_FragCoord.xy + 7.0); for (int i = 0; i < 20; i++) { vec2 q = uv + s * (float(i) + j) * .92; if (all(greaterThan(q, vec2(0))) && all(lessThan(q, vec2(1)))) ray += step(5000.0, textureLod(tZ, q, 0.0).r) * (1.0 - float(i) / 26.0); } ray /= 20.0; ray *= exp(-dot((sunuv.xy - uv) * vec2(proj.x / proj.y, 1), (sunuv.xy - uv) * vec2(proj.x / proj.y, 1)) * 3.2); }
    o = vec2(clamp(1.0 - ao, 0.0, 1.0), ray);
}
