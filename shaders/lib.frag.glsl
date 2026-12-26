// Fragment helpers for everything lit by the world.
layout(set = 2, binding = 0) uniform sampler2DShadow tShadow;
layout(set = 2, binding = 1) uniform sampler2D tSky;
layout(set = 2, binding = 2) uniform sampler2D tNoise;     // r fbm, g fine value noise, b cells, a white
#if !defined(PART) || PART != 1
layout(set = 2, binding = 3) uniform sampler2D tSign;
#endif
layout(set = 2, binding = 4) uniform sampler2D tLand;      // forest, sand, urban, grass
layout(set = 2, binding = 5) uniform sampler2D tRoad;      // distance to road edge, distance to centre line
layout(set = 2, binding = 6) uniform sampler2D tHeight;

vec3 skyLod(vec3 d, float lod) { return textureLod(tSky, skyUV(d), lod).rgb; }

float shadowAt(vec3 rel, vec3 n, float dist) {
    if (suncol.r + suncol.g + suncol.b < 1e-4) return 1.0;
    int c = dist < cabp.z ? 0 : dist < 100.0 ? 1 : 2;
    if (dist > 480.0) return 1.0;
    float bias = c == 0 ? .03 * cabp.z / 26.0 : c == 1 ? .09 : .35;
    vec4 p = shadow[c] * vec4(rel + n * bias * 1.6, 1.0);
    vec2 lo = vec2(float(c & 1), float(c >> 1)) * .5 + .001, hi = lo + .498;
    float a = h12(gl_FragCoord.xy) * 6.283; mat2 r = mat2(cos(a), sin(a), -sin(a), cos(a));
    float s = 0.0, rad = c == 0 ? 1.7 : 1.3;
    const vec2 K[8] = vec2[](vec2(-.7,.1),vec2(.3,.72),vec2(.62,-.35),vec2(-.25,-.65),vec2(.05,.12),vec2(-.6,.75),vec2(.95,.3),vec2(-.95,-.45));
    #define TAP(i) texture(tShadow, vec3(clamp(p.xy + r * K[i] * rad / 4096.0, lo, hi), p.z))
    s = TAP(5) + TAP(6) + TAP(7) + TAP(2);                // the outermost four settle all but the edges of shadows
    if (s > .001 && s < 3.999) s += TAP(0) + TAP(1) + TAP(3) + TAP(4); else s *= 2.0;
    return mix(s / 8.0, 1.0, smoothstep(380.0, 480.0, dist));
}
vec3 zenith() { return textureLod(tSky, vec2(0), 5.0).rgb; }
float cloudShadow(vec2 xz) {
    float c = texture(tNoise, xz * .00035 + cam.w * vec2(.0011, .0004)).r;
    return 1.0 - smoothstep(.62 - wx.z * .4, .80 - wx.z * .25, c) * .72 * sat(wx.z * 2.2);
}
vec3 fog(vec3 col, vec3 rel, float dist) {
    vec3 d = rel / max(dist, 1e-3);
    float hd = wx.w * exp(-max(cam.y, 0.0) * .006);
    float k = rel.y * .006; float amt = 1.0 - exp(-dist * hd * (abs(k) > 1e-3 ? (1.0 - exp(-k)) / k : 1.0));
    vec3 fc = skyLod(normalize(vec3(d.x, max(d.y, .025) , d.z)), 2.0);
    float mie = pow(sat(dot(d, truesun.xyz)), 12.0);
    fc += suncol.rgb * mie * .035 * (1.0 - suncol.w);
    return mix(col, fc, amt);
}
float D_ggx(float nh, float a) { float a2 = a * a; float d = nh * nh * (a2 - 1.0) + 1.0; return a2 / (PI * d * d); }
float V_sg(float nv, float nl, float a) { float k = a * .5; return .25 / ((nv * (1.0 - k) + k) * (nl * (1.0 - k) + k)); }

vec3 lightOne(vec3 l, vec3 radiance, vec3 n, vec3 v, vec3 alb, vec3 f0, float rough) {
    float nl = sat(dot(n, l)); if (nl <= 0.0) return vec3(0);
    vec3 h = normalize(l + v); float a = max(rough * rough, .004), nv = max(dot(n, v), .02);
    vec3 F = f0 + (1.0 - f0) * pow(1.0 - sat(dot(l, h)), 5.0);
    return (alb / PI * (1.0 - F) + F * min(D_ggx(sat(dot(n, h)), a) * V_sg(nv, nl, a), 60.0)) * radiance * nl;
}
struct Surf { vec3 alb, n, emi; float rough, metal, ao, trans, inside; };
// Seen from the cab: position and direction in the car's own space (x left, y up from the rail, z forward).
vec3 carDir(vec3 d) { vec3 f = headd.xyz, l = normalize(cross(vec3(0, 1, 0), f)), u = cross(f, l); return vec3(dot(d, l), dot(d, u), dot(d, f)); }
vec3 carPos(vec3 rel) { return carDir(rel - headp.xyz) + vec3(0, 1.55, 12.4); }
bool inCab(vec3 p) { return cabp.x > .5 && abs(p.x) < 1.17 && p.y > 1.0 && p.y < 3.5 && p.z > 10.3 && p.z < 12.16; }
// How much of a reflected ray leaves through the cab windows.
float cabWindows(vec3 p, vec3 r, float rough) {
    float e = .03 + rough * .45, w = 0.0;
    if (r.z > .02) { vec3 q = p + r * ((12.12 - p.z) / r.z); float bar = smoothstep(.0, e * .6 + .01, abs(abs(q.x) - .51) - .035);
        w = smoothstep(-e, e, 1.06 - abs(q.x)) * smoothstep(-e, e, q.y - 1.90) * smoothstep(-e, e, 2.82 - q.y) * bar; }
    if (abs(r.x) > .02) { vec3 q = p + r * ((1.18 * sign(r.x) - p.x) / r.x);
        w = max(w, smoothstep(-e, e, .30 - abs(q.z - 11.28)) * smoothstep(-e, e, q.y - 1.88) * smoothstep(-e, e, 2.84 - q.y)); }
    return w;
}
#ifndef SEES_CAB
#define SEES_CAB false
#endif
float room = 0.0;                                         // 1 inside the saloon: reflections show the lining, not the sky
vec3 shade(Surf s, vec3 rel, float dist, vec3 gn) {
    vec3 v = -rel / dist; vec3 f0 = mix(vec3(.04), s.alb, s.metal), alb = s.alb * (1.0 - s.metal);
    float sh = dot(s.n, sun.xyz) > 0.0 || s.trans > 0.0 ? shadowAt(rel, gn, dist) : 0.0; if (sh > 0.0) sh *= cloudShadow(rel.xz + cam.xz);
    vec3 key = suncol.rgb * sh * (1.0 - s.inside * .6);
    vec3 c = lightOne(sun.xyz, key * PI, s.n, v, alb, f0, s.rough);
    c += alb * key * s.trans * (sat(dot(-s.n, sun.xyz)) * .7 + pow(sat(dot(-v, sun.xyz)), 6.0) * 1.4);
    // sky light + a bounce from sunlit ground
    vec3 amb = skyLod(normalize(s.n + vec3(0, .35, 0)), 5.0) * 1.05;
    amb = mix(amb, vec3(dot(amb, vec3(.2126, .7152, .0722))) * vec3(1.0, .98, .95), .55) * 1.45;   // shade keeps some warmth from surroundings
    vec3 bounce = (suncol.rgb * max(sun.y, 0.0) * .28 + zenith() * .22) * (.5 - .5 * s.n.y);
    vec3 r = reflect(-v, s.n); float nv = max(dot(s.n, v), .0);
    vec3 F = f0 + (max(vec3(1.0 - s.rough), f0) - f0) * pow(1.0 - nv, 5.0);
    vec3 env = skyLod(normalize(vec3(r.x, abs(r.y) + .01, r.z)), s.rough * 6.0) * mix(1.0, .35, sat(-r.y * 3.0));
    env = mix(env, vec3(dot(amb, vec3(.33))) * vec3(1.0, .97, .90) * .75, room * .85);
    vec3 cp = SEES_CAB ? carPos(rel) : vec3(0); if (SEES_CAB && inCab(cp)) { float w = cabWindows(cp, carDir(r), s.rough); env = env * w * .7 + amb * vec3(.95, 1.0, .92) * mix(.30, .75, s.metal) * (1.0 - w); s.ao = .22 + .78 * s.ao; amb *= 2.0; }
    float amo = s.ao * (1.0 - s.inside * .45);
    c += (alb * (amb + bounce) + env * F * (1.0 - s.rough * .65)) * amo;
    // night: headlight beam and lamps
    if (headp.w > 0.0) {
        vec3 d = headp.xyz - rel; float L = length(d); vec3 l = d / L;
        float cone = smoothstep(.80, .985, dot(-l, headd.xyz));
        c += lightOne(l, vec3(1., .87, .66) * headp.w * cone * smoothstep(0.0, 14.0, L + 2.0) / (1.0 + L * L * .0022), s.n, v, alb, f0, max(s.rough, .25));
    }
    int n = int(misc.z);
    for (int i = 0; i < n; i++) {
        vec3 d = lights[i * 2].xyz - rel; float R = lights[i * 2].w, L2 = dot(d, d);
        if (L2 > R * R) continue;
        float L = sqrt(L2), w = sat(1.0 - L / R); vec3 l = d / max(L, .01);
        c += (alb * (sat(dot(s.n, l)) * .8 + .2) / PI + f0 * pow(sat(dot(reflect(-v, s.n), l)), mix(120., 6., s.rough)) * (1.0 - s.rough)) * lights[i * 2 + 1].rgb * w * w * (4.0 / (1.0 + L2 * .15));
    }
    return c + s.emi;
}
// perturbs a normal with the gradient of a world-space noise
vec3 bump(vec3 n, vec3 wp, float scale, float amt) {
    vec3 w = abs(n); vec2 uv = w.y > .6 ? wp.xz : w.x > w.z ? wp.zy : wp.xy;
    vec2 e = vec2(1.0 / 512.0, 0);
    float a = texture(tNoise, uv * scale).g, b = texture(tNoise, uv * scale + e.xy).g, c = texture(tNoise, uv * scale + e.yx).g;
    vec3 t = w.y > .6 ? vec3(1, 0, 0) : w.x > w.z ? vec3(0, 0, 1) : vec3(1, 0, 0), bt = w.y > .6 ? vec3(0, 0, 1) : vec3(0, 1, 0);
    return normalize(n - (t * (b - a) + bt * (c - a)) * amt);
}
