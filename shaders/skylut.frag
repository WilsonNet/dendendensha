#version 450
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
layout(location = 0) in vec2 uv; layout(location = 0) out vec4 o;
const float RE = 6371e3, RA = 6451e3; const vec3 BR = vec3(5.8e-6, 13.5e-6, 33.1e-6), OZ = vec3(.65e-6, 1.88e-6, .085e-6);
float hit(vec3 p, vec3 d, float r) { float b = dot(p, d), c = dot(p, p) - r * r, h = b * b - c; return h < 0.0 ? -1.0 : -b + sqrt(h); }
vec3 dens(vec3 p) { float h = max(length(p) - RE, 0.0); return vec3(exp(-h / 8000.0), exp(-h / 1200.0), max(0.0, 1.0 - abs(h - 25000.0) / 15000.0)); }
vec3 ext(vec3 d, float bm) { return BR * d.x + bm * 1.1 * d.y + OZ * d.z; }
vec3 scatter(vec3 dir, vec3 sd, float bm) {
    vec3 p = vec3(0, RE + 60.0, 0); float L = hit(p, dir, RA), g = hit(p, dir, RE);
    float b = dot(p, dir), c = dot(p, p) - RE * RE; if (b < 0.0 && b * b - c > 0.0) L = min(L, -b - sqrt(b * b - c));
    float mu = dot(dir, sd), pr = 3. / (16. * PI) * (1. + mu * mu), gg = .78, pm = 3. / (8. * PI) * ((1. - gg * gg) * (1. + mu * mu)) / ((2. + gg * gg) * pow(1. + gg * gg - 2. * gg * mu, 1.5));
    vec3 od = vec3(0), sum = vec3(0); const int N = 24;
    for (int i = 0; i < N; i++) {
        float t0 = pow(float(i) / float(N), 2.0) * L, t1 = pow(float(i + 1) / float(N), 2.0) * L, ds = t1 - t0; vec3 q = p + dir * (t0 + t1) * .5, d = dens(q); od += ext(d, bm) * ds * .5;
        float cs = dot(q, sd), sh = sqrt(max(dot(q, q) - cs * cs, 0.0)); vec3 T = vec3(0);
        if (cs > 0.0 || sh > RE) { float l = hit(q, sd, RA); vec3 o2 = vec3(0); for (int j = 0; j < 6; j++) o2 += ext(dens(q + sd * l * pow((float(j) + .5) / 6.0, 1.5)), bm) * l * 1.5 * sqrt((float(j) + .5) / 6.0) / 6.0; T = exp(-o2); }
        vec3 tr = exp(-od); sum += tr * ds * (BR * d.x * (pr * T + .035 * T.g * vec3(.8, .95, 1.1)) + bm * d.y * (pm * T + .05 * T)); od += ext(d, bm) * ds * .5;
    }
    return sum;
}
void main() {
    float az = uv.x * 2.0 * PI, k = 1.0 - 2.0 * uv.y, el = sign(k) * k * k * PI * .5; vec3 d = vec3(cos(az) * cos(el), sin(el), sin(az) * cos(el));
    float bm = 5e-6 * (1.0 + wx.w * 5000.0 + wx.z * 1.5); vec3 q = d; q.y = max(q.y, .004); q = normalize(q);
    vec3 c = scatter(q, truesun.xyz, bm) * 22.0;
    float day = smoothstep(-.12, .15, truesun.y);
    c += (vec3(.0011, .0018, .0040) * (1.0 + q.y) + vec3(.0045, .0030, .0018) * exp(-q.y * 9.0)) * (1.0 - day * .9);   // airglow and town glow
    float grey = dot(c, vec3(.3, .5, .2)); c = mix(c, vec3(grey) * mix(vec3(.80, .86, .95), vec3(1), day * .5) * (.75 - wx.x * .3), smoothstep(.45, 1.0, wx.z) * .92);
    if (d.y < 0.0) c = mix(c, vec3(.10, .095, .085) * (suncol.rgb * max(sun.y, 0.0) + grey * 1.5), smoothstep(0.0, -.12, d.y) * .8);
    o = vec4(c, 1);
}
