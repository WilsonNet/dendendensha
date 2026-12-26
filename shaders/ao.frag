#version 450
// Half-resolution ambient occlusion from linear distance, at two scales, a short march towards the sun for contact shadows, and the god-ray mask.
layout(location = 0) in vec2 corner; layout(location = 0) out vec4 o;
layout(set = 2, binding = 0) uniform sampler2D tZ;
layout(std140, set = 3, binding = 0) uniform U { vec4 proj; vec4 sunuv; vec4 par; };   // tan fov xy, 1/res ; sun uv, strength ; direction to the light in view space, 1 in the cab
float zat(vec2 q) { return 1.0 / max(textureLod(tZ, q, 0.0).r, 1.6e-5); }   // 1 / distance is stored
vec3 pos(vec2 q) { float d = zat(q); vec3 r = vec3((q * 2.0 - 1.0) * vec2(proj.x, -proj.y), 1.0); return normalize(r) * d; }
// Nine values in a 3x3 tile: the 3x3 blur in post.frag then meets each exactly once, and nothing of the pattern is left.
float tile(int k) { ivec2 p = ivec2(gl_FragCoord.xy) % 3; const int P[9] = int[](0, 5, 7, 3, 8, 1, 6, 2, 4); return (float((P[p.y * 3 + p.x] * k) % 9) + .5) / 9.0; }
void main() {
    // The middle of a half-size pixel is the corner of four full ones, where the nearest is a toss-up that differs from row to row: step onto one.
    vec2 uv = (gl_FragCoord.xy * 2.0 - .5) / vec2(textureSize(tZ, 0));
    vec3 p = pos(uv); float ao = 0.0, con = 1.0, d = length(p);
    if (d < 400.0) {
        vec2 e = proj.zw; vec3 r = pos(uv + vec2(e.x, 0)) - p, l = p - pos(uv - vec2(e.x, 0)), u = pos(uv + vec2(0, e.y)) - p, b = p - pos(uv - vec2(0, e.y));
        vec3 dx = dot(r, r) < dot(l, l) ? r : l, dy = dot(u, u) < dot(b, b) ? u : b, n = normalize(cross(dx, dy)); if (dot(n, p) > 0.0) n = -n;
        float a = tile(1) * 6.283; vec2 asp = vec2(proj.y / proj.x, 1.0);
        float wide = 0.0;
        for (int k = 0; k < 2; k++) {                     // creases first, then the space between houses, trees and trains
            float size = k == 0 ? .55 : 3.2, R = clamp(size / d / proj.y * .5, .004, k == 0 ? .08 : .20), W = size * 1.25 + d * .02, sum = 0.0;
            for (int i = 0; i < 9; i++) { float t = (float(i) + .5) / 9.0, g = a + float(i) * 2.4 + float(k) * 1.1; vec2 q = uv + vec2(cos(g), sin(g)) * asp * R * sqrt(t); vec3 v = pos(q) - p; float L = length(v); sum += max(dot(v / max(L, 1e-4), n) - .08 - d * .0004, 0.0) * smoothstep(W, W * .2, L); }
            if (k == 0) ao = sum / 9.0 * 1.7; else wide = sum / 9.0 * 1.6;
        }
        ao = 1.0 - (1.0 - min(ao, 1.0)) * (1.0 - min(wide, .85)); ao *= smoothstep(400.0, 200.0, d);
        float reach = .22 + d * .022;
        if (d < 90.0 && dot(n, par.xyz) > .02 && !(par.w > .5 && d < 2.6)) {
            float j = tile(2); vec3 o0 = p + n * (.004 + d * .0012);
            for (int i = 0; i < 10; i++) { vec3 q = o0 + par.xyz * reach * (float(i) + j) / 10.0; if (q.z < .05) break;
                vec2 s = vec2(q.x / proj.x, -q.y / proj.y) / q.z * .5 + .5; if (any(lessThan(s, vec2(0))) || any(greaterThan(s, vec2(1)))) break;
                float gap = length(q) - zat(s); if (gap > .006 + d * .0016 && gap < .18 + d * .02) { con = float(i) / 14.0; break; } }
            con = mix(con, 1.0, smoothstep(55.0, 90.0, d));
        }
    }
    float ray = 0.0; if (sunuv.z > 0.0) { vec2 s = (sunuv.xy - uv) / 20.0; float j = tile(4); for (int i = 0; i < 20; i++) { vec2 q = uv + s * (float(i) + j) * .92; if (all(greaterThan(q, vec2(0))) && all(lessThan(q, vec2(1)))) ray += step(5000.0, zat(q)) * (1.0 - float(i) / 26.0); } ray /= 20.0; ray *= exp(-dot((sunuv.xy - uv) * vec2(proj.x / proj.y, 1), (sunuv.xy - uv) * vec2(proj.x / proj.y, 1)) * 3.2); }
    o = vec4(clamp(1.0 - ao, 0.0, 1.0), ray, con, 1.0);
}
