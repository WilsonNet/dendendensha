#version 450
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
layout(location = 0) in vec2 uv; layout(location = 0) out vec4 o;
layout(set = 2, binding = 0) uniform sampler2D tCol; layout(set = 2, binding = 1) uniform sampler2D tZ; layout(set = 2, binding = 2) uniform sampler2D tAO; layout(set = 2, binding = 3) uniform sampler2D tBloom; layout(set = 2, binding = 4) uniform sampler2D tNoise;
layout(std140, set = 3, binding = 1) uniform U { vec4 q; vec4 w; };   // q: windshield rain, blur, fade, saturation ; w: wiper angle phase, grain, sharpening, -
float zat(vec2 q) { return 1.0 / max(textureLod(tZ, q, 0.0).r, 1.6e-5); }
vec3 agx(vec3 c) {   // AgX (Troy Sobotka), minimal polynomial fit
    const mat3 M = mat3(.842479062253094, .0423282422610123, .0423756549057051, .0784335999999992, .878468636469772, .0784336, .0792237451477643, .0791661274605434, .879142973793104);
    const mat3 I = mat3(1.19687900512017, -.0528968517574562, -.0529716355144438, -.0980208811401368, 1.15190312990417, -.0980434501171241, -.0990297440797205, -.0989611768448433, 1.15107367264116);
    c = clamp((log2(max(M * c, 1e-10)) + 12.47393) / 16.5, 0.0, 1.0); vec3 x2 = c * c, x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + .4298 * x2 + .1191 * c - .00232;
    float l = dot(c, vec3(.2126, .7152, .0722)); c = pow(max(c, 0.0), vec3(1.20)); c = l + (c - l) * 1.34; return clamp(I * c, 0.0, 1.0);
}
void main() {
    vec2 p = uv; vec2 px = 1.0 / misc.xy; float drops = 0.0;
    if (q.x > 0.0 && zat(uv) > 2.3) {   // rain on the cab glass: beads that slide, wiped by an arc
        vec2 a = uv * vec2(misc.x / misc.y, 1.0); vec2 off = vec2(0);
        for (int k = 0; k < 3; k++) { float sc = 9.0 + 11.0 * float(k); vec2 g = a * sc; float col = floor(g.x); g.y -= cam.w * (.15 + .5 * h11(col + float(k) * 9.0)) * (k == 0 ? 1.4 : .12); vec2 id = floor(g), f = fract(g) - .5; vec3 r = h32(id + float(k) * 31.0); vec2 c = (r.xy - .5) * .6; float R = .10 + .20 * r.z; vec2 e = (f - c) * vec2(1.0, .75); float m = smoothstep(R, R * .3, length(e)) * step(1.0 - q.x * .75, fract(r.z * 7.0 + r.x)); off += e * m * 1.5 / sc * 4.0; drops = max(drops, m); }
        vec2 piv = vec2(misc.x / misc.y * .5, 1.12); vec2 e = a - piv; float ang = atan(e.x, -e.y), cur = w.x; float since = abs(ang - cur); float clear = length(e) < 1.02 && abs(ang) < .78 ? smoothstep(.0, 1.5, since) * .75 : 1.0; off *= clear; drops *= clear;
        p = clamp(uv - off * .10, 0.0, 1.0);
    }
    vec3 c = textureLod(tCol, p, 0.0).rgb;
    vec2 a2 = vec2(0); float ws = 0.0; vec2 hp = px * 2.0; float z0 = zat(p), ao = 0.0, ray = 0.0, con = 0.0;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { vec2 s = p + vec2(x, y) * hp; float z = zat(s), k = exp(-abs(z - z0) / (z0 * .02 + .02)); vec3 t = textureLod(tAO, s, 0.0).rgb; ao += t.r * k; con += t.b * k; ray += t.g; ws += k; }
    ao /= max(ws, 1e-3); con /= max(ws, 1e-3); ray /= 9.0;
    float lit = smoothstep(.55, 2.2, dot(c, vec3(.2126, .7152, .0722)) * fwd.w); c *= mix(1.0, ao, .92 - .55 * lit);   // the shade is ambient light missing: sunlit and shining things keep theirs
    c *= 1.0 - (1.0 - con) * (.52 - .10 * (1.0 - lit)) * smoothstep(.0, .6, max(suncol.r, suncol.g)) * (1.0 - headd.w);
    // light sharpening keeps wires and ballast crisp after the resolve
    vec3 nb = (textureLod(tCol, p + vec2(px.x, 0), 0.).rgb + textureLod(tCol, p - vec2(px.x, 0), 0.).rgb + textureLod(tCol, p + vec2(0, px.y), 0.).rgb + textureLod(tCol, p - vec2(0, px.y), 0.).rgb) * .25; c = max(c + clamp((c - nb) * w.z, -c * .25, c * .25), 0.0);
    c += suncol.rgb * ray * .16 * (1.0 - headd.w) * (1.0 - suncol.w); c *= fwd.w;
    c += textureLod(tBloom, p, 0.0).rgb * .10; c += drops * .015;
    c = agx(c); c = 1.0 - pow(1.0 - c, vec3(1.12)); c = mix(c, c * c * (3.0 - 2.0 * c), .30); float l = dot(c, vec3(.2126, .7152, .0722)); c = mix(vec3(l), c, q.w);
    vec2 v = uv - .5; c *= 1.0 - dot(v, v) * .38; c += (h12(gl_FragCoord.xy + fract(cam.w) * 91.0) - .5) * w.y; o = vec4(max(c * q.z, 0.0), 1);
}
