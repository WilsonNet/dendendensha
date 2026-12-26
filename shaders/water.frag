#version 450
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
#include "lib.frag.glsl"
layout(location = 0) in vec3 vRel;
layout(location = 0) out vec4 oCol; layout(location = 1) out float oDepth;
void main() {
    float dist = length(vRel), t = cam.w; vec3 v = -vRel / dist; vec2 p = vRel.xz + cam.xz;
    vec2 uv = (p - map.xy) / map.zw; bool inb = all(greaterThan(uv, vec2(0))) && all(lessThan(uv, vec2(1)));
    float depth = inb ? -texture(tHeight, uv).r : (p.y > 0.0 || p.x < map.x ? 14.0 : -1.0); if (depth < -.6) discard;
    vec2 e = vec2(1. / 512., 0), g = vec2(0); float st = 1.0 + wx.x * 1.2;
    const vec4 L[4] = vec4[](vec4(.0071, .010, -.012, .9), vec4(.023, -.017, -.022, .6), vec4(.071, .031, -.045, .35), vec4(.23, -.08, -.11, .16));
    for (int i = 0; i < 4; i++) { vec2 q = p * L[i].x + t * L[i].yz; float f = L[i].w * exp(-dist * L[i].x * .035);
        float a = texture(tNoise, q).r; g += vec2(texture(tNoise, q + e.xy).r - a, texture(tNoise, q + e.yx).r - a) * f; }
    vec3 n = normalize(vec3(-g.x * 5.0 * st, 1.0, -g.y * 5.0 * st));
    float nv = max(dot(n, v), .03), F = .02 + .98 * pow(1.0 - nv, 5.0); F *= 1.0 - .25 * sat(dist / 3000.0);
    vec3 r = reflect(-v, n); r.y = abs(r.y); vec3 sky = skyLod(normalize(r), 1.0 + sat(dist / 900.0) * 1.5);
    float cs = cloudShadow(p);
    vec3 deep = vec3(.006, .040, .062), shal = vec3(.055, .20, .19); float dp = exp(-max(depth, 0.0) * .28);
    vec3 irr = suncol.rgb * max(sun.y, 0.0) * cs + skyLod(vec3(0, 1, 0), 5.0) * 1.2;
    vec3 body = mix(deep, shal, dp) * irr * (1.0 + pow(sat(dot(-v, sun.xyz)), 4.0) * .6);
    vec3 h = normalize(sun.xyz + v); float a = .075 + .05 * sat(dist / 1500.0) + wx.x * .06;
    vec3 spec = suncol.rgb * PI * min(D_ggx(sat(dot(n, h)), a) * .25 / max(nv, .15), 90.0) * F * 1.7 * cs * sat(sun.y * 12.0);
    vec3 c = mix(body, sky, F) + spec;
    // surf: bands that roll in towards the beach, and wind caps offshore
    float nn = texture(tNoise, p * .055 + t * .012).r, fine = texture(tNoise, p * .31 - t * .02).g;
    float band = fract(depth * .55 + t * .085 + nn * 1.1), surf = smoothstep(.74, .98, band) * smoothstep(1.7, .2, depth) ;
    float edge = smoothstep(.42, .0, depth + (nn - .5) * .5 + sin(t * .55 + nn * 9.0) * .12);
    float caps = smoothstep(.735 - .1 * wx.x, .80, texture(tNoise, p * .017 + t * vec2(.004, -.007)).r * .55 + nn * .45) * smoothstep(3., 9., depth);
    float foam = sat((surf * 1.1 + edge * 1.3 + caps * .5) * smoothstep(.36, .74, fine + nn * .25));
    c = mix(c, vec3(.80, .84, .86) * irr * .95, foam * .9);
    if (headp.w > 0.0) c += F * .02;
    int k = int(misc.z); for (int i = 0; i < k; i++) { vec3 d = normalize(lights[i * 2].xyz - vRel); c += lights[i * 2 + 1].rgb * pow(sat(dot(r, d)), 90.0) * .25; }
    oCol = vec4(fog(c, vRel, dist), smoothstep(-.35, .10, depth)); oDepth = 1.0 / dist;
}
