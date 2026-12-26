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
layout(set = 2, binding = 7) uniform sampler2D tHorizon;   // sine of the horizon in eight directions, four in either half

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
// What the split-sum specular integral adds up to (Karis, Physically Based Shading on Mobile).
vec3 envBRDF(vec3 f0, float r, float nv) {
    vec4 q = r * vec4(-1, -.0275, -.572, .022) + vec4(1, .0425, 1.04, -.04);
    float a = min(q.x * q.x, exp2(-9.28 * nv)) * q.x + q.y; vec2 k = vec2(-1.04, 1.04) * a + q.zw; return f0 * k.x + k.y;
}
float specAO(float nv, float ao, float r) { return sat(pow(nv + ao, exp2(-16.0 * r - 1.0)) - 1.0 + ao); }   // Lagarde
// Curvature within a pixel widens the highlight instead of making it sparkle (Tokuyoshi and Kaplanyan).
float specAA(vec3 n, float r) { vec3 x = dFdx(n), y = dFdy(n); float a = r * r; return sqrt(sqrt(sat(a * a + min(.5 * (dot(x, x) + dot(y, y)), .18)))); }

// The town around, set by whoever knows where the surface is. All zero means open sky down to the ground.
vec4 hzA = vec4(0), hzB = vec4(0); vec3 hzWall = vec3(.24, .22, .19);
void surroundings(vec3 wp, float up) {
    vec2 t = (wp.xz - map.xy) / map.zw; float e = 1.0 / float(textureSize(tHorizon, 0).x), x = clamp(t.x, e, 1.0 - e) * .5;
    float k = exp(-max(up, 0.0) * .14); hzA = textureLod(tHorizon, vec2(x, t.y), 0.0) * k; hzB = textureLod(tHorizon, vec2(x + .5, t.y), 0.0) * k;
    hzWall = mix(vec3(.27, .25, .215), vec3(.045, .075, .028), textureLod(tLand, t, 0.0).r);
}
// Share of the sky that lights a surface from the side it faces.
float skySeen(vec3 n) {
    const vec4 c = vec4(1, .7071, 0, -.7071), s = vec4(0, .7071, 1, .7071); float u = max(n.y, 0.0) * .9 + .12;
    vec4 d = c * n.x + s * n.z, a = max(u + d, 0.0), b = max(u - d, 0.0);
    return dot(a, 1.0 - hzA * hzA) / (dot(a, vec4(1)) + dot(b, vec4(1))) + dot(b, 1.0 - hzB * hzB) / (dot(a, vec4(1)) + dot(b, vec4(1)));
}
float horizonAt(vec2 d) {
    float t = fract(atan(d.y, d.x) / 6.2831853) * 8.0; int i = int(t) & 7, j = (i + 1) & 7;
    return mix(i < 4 ? hzA[i] : hzB[i - 4], j < 4 ? hzA[j] : hzB[j - 4], smoothstep(0.0, 1.0, fract(t)));
}
// A reflected ray: sky above the roofs, house fronts below them, then the road. Polished things see the fronts as
// panels fixed to the street, so they stream past when either moves.
vec3 localEnv(vec3 r, float rough, vec3 irr, vec3 wp) {
    float s = horizonAt(r.xz), w = .012 + .5 * rough;
    vec3 sky = skyLod(normalize(vec3(r.x, max(r.y, .01), r.z)), rough * 6.0);
    vec3 wall = hzWall * irr * (.55 + .5 * sat(r.y / max(s, .05)));
    if (rough < .35 && s > .02) {
        vec2 h = r.xz / max(length(r.xz), 1e-3); vec3 q = wp + r * (7.0 / max(length(r.xz), .15)); vec2 g = vec2(abs(h.x) > abs(h.y) ? q.z : q.x, q.y); vec2 id = floor(g / vec2(5.5, 3.0));
        float k = (1.0 - rough / .35), v = h12(id + 7.0), f = smoothstep(.30, .22, abs(fract(g.x / 2.75) - .5)) * smoothstep(.30, .22, abs(fract(g.y / 3.0) - .5));
        wall *= mix(1.0, (.55 + .9 * v) * (1.0 - .6 * f), k * .8); wall += vec3(1., .72, .42) * .055 * suncol.w * f * step(.72, h12(floor(g / vec2(2.75, 3.0)))) * k;
    }
    vec3 road = vec3(.085, .083, .08) * irr;
    return mix(road, mix(wall, sky, smoothstep(s - w, s + w, r.y)), smoothstep(-w, w, r.y));
}
// coat: 0..1, a clear lacquer over the rest
struct Surf { vec3 alb, n, emi; float rough, metal, ao, trans, inside, coat; };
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
    s.rough = specAA(s.n, s.rough);
    vec3 fn = s.n; float nv = max(dot(s.n, v), .0), Fv = s.coat * (.04 + .96 * pow(1.0 - nv, 5.0));
    if (s.coat > 0.0) { vec3 q = sqrt(f0), k = (1.0 - 5.0 * q) / (5.0 - q); f0 = k * k; }          // the base is seen from inside the lacquer
    vec3 c = lightOne(sun.xyz, key * PI, s.n, v, alb, f0, s.rough) * (1.0 - Fv);
    if (s.coat > 0.0) { vec3 h = normalize(sun.xyz + v); float lh = sat(dot(sun.xyz, h)); c += min((.04 + .96 * pow(1.0 - lh, 5.0)) * D_ggx(sat(dot(gn, h)), .0072) * .25 / max(lh * lh, .01), 60.0) * key * PI * sat(dot(gn, sun.xyz)) * s.coat; }
    c += alb * key * s.trans * (sat(dot(-s.n, sun.xyz)) * .7 + pow(sat(dot(-v, sun.xyz)), 6.0) * 1.4);
    // sky light + a bounce from sunlit ground
    vec3 amb = skyLod(normalize(s.n + vec3(0, .35, 0)), 5.0) * 1.05;
    amb = mix(amb, vec3(dot(amb, vec3(.2126, .7152, .0722))) * vec3(1.0, .98, .95), .55) * 1.45;   // shade keeps some warmth from surroundings
    vec3 irr = suncol.rgb * max(sun.y, 0.0) * .62 + zenith() * .9, bounce = (suncol.rgb * max(sun.y, 0.0) * .28 + zenith() * .22) * (.5 - .5 * s.n.y);
    float open = skySeen(s.n); amb = amb * open + hzWall * irr * (1.0 - open) * 1.25;       // what the houses hide of the sky they give back in their own colour
    vec3 r = reflect(-v, s.n), wp = rel + cam.xyz;
    vec3 F = envBRDF(f0, s.rough, nv), env = localEnv(r, s.rough, irr, wp); float rise = min(1.0 + dot(r, gn), 1.0); rise *= rise;
    env = mix(env, vec3(dot(amb, vec3(.33))) * vec3(1.0, .97, .90) * .75, room * .85);
    vec3 cp = SEES_CAB ? carPos(rel) : vec3(0); if (SEES_CAB && inCab(cp)) { float w = cabWindows(cp, carDir(r), s.rough); env = env * w * .7 + amb * vec3(.95, 1.0, .92) * mix(.30, .75, s.metal) * (1.0 - w); s.ao = .22 + .78 * s.ao; amb *= 2.0; }
    float amo = s.ao * (1.0 - s.inside * .45);
    c += (alb * (amb + bounce) * amo + env * F * specAO(nv, amo, s.rough) * rise) * (1.0 - Fv);
    if (s.coat > 0.0) c += localEnv(reflect(-v, gn), .05, irr, wp) * Fv * specAO(nv, amo, .05);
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
        float L = sqrt(L2), w = sat(1.0 - L / R); vec3 l = d / max(L, .01), hl = normalize(l + v); float la = max(s.rough * s.rough, .02);
        c += (alb * (sat(dot(s.n, l)) * .8 + .2) / PI + f0 * sat(dot(s.n, l)) * min(D_ggx(sat(dot(s.n, hl)), la) * .25 / max(dot(l, hl) * dot(l, hl), .08), 40.0) + Fv * min(D_ggx(sat(dot(gn, hl)), .012), 60.0) * .4) * lights[i * 2 + 1].rgb * w * w * (4.0 / (1.0 + L2 * .15));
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
