#version 450
#ifndef PART
#define PART 0
#endif
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
#if PART == 2 || PART == 3
#define SEES_CAB true
#endif
#include "lib.frag.glsl"
#if PART == 1
#include "leaf.glsl"
#define LEAFCARD leafCard
#define SIGN(uv) vec4(0)
#else
#define LEAFCARD(a, b, c) vec4(c = 0.0)
#define SIGN(uv) texture(tSign, uv)
#endif
// Compiled once per part of the scene (see build.sh), so that each keeps only its own materials. Discard and the
// sample mask switch off early depth rejection for a whole shader: only leaf_z.frag, which draws tree depth, uses them
// freely, and people being thinned out.
const bool TOWN = PART == 0, LEAF = PART == 1, TRAIN = PART == 2, CROWD = PART == 3;
layout(location = 0) in vec3 vRel; layout(location = 1) in vec3 vN; layout(location = 2) in vec4 vCol;
layout(location = 3) in vec2 vUV; layout(location = 4) flat in uvec4 vMat; layout(location = 5) in vec3 vObj; layout(location = 6) flat in vec4 vPar;
layout(location = 0) out vec4 oCol; layout(location = 1) out float oDepth;

float line(float d, float w, float aa) { return 1.0 - smoothstep(w - aa, w + aa, abs(d)); }
float box(vec2 p, vec2 b, vec2 aa) { vec2 q = smoothstep(b + aa, b - aa, abs(p)); return q.x * q.y; }

// Facade: windows laid out on a storey grid. uv is metres along the wall / above its foot.
void facade(inout Surf s, vec2 uv, float seed, float floors, int style, vec3 rel, float dist) {
    float ground = 3.0, fl = floor(uv.y / ground), nite = suncol.w;
    float cw = style == 1 ? 3.2 : style == 2 ? 2.4 : 2.7 + h11(seed * 7.0) * .9;
    float cx = floor(uv.x / cw); vec2 c = vec2((fract(uv.x / cw) - .5) * cw, mod(uv.y, ground) - 1.55);
    float r = h12(vec2(cx + seed * 17.0, fl + seed * 5.0)), r2 = h12(vec2(cx * 3.1 + seed * 9.0, fl * 7.7 + seed));
    vec2 aa = fwidth(uv) * .75 + .004; float far = smoothstep(.25, 1.2, max(aa.x, aa.y));
    bool top = fl >= floors; vec3 frame = r2 > .5 ? vec3(.75) : vec3(.16, .13, .11);
    float glass = 0.0, fr = 0.0; vec2 hs = vec2(0);
    if (!top) {
        if (style == 1) {                                 // apartments: full-width glazing behind a balcony rail
            hs = vec2(1.15, 1.0); glass = box(c - vec2(0, -.1), hs, aa); fr = box(c - vec2(0, -.1), hs + .07, aa);
            float rail = step(c.y, -.25) * step(-1.5, c.y);
            s.alb = mix(s.alb, s.alb * .82 + .08, rail * .8); s.ao *= 1.0 - .35 * smoothstep(.6, 1.3, c.y);
            glass *= 1.0 - rail * .9; fr *= 1.0 - rail * .9;
        } else if (fl < .5 && style == 2) {               // shop front
            hs = vec2(1.08, 1.12); glass = box(c - vec2(0, -.28), hs, aa); fr = box(c - vec2(0, -.28), hs + .06, aa);
            vec3 aw = .5 + .5 * cos(6.28 * (h11(seed * 3.3) + vec3(0, .33, .67)));
            float a = step(1.0, c.y) * step(c.y, 1.4);
            s.alb = mix(s.alb, mix(aw * .55 + .1, vec3(.8), step(.5, fract(uv.x * 1.4)) * step(.55, r2)), a);
            s.emi += aw * a * nite * .25;
        } else if (r > .30) {
            hs = r2 > .72 ? vec2(.38, .42) : r2 > .3 ? vec2(.82, .58) : vec2(.86, fl < .5 ? 1.0 : .62);
            vec2 o = vec2(0, hs.y > .9 ? -.4 : 0.0); glass = box(c - o, hs, aa); fr = box(c - o, hs + .06, aa);
            s.alb *= 1.0 - .3 * box(c - o - vec2(0, -.06), hs + .1, aa + .05) * (1.0 - fr);
        }
    }
    float mull = line(c.x, .025, aa.x) * step(.5, hs.x);
    s.alb = mix(s.alb, frame, fr); s.rough = mix(s.rough, .45, fr);
    glass *= 1.0 - mull;
    float lit = step(.52 - .25 * float(style), h12(vec2(cx + seed * 3.0, fl * 2.0 + seed * 11.0))) * smoothstep(.25, .75, nite);
    vec3 curtain = mix(vec3(.05, .06, .07), vec3(.52, .49, .44), step(.62, h12(vec2(cx * 1.7, fl + seed * 2.0))) * .55);
    s.alb = mix(s.alb, curtain, glass); s.rough = mix(s.rough, .06, glass);
    vec3 lamp = mix(vec3(1., .72, .40), vec3(.85, .93, 1.), step(.72, r2));
    s.emi += lamp * glass * lit * (.35 + .5 * r) * .55;
    s.n = normalize(s.n + (h32(vec2(cx, fl) + seed) - .5) * .03 * glass);
    s.alb = mix(s.alb, s.alb * .92, far);
}

// ---- rolling stock surfaces: relief and wear are functions of object space, so they ride with the train
vec3 oX, oY, oN;                                          // object-space footprint and facing of this pixel
vec2 face(vec3 p) { vec3 a = abs(oN); return a.y > a.x && a.y > a.z ? p.xz : a.x > a.z ? p.zy : p.xy; }
float fine(vec3 p, float k) { return texture(tNoise, face(p) * k).g; }
float cells(vec3 p, float k) { return texture(tNoise, face(p) * k).b; }
float fbm(vec3 p, float k) { return texture(tNoise, face(p) * k).r; }
vec3 relief(vec3 n, vec3 px, vec3 py, float hx, float hy) { // heights in metres one pixel right and down
    vec3 a = cross(py, n), b = cross(n, px); float d = dot(px, a);
    return normalize(abs(d) * n - sign(d) * (hx * a + hy * b));
}
float weave(vec2 q) { vec2 c = q * 420.0; float s = step(.5, fract((floor(c.x) + floor(c.y)) * .5)); vec2 f = abs(fract(c) - .5); return mix(1.0 - f.x * 2.0, 1.0 - f.y * 2.0, s); }

// People. vObj is the resting figure, so faces, seams and prints stay put on a moving body.
// vPar: blink, mouth, gaze, 0 outdoors or 1 + lamp level aboard; vUV: seed, presence.
float blob(vec2 p, vec2 r, float aa) { float d = length(p / r) - 1.0; return smoothstep(aa, -aa, d * min(r.x, r.y)); }
void person(inout Surf s, uint m, vec3 v, vec3 gn, vec3 pX, vec3 pY, float px) {
    if (vUV.y < .99 && h12(floor(gl_FragCoord.xy)) > vUV.y) discard;
    vec3 o = vObj; float seed = vUV.x, rim = pow(1.0 - sat(dot(gn, v)), 3.0), aa = px * .7 + 1e-4;
    s.alb *= m == 30u ? vec3(.74, .69, .66) : vec3(.76);
    vec3 on = abs(oN); vec2 q = on.x > max(on.z, .55) ? o.zy : o.xy;
    if (m == 30u) {
        s.rough = .52; s.trans = .12; s.alb *= 1.0 + .22 * rim;
        if (vMat.z == 1u && o.z > .02) {                  // the face is drawn, not modelled
            float side = sign(o.x), k = h11(seed * 7.1), j = h11(seed * 3.7), open = 1.0 - vPar.x;
            vec2 e = vec2(abs(o.x) - (.0345 + .005 * k), o.y - (1.594 + .004 * j));
            s.alb = mix(s.alb, s.alb * vec3(1.0, .60, .52), .55 * exp(-dot(vec2(abs(o.x) - .055, o.y - 1.567) / vec2(.020, .013), vec2(abs(o.x) - .055, o.y - 1.567) / vec2(.020, .013))));
            vec2 r = vec2(.0108, .0165 + .003 * k) * vec2(1.0, max(open, .13));
            vec2 g = vec2(side * vPar.z * .0045, 0.0);
            float eye = blob(e, r, aa);
            s.alb = mix(s.alb, vec3(.022, .014, .012), eye);
            float iris = blob(e - g + vec2(0, .006), vec2(.0075, .0085), aa) * eye * step(.4, open); s.alb = mix(s.alb, mix(vec3(.10, .045, .02), vec3(.05, .06, .07), step(.8, k)), iris);
            float hi = blob(vec2(o.x - side * (.0345 + .005 * k), e.y) - vec2(.0035, .006), vec2(.0034, .0042), aa) * step(.4, open); s.alb = mix(s.alb, vec3(.95), hi); s.rough = mix(s.rough, .12, eye);
            float brow = blob(vec2(abs(o.x) - .037, o.y - 1.6325 - .10 * (abs(o.x) - .037) * (j - .3) + 9.0 * (abs(o.x) - .037) * (abs(o.x) - .037) - .004 * vPar.y), vec2(.0155, .0024 + .0014 * j), aa); s.alb = mix(s.alb, vec3(.05, .032, .025), brow * .85);
            float smile = .10 * (j - .15) * 60.0; float mw = .0125 + .006 * k;
            float cy = 1.5465 + smile * o.x * o.x; float lip = blob(vec2(o.x, o.y - cy), vec2(mw, .0021), aa);
            float mo = vPar.y > .03 ? blob(vec2(o.x, o.y - 1.5445 + .006 * vPar.y - 14.0 * o.x * o.x * vPar.y), vec2(.0135, .0125 * vPar.y + .001), aa) : 0.0;
            s.alb = mix(s.alb, vec3(.30, .07, .055), max(lip * .85, mo)); s.alb = mix(s.alb, vec3(.62, .20, .17), mo * smoothstep(1.541, 1.534, o.y));
        }
    } else if (m == 32u) {                                // hair: strands, and a painted ring of light
        float a = atan(o.x, o.z), st = texture(tNoise, vec2(a * 1.9, o.y * .35)).g; s.rough = .42;
        s.alb *= .62 + .75 * st; float ring = o.y - 1.668 - .010 * sin(a * 9.0) - .016 * (st - .5);
        s.alb += (s.alb * 1.6 + .035) * smoothstep(.013, .0, abs(ring)) * step(1.6, o.y); s.alb *= 1.0 + .5 * rim;
    } else {
        uint pat = vMat.z, cut = vMat.y; vec3 base = s.alb, lt = mix(base, vec3(.90, .88, .82), .75), dk = base * .35; float fw = px * 1.5 + 1e-5;
        #define BAND(x, w) smoothstep(fw, -fw, abs(fract(x) - .5) - (w))
        s.rough = .88;
        if (pat == 1u) s.alb = mix(base, lt, BAND(o.y * 22.0, .22));
        else if (pat == 2u) s.alb = mix(base, lt, .55 * BAND(q.x * 45.0, .06));
        else if (pat == 3u) s.alb = mix(base, lt, .5 * BAND(q.x * 20.0, .25) + .45 * BAND(q.y * 20.0, .25));
        else if (pat == 4u) { vec2 c = q * 26.0; c.x += .5 * mod(floor(c.y), 2.0); s.alb = mix(base, lt, smoothstep(.26, .20, length(fract(c) - .5))); }
        else if (pat == 5u) { s.alb *= .82 + .36 * fine(o, 4.0); s.alb = mix(s.alb, lt, .10 * smoothstep(.45, .85, fbm(o, 1.2))); s.alb = mix(s.alb, vec3(.45, .25, .08), .7 * BAND(q.x * 6.2, .008)); if (o.y < .135) s.alb = mix(base, lt, .65); }   // rolled hem shows the pale side
        else if (pat == 6u) { vec2 c = q * vec2(95.0, 70.0); s.alb *= mix(1.0, .72 + .5 * abs(sin(c.x * 3.14159 + sin(c.y * 6.283) * .8)), smoothstep(.006, .001, px)); }
        else if (pat == 7u) { float a = BAND(q.x * 9.0, .20), b = BAND(q.y * 9.0, .20); s.alb = mix(base, dk, .5 * a + .5 * b); s.alb = mix(s.alb, vec3(.80, .62, .22), .55 * max(BAND(q.x * 9.0 + .5, .025), BAND(q.y * 9.0 + .5, .025))); }
        else if (pat == 8u) { vec2 c = q * vec2(11.0, 22.0); float row = floor(c.y), f = 0.0; for (int i = 0; i < 3; i++) { float y = row - float(i); vec2 d = vec2(fract(c.x + .5 * mod(y, 2.0)) - .5, (c.y - y) * .5); float l = length(d); if (l < .62) f = step(.5, fract(l * 4.8)); } s.alb = mix(base, lt, .75 * f * smoothstep(.008, .002, px)); }
        else if (pat == 9u) { vec2 c = q * 8.5, i = floor(c); vec3 r = h32(i + 3.0); vec2 d = fract(c) - .5 - (r.xy - .5) * .35; float an = atan(d.y, d.x) + r.z * 6.0, f = .20 + .11 * abs(cos(an * 2.5)); float l = length(d); vec3 pc = r.z < .5 ? vec3(.88, .82, .76) : vec3(.80, .22, .24); s.alb = mix(base, pc, smoothstep(.02, -.02, l - f)); s.alb = mix(s.alb, vec3(.85, .60, .12), smoothstep(.02, -.02, l - .07)); }
        else if (pat == 10u) { vec2 c = q * 15.0; c.x += .5 * mod(floor(c.y), 2.0); vec2 d = fract(c) - .5; float l = length(d), an = atan(d.y, d.x), fl = smoothstep(.03, -.03, abs(l - .24 - .09 * cos(an * 6.0)) - .035) + smoothstep(.02, -.02, l - .07); vec2 nn = abs(fract(q * 130.0) - .5); float net = smoothstep(.36, .42, max(nn.x, nn.y)) * smoothstep(.003, .0008, px); s.alb = mix(base * .80, lt, sat(fl) * .85 + net * .35 * (1.0 - sat(fl))); }
        bool front = o.z > .03 && oN.z * sign(oN.z) > .3; float ax = abs(o.x);
        if (cut == 1u && front) {                         // open jacket over shirt and tie
            float w = .062 * smoothstep(1.10, 1.40, o.y); float in_ = smoothstep(fw * .1 + aa, -aa, ax - w); vec3 tie = .5 * h32(vec2(floor(seed * 97.0), 4.0)) * vec3(.8, .5, .8) + .02;
            s.alb = mix(s.alb, base * 1.35, smoothstep(aa, -aa, ax - w - .024) * step(1.10, o.y)); s.alb = mix(s.alb, vec3(.86), in_); s.alb = mix(s.alb, tie, in_ * smoothstep(aa, -aa, ax - .011 - .010 * smoothstep(1.35, 1.12, o.y)));
            s.alb = mix(s.alb, dk, .7 * smoothstep(aa, -aa, ax - .0015) * step(o.y, 1.10)); for (int i = 0; i < 2; i++) s.alb = mix(s.alb, dk, blob(vec2(o.x - .014, o.y - 1.075 + float(i) * .075), vec2(.007), aa));
        } else if (cut == 2u && front) {                  // school blazer: three buttons, no tie
            float w = .050 * smoothstep(1.17, 1.41, o.y), n = .022 * smoothstep(1.32, 1.42, o.y); s.alb = mix(s.alb, base * 1.5, smoothstep(aa, -aa, abs(ax - w - .022) - .0012) * step(1.17, o.y)); s.alb = mix(s.alb, vec3(.86), smoothstep(aa, -aa, ax - w)); s.alb = mix(s.alb, vec3(.62, .60, .60), smoothstep(aa, -aa, abs(ax - n) - .0014) * step(1.32, o.y));
            for (int i = 0; i < 3; i++) s.alb = mix(s.alb, dk * .5, blob(vec2(o.x - .012, o.y - 1.135 + float(i) * .075), vec2(.0075), aa));
        } else if (cut == 7u && front) {                  // coach jacket: snaps
            s.alb = mix(s.alb, dk, .5 * smoothstep(aa, -aa, abs(o.x - .018) - .0012)); for (int i = 0; i < 5; i++) s.alb = mix(s.alb, vec3(.85), blob(vec2(o.x, o.y - 1.36 + float(i) * .10), vec2(.0065), aa)); s.alb = mix(s.alb, dk, .5 * smoothstep(aa, -aa, abs(ax - .085 - (1.02 - o.y) * .3) - .0014) * step(.94, o.y) * step(o.y, 1.06));
        } else if (cut == 8u && front) {                  // gakuran: stand collar, five gold buttons
            s.alb = mix(s.alb, dk * .6, smoothstep(aa, -aa, abs(o.x - .012) - .0012)); s.alb = mix(s.alb, vec3(.86), smoothstep(aa, -aa, abs(o.y - 1.474) - .0022));
            for (int i = 0; i < 5; i++) { float b = blob(vec2(o.x, o.y - 1.375 + float(i) * .092), vec2(.0095), aa); s.alb = mix(s.alb, vec3(.92, .68, .22), b); s.metal = max(s.metal, b * .9); s.rough = mix(s.rough, .22, b); }
        } else if (cut == 9u && front) {                  // worn open over what is beneath
            float w = .034 + .03 * smoothstep(1.1, 1.40, o.y); if (ax < w) discard; s.alb = mix(s.alb, dk, .5 * smoothstep(aa, -aa, abs(ax - w - .004) - .0015));
        } else if (cut == 10u) {                          // summer staff shirt: the line across the back
            if (o.z < -.03) { float x = o.x * 10.0, y = 1.27 + .012 * sin(x * 3.0) + .008 * sin(x * 7.0 + 1.0); float in_ = step(abs(o.x), .115); s.alb = mix(s.alb, vec3(.10, .32, .26), in_ * smoothstep(aa, -aa, abs(o.y - y) - .0018)); float st = (fract((o.x + .115) / .0164) - .5) * .0164; s.alb = mix(s.alb, vec3(.10, .32, .26), in_ * blob(vec2(st, o.y - y), vec2(.0042), aa)); }
            else if (front) { s.alb = mix(s.alb, dk, .3 * smoothstep(aa, -aa, abs(ax - .013) - .001)); s.alb = mix(s.alb, vec3(.10, .32, .26), blob(vec2(o.x - .075, o.y - 1.29), vec2(.020, .011), aa)); for (int i = 0; i < 5; i++) s.alb = mix(s.alb, vec3(.5), blob(vec2(o.x, o.y - 1.36 + float(i) * .08), vec2(.0055), aa)); }
        } else if (cut == 3u && front) {                  // zip, pocket and cords
            s.alb = mix(s.alb, vec3(.6), smoothstep(aa, -aa, ax - .0018)); s.alb = mix(s.alb, dk, .6 * smoothstep(aa, -aa, abs(ax - .075 - (1.03 - o.y) * .35) - .0018) * step(.95, o.y) * step(o.y, 1.08)); s.alb = mix(s.alb, vec3(.85), smoothstep(aa, -aa, abs(ax - .028) - .0022) * step(1.26, o.y) * step(o.y, 1.39));
        } else if (cut == 4u && front) {                  // kimono: left side over right
            float y = 1.44 - o.y; float e = abs(o.x + (o.y > 1.16 ? y * .42 - .075 : 0.0)); float e2 = abs(o.x - y * .42 + .075); if (o.y > 1.16) { s.alb = mix(s.alb, vec3(.86, .84, .78), smoothstep(aa, -aa, min(e, o.x < 0.0 || y > .176 ? 1.0 : e2) - .010)); if (y < .17) s.alb = mix(s.alb, vec3(.72, .48, .36), smoothstep(aa, -aa, ax - .066 + y * .42)); }
        } else if (cut == 5u && front) {                  // uniform: two rows of brass
            for (int i = 0; i < 4; i++) { float b = blob(vec2(ax - .038, o.y - 1.30 + float(i) * .085), vec2(.008), aa); s.alb = mix(s.alb, vec3(.85, .62, .22), b); s.metal = max(s.metal, b * .9); s.rough = mix(s.rough, .25, b); }
            float w = .04 * smoothstep(1.32, 1.41, o.y); s.alb = mix(s.alb, vec3(.86), smoothstep(aa, -aa, ax - w)); s.alb = mix(s.alb, vec3(.03, .05, .12), smoothstep(aa, -aa, ax - .009) * step(1.33, o.y));
        } else if (cut == 6u && front) { s.alb = mix(s.alb, dk, .35 * smoothstep(aa, -aa, abs(ax - .014) - .0012)); for (int i = 0; i < 6; i++) s.alb = mix(s.alb, dk + .1, blob(vec2(o.x, o.y - 1.38 + float(i) * .075), vec2(.0055), aa)); }
        float k = smoothstep(.02, .002, px);              // soft folds
        #define FOLD(p) ((texture(tNoise, vec2((p).x * .9 + (p).z * .7, (p).y * .35)).r) * .016)
        float h = FOLD(o); s.n = relief(gn, pX, pY, (FOLD(o + oX) - h) * k, (FOLD(o + oY) - h) * k); s.alb *= 1.0 + .35 * rim;
    }
    if (vPar.w > .5) s.emi += s.alb * vec3(1., .93, .80) * (vPar.w - 1.0) * (.55 + .45 * sat(gn.y)) * .42 * s.ao;
}

// ---- the ground: what grows where. cover() is repeated by turf_cover() in src/scatter.odin, which plants the blades.
float cover(vec4 L, float n1, float mid, float nl, float slope) {
    float g = smoothstep(.35, .60, L.a * 1.5 - .25 + (n1 - .5) + (mid - .5) * .5);
    float u = smoothstep(.50, .57, nl * .55 + n1 * .45 + (mid - .5) * .34 + slope * 2.2);
    return max(g, u);
}
vec3 turfColour(float t, float dry) {                     // dry: 0 lush, 1 straw
    float se = truesun.w; dry += se > 2.5 ? .66 : se > 1.5 ? .40 : se < .5 ? .16 : .08;
    return mix(mix(vec3(.040, .056, .020), vec3(.130, .150, .058), t), mix(vec3(.13, .102, .055), vec3(.31, .255, .145), t), sat(dry));
}
vec3 stones(vec2 p, out float hgt) {                      // crushed rock: albedo and height
    vec4 a = texture(tNoise, p); hgt = a.b; return mix(vec3(.17, .150, .130), vec3(.36, .335, .30), a.a) * (.35 + a.b * .95);
}
// tangents of a wall whose uv is metres along and up
void wallFrame(vec3 pX, vec3 pY, vec2 uv, out vec3 T, out vec3 B) {
    vec2 dx = dFdx(uv), dy = dFdy(uv); float det = dx.x * dy.y - dx.y * dy.x; float s = det < 0.0 ? -1.0 : 1.0;
    T = normalize((pX * dy.y - pY * dx.y) * s + 1e-9); B = normalize((pY * dx.x - pX * dy.x) * s + 1e-9);
}
float groove(float x, float w, float aa) { float d = abs(fract(x + .5) - .5); return (1.0 - smoothstep(w, w + aa + 1e-4, d)) * min(1.0, 2.0 * w / max(aa, 1e-4)); }
void cladding(inout Surf s, vec3 gn, vec3 pX, vec3 pY, vec2 uv, float seed, uint kind, float dist) {
    vec3 T, B; wallFrame(pX, pY, uv, T, B); vec2 aa = fwidth(uv); float near = smoothstep(45.0, 6.0, dist);
    float grit = texture(tNoise, uv * .9 + seed).g, blot = texture(tNoise, uv * .07 + seed * 3.0).r, mid = texture(tNoise, uv * .45 + seed).r; vec2 tilt = vec2(0); float gap = 0.0;
    s.rough = .86;
    if (kind == 0u) {                                     // lapped boards, joints staggered
        float r = uv.y / .165, id = floor(r), f = fract(r), k = smoothstep(.12, .02, aa.y);
        gap = max((1.0 - smoothstep(.0, .09 + aa.y * 2.0, f)) * .62, .5 * groove(uv.x / 3.03 + h11(id + seed * 40.0) , .0016, aa.x / 3.03)) * k; tilt.y = (.16 - f * .05) * k;
        s.alb *= .95 + .08 * h12(vec2(id, floor(uv.x / 3.03 + h11(id + seed * 40.0)))); s.rough = .62;
    } else if (kind == 1u) {                              // sprayed mortar with the odd crack
        float a = texture(tNoise, uv * 1.7).g, b = texture(tNoise, uv * 1.7 + vec2(.004, 0)).g, c = texture(tNoise, uv * 1.7 + vec2(0, .004)).g; tilt = vec2(b - a, c - a) * 1.3 * near;
        float cr = abs(texture(tNoise, uv * .12 + seed * 7.0).r - .5); gap = (1.0 - smoothstep(.0, .004 + aa.x * .3, cr)) * .45 * smoothstep(.55, .7, blot) * near; s.alb *= .90 + .18 * grit;
    } else if (kind == 2u) {                              // moulded stone-pattern panels
        float r = uv.y / .075, id = floor(r); float x = uv.x / .30 + .5 * mod(id, 2.0) + h11(id) * .2; float k = smoothstep(.06, .012, aa.y);
        gap = max(groove(r, .06, aa.y / .075), groove(x, .014, aa.x / .30)) * k * .75; s.alb *= mix(1.0, .82 + .34 * h12(vec2(floor(x), id) + seed), k); gap = max(gap, groove(uv.x / .91, .004, aa.x / .91));
        tilt = vec2(0, (fract(r) - .5) * .25) * k;
    } else if (kind == 3u) {                              // ribbed coated steel
        float w = uv.x / .115 * 6.283, k = smoothstep(.06, .015, aa.x); tilt.x = cos(w) * abs(cos(w)) * .55 * k; gap = smoothstep(.75, 1.0, -sin(w)) * .35 * k; s.rough = .42; s.metal = .25;
    } else if (kind == 4u) {                              // upright cedar boards, scorched or silvered
        float r = uv.x / .14, id = floor(r), k = smoothstep(.07, .02, aa.x); float g = texture(tNoise, vec2(uv.x * 3.1 + id * .37, uv.y * .10)).g; s.alb *= .55 + .85 * g; s.alb = mix(s.alb, vec3(.20, .185, .165), smoothstep(.45, .8, mid) * .35);
        s.alb *= .85 + .3 * h11(id + seed * 90.0); gap = groove(r, .045, aa.x / .14) * k * .9; tilt.x = (g - .5) * .3 * near; s.rough = .9;
    } else {                                              // glazed mosaic tile
        vec2 t = uv / vec2(.10, .052); t.x += .5 * mod(floor(t.y), 2.0); float k = smoothstep(.045, .008, aa.y); gap = max(groove(t.x, .03, aa.x / .10), groove(t.y, .055, aa.y / .052)) * k * .55; s.alb *= mix(1.0, .88 + .22 * h12(floor(t)), k);
        tilt = (h32(floor(t)).xy - .5) * .05 * k; s.rough = mix(.38, .85, gap);
    }
    s.n = normalize(gn - T * tilt.x - B * tilt.y);
    // weather: rain runs down in streaks, soil splashes up, corners stay damp
    float streak = texture(tNoise, vec2(uv.x * .55 + seed, uv.y * .018 + seed)).g * texture(tNoise, vec2(uv.x * .13, uv.y * .03) + seed).r;
    float dirt = smoothstep(.22, .50, streak) * .30 + smoothstep(1.3, .2, uv.y + mid) * .30 + (blot - .5) * .22;
    s.alb *= (1.0 - dirt * vec3(.85, .95, 1.10)) * (1.0 - gap * .62); s.alb *= .70; s.ao *= .62 + .38 * smoothstep(-.3, 1.6, uv.y); s.ao *= 1.0 - gap * .4;
}
// A room behind the glass: walls, floor and back are found by following the eye through the pane.
void glazed(inout Surf s, vec3 gn, vec3 v, vec3 pX, vec3 pY, vec2 uv, vec2 size, float seed, uint kind, float nite) {
    vec3 T, B; vec2 m = uv * size; wallFrame(pX, pY, m, T, B); vec3 d = vec3(dot(-v, T), dot(-v, B), max(-dot(-v, gn), .06));
    float lit = step(kind == 2u ? .25 : .50, h11(seed * 311.0 + .3)) * smoothstep(.25, .75, nite), r1 = h11(seed * 97.0 + 1.0), r2 = h11(seed * 53.0 + 2.0), r3 = h11(seed * 29.0 + 3.0);
    vec3 lamp = mix(vec3(1., .74, .44), vec3(.88, .94, 1.), step(.70, r2));
    s.rough = .05; s.n = normalize(gn + (texture(tNoise, uv * .3 + seed * 5.0).rgb - .5) * .012);
    if (kind == 1u) { float g = texture(tNoise, m * 7.0).g; s.alb = vec3(.30, .34, .34) * (.75 + .4 * g) * (.75 + .25 * uv.y); s.rough = .25; s.n = normalize(gn + (vec3(g, texture(tNoise, m * 7.0 + .3).g, .5) - .5) * .25); s.emi = lamp * lit * (.22 + .1 * g); return; }
    if (kind == 3u) { vec2 q = m / vec2(.24, .30); vec2 a = fwidth(q); float bar = max(groove(q.x, .05, a.x), groove(q.y, .04, a.y)); s.alb = mix(vec3(.66, .63, .55) * (.92 + .1 * texture(tNoise, m).g), vec3(.09, .06, .04), bar); s.rough = .9; s.emi = vec3(1., .72, .42) * (1.0 - bar) * smoothstep(.3, .8, nite) * .30; return; }
    float depth = kind == 2u ? 4.5 : 3.0; vec2 lo = vec2(-.5 - r1, -max(.05, 2.0 - size.y)), hi = vec2(size.x + .4 + r2, size.y + .35);
    vec3 p0 = vec3(m, 0.0), q = vec3(depth); q.x = d.x > 0.0 ? (hi.x - m.x) / d.x : (lo.x - m.x) / min(d.x, -1e-4); q.y = d.y > 0.0 ? (hi.y - m.y) / d.y : (lo.y - m.y) / min(d.y, -1e-4); q.z = depth / d.z;
    float t = min(q.x, min(q.y, q.z)); vec3 h = p0 + d * t; vec3 wall = mix(vec3(.55, .50, .42), vec3(.50, .53, .55), r3), c;
    if (t == q.z) { c = wall; vec2 k = h.xy / vec2(.9, .7) + seed * 9.0, f = fract(k); float o = h12(floor(k)); if (o > .45) c = mix(c, .5 * h32(floor(k) + 3.0) + .06, step(.12, f.x) * step(f.x, .85) * step(.1, f.y) * step(f.y, .4 + o * .5)); }
    else if (t == q.y) c = d.y < 0.0 ? vec3(.26, .17, .10) * (.8 + .4 * step(.5, fract(h.x * 3.0))) : vec3(.62); else c = wall * .85;
    float fall = exp(-h.z * .55); s.alb = c * fall * .30; s.emi = c * lamp * lit * (.55 + .5 * r1) * (1.0 - .25 * h.z / depth);
    if (kind == 2u) { vec2 k = vec2((m.x + d.x * .5 / d.z), (m.y + d.y * .5 / d.z)); float sh = step(fract(k.y / .55), .55) * step(k.y, 1.35); vec2 g = vec2(k.x / .17, floor(k.y / .55)); vec3 goods = h32(floor(g) + seed * 71.0); if (sh * step(.15, fract(g.x)) > .5 && goods.z > .2) { s.alb = goods * .22 + .02; s.emi = goods * lamp * lit * .5; } }
    else {                                                // lace in front, heavy curtains drawn part of the way
        vec2 k = m + d.xy * (.10 / d.z); float x = k.x / size.x, open = .10 + .32 * r2, side = max(step(x, open), step(1.0 - open * step(.4, r3), x)); float folds = .5 + .5 * sin(k.x * 46.0 + sin(k.x * 9.0 + seed * 30.0) * 2.0);
        folds = mix(folds, .5, smoothstep(.02, .10, fwidth(k.x))); vec3 cloth = mix(vec3(.46, .41, .33), .30 + .16 * h32(vec2(seed * 77.0, 4.0)), step(.5, r1));
        if (r3 > .30) { float lace = .62 + .2 * folds; s.alb = mix(s.alb, vec3(.44, .44, .42) * (.55 + .5 * folds), lace); s.emi = mix(s.emi, lamp * lit * .34 * (.7 + .3 * folds), lace); }
        s.alb = mix(s.alb, cloth * (.35 + .6 * folds), side); s.emi = mix(s.emi, cloth * lamp * lit * (.3 + .5 * folds), side);
    }
    float edge = min(min(m.x, size.x - m.x), min(m.y, size.y - m.y)); s.ao *= .55 + .45 * smoothstep(0.0, .16, edge); s.alb *= .6 + .4 * smoothstep(0.0, .10, size.y - m.y);
}

void main() {
    float dist = length(vRel); vec3 wp = vRel + cam.xyz; vec3 v = -vRel / dist;
    vec3 gn = normalize(vN); if (dot(gn, v) < 0.0 && vMat.x != 1u && vMat.x != 13u) gn = -gn;
    Surf s; s.alb = vCol.rgb * vCol.rgb; s.n = gn; s.emi = vec3(0); s.rough = .7; s.metal = 0.0; s.ao = vCol.a; s.trans = 0.0; s.inside = 0.0; s.coat = 0.0;
    float P = float(vMat.y) / 255.0, night = suncol.w, wet = wx.y, outdoors = 1.0, alpha = 1.0;
    vec4 nz = texture(tNoise, wp.xz * .11), nl = texture(tNoise, wp.xz * .013);
    float detail = smoothstep(70.0, 8.0, dist);
    uint m = vMat.x;
    bool car = TRAIN && vPar.y > 1.9; float lampOn = car ? vPar.y - 2.0 : vPar.y;
    vec3 pX = dFdx(vRel), pY = dFdy(vRel); oX = dFdx(vObj); oY = dFdy(vObj); oN = normalize(cross(oX, oY) + 1e-12);
    float px = max(length(oX), length(oY)) + 1e-6;        // metres per pixel
    if (TOWN && (m == 1u)) {                                        // terrain
        vec2 uv = (wp.xz - map.xy) / map.zw; vec4 L = texture(tLand, uv); vec2 rd = texture(tRoad, uv).rg;
        float slope = 1.0 - gn.y, n1 = nz.r, n2 = texture(tNoise, wp.xz * .9).g, mid = texture(tNoise, wp.xz * .5).r, big = texture(tNoise, wp.xz * .0041).r;
        float fineK = smoothstep(55.0, 6.0, dist); float sw = smoothstep(.3, .6, L.g + (n1 - .5) * .3), green = cover(L, n1, mid, nl.g, slope) * (1.0 - sw);
        // yards: gravel, trodden earth, old concrete or patched asphalt, one kind to a neighbourhood
        float sh; vec3 rock = stones(wp.xz * 1.45, sh); vec3 earth = mix(vec3(.105, .078, .054), vec3(.215, .175, .130), mid) * (.70 + n2 * .6);
        vec3 conc = vec3(.265, .258, .240) * (.66 + n2 * .30 + mid * .38) * (.8 + nl.r * .4); vec2 slab = abs(fract(wp.xz / vec2(2.7, 3.6)) - .5); conc *= 1.0 - .55 * smoothstep(.492, .498, max(slab.x, slab.y)) * detail; conc *= 1.0 - .5 * smoothstep(.62, .78, nl.r);
        vec3 patchy = vec3(.092, .092, .094) * (.55 + n2 * .9) * (.75 + mid * .5); float crack = abs(texture(tNoise, wp.xz * .19).r - .5); float cr = (1.0 - smoothstep(.002, .010, crack)) * detail; patchy *= 1.0 - .5 * cr; conc *= 1.0 - .4 * cr;
        float pick = big + (mid - .5) * .05; if (pick < .42) pick = mix(pick, .45, step(.035, slope)); float pa = fwidth(pick) + .0015; vec3 ur = mix(mix(rock, earth, smoothstep(.45, .62, n1)), earth, smoothstep(.42 - pa, .42 + pa, pick)); ur = mix(ur, patchy, smoothstep(.52 - pa, .52 + pa, pick)); ur = mix(ur, conc, smoothstep(.62 - pa, .62 + pa, pick));
        ur = mix(ur, earth * .75, .6 * detail * smoothstep(.007, .0, min(abs(pick - .52), abs(pick - .62))));   // soil gathers where one meets the other
        float loose = 1.0 - smoothstep(.42 - pa, .42 + pa, pick);
        // under the blades: matted leaves and soil, clumped at three sizes
        float clump = texture(tNoise, wp.xz * .23).g; vec3 gr = turfColour(sat(n2 * .55 + clump * .55 - .12), (nl.r - .5) * 1.3 + (n1 - .5) * .5); gr *= .62 + .75 * mid; gr = mix(gr, earth * .8, smoothstep(.62, .78, texture(tNoise, wp.xz * .31 + .4).r) * .7);
        vec3 fo = mix(vec3(.040, .036, .020), vec3(.085, .075, .036), n2) * (.5 + mid); fo = mix(fo, turfColour(n2, .1), smoothstep(.45, .6, n1));
        vec3 sa = mix(vec3(.31, .265, .20), vec3(.20, .172, .135), n1) * (.80 + n2 * .4); sa *= 1.0 - .25 * smoothstep(.5, .7, mid);
        vec3 a = mix(ur, gr, green); a = mix(a, fo, smoothstep(.25, .6, L.r + (n1 - .5) * .5)); a = mix(a, sa, sw);
        float damp = smoothstep(.9, .1, wp.y + n1 * .5) * sw; a *= 1.0 - damp * .55; s.rough = mix(.94, .35, damp);
        vec3 bn = bump(gn, wp, .9, 1.5 * fineK); bn = normalize(bn + (bump(gn, wp, .23, 1.0) - gn) * (.4 + green) * smoothstep(160.0, 20.0, dist)); s.n = mix(bn, gn, .15);
        s.ao *= mix(1.0, .55 + .65 * n2, green * fineK) * mix(1.0, .6 + .5 * sh, loose * (1.0 - green) * fineK);
        // steep ground: masonry in town, layered tuff on the capes
        float steep = smoothstep(.13, .19, slope + (mid - .5) * .03) * (1.0 - sw) * (1.0 - .8 * smoothstep(.2, .5, L.r));
        if (steep > 0.0) {
            float hx = abs(gn.x) > abs(gn.z) ? wp.z : wp.x; vec2 w = vec2(hx, wp.y * 1.35), st = vec2(w.x + w.y, w.x - w.y) / .52, id = floor(st), f = abs(fract(st) - .5); float j = smoothstep(.44, .49, max(f.x, f.y));
            vec3 wallc = vec3(.215, .205, .185) * (.60 + .55 * h12(id)) * (.6 + n2 * .7) * (1.0 - .75 * j); wallc = mix(wallc, gr * .8, smoothstep(.52, .66, n1 + (mid - .5) * .5));
            float bed = texture(tNoise, vec2(hx * .012, wp.y * .16 + n1 * .10)).g; vec3 tuff = mix(vec3(.15, .125, .095), vec3(.31, .275, .215), bed) * (.6 + mid * .7); tuff = mix(tuff, gr * .75, smoothstep(.46, .60, n1 + (nl.g - .5) * .5));
            float town = smoothstep(.25, .5, L.b) * (1.0 - smoothstep(.05, .20, L.r)); a = mix(a, mix(tuff, wallc, town), steep); s.ao *= 1.0 - .35 * j * town * steep; s.n = normalize(s.n + vec3(0, (bed - .5) * .8 * (1.0 - town), 0) * steep);
        }
        float e = (rd.x * 255.0 - 128.0) / 16.0, cl = rd.y * 255.0 / 32.0, aa = max(fwidth(e), .02);
        float road = (1.0 - smoothstep(-aa, aa, e)) * (1.0 - sw * .85);
        if (road > 0.0) {
            vec3 as = vec3(.090, .090, .092) * (.50 + n2 * .95) * (.80 + nl.r * .45); as *= 1.0 - .55 * cr; as *= 1.0 - .28 * smoothstep(.60, .64, texture(tNoise, wp.xz * .021 + .3).r); as *= 1.0 + .16 * (smoothstep(.5, .0, abs(cl - .9)) + smoothstep(.5, .0, abs(cl - 2.4)));
            float worn = smoothstep(.42, .7, nl.g); as *= 1.0 + worn * .25;
            float major = step(rd.y, .9) * step(cl - e, 4.6);   // only the major road's own edge
            float w = line(e + .22, .075, aa) * major, d = line(cl, .075, aa) * step(.35, fract((wp.x + wp.z) * .1));
            as = mix(as, vec3(.62), (w + d * major) * smoothstep(.2, .55, n2 + .32) * .85);
            float track = smoothstep(.55, .10, min(abs(cl - .9), abs(cl - 2.4))), seal = smoothstep(.0035, .0015, abs(texture(tNoise, wp.xz * .043 + .7).r - .5)) * detail; as *= 1.0 - .55 * seal;   // tar in the long cracks
            float asr = .84 - .14 * track - .35 * seal;
            vec2 mg = floor(wp.xz / 19.0), mc = (mg + .2 + .6 * h32(mg + 3.0).xy) * 19.0; vec2 mv = wp.xz - mc; float ml = length(mv);
            if (ml < .40 && texture(tRoad, (mc - map.xy) / map.zw).x * 255.0 - 128.0 < -12.0) {                  // cast-iron cover in its concrete collar
                float ma = fwidth(ml) + .002, in_ = 1.0 - smoothstep(.30 - ma, .30 + ma, ml), at = atan(mv.y, mv.x); vec2 cw = abs(fract(mv / .052) - .5); float stud = smoothstep(.20, .30, max(cw.x, cw.y)) * step(ml, .235) + step(.26, ml) * step(ml, .285) + step(.235, ml) * step(ml, .26) * step(.0, sin(at * 24.0));
                as = mix(mix(as, vec3(.20, .19, .175) * (.7 + .5 * n2), 1.0 - smoothstep(.385 - ma, .385 + ma, ml)), vec3(.075, .070, .066) * (.55 + .75 * stud), in_); as *= 1.0 - .7 * line(ml - .30, .006, ma); asr = mix(asr, .48, in_ * stud); }
            a = mix(a, as, road); s.rough = mix(s.rough, asr, road); s.n = normalize(mix(s.n, bump(gn, wp, 1.3, .30 * fineK), road));
        } else { float kerb = line(e - .19, .19, aa) * sat(L.b * 1.8) * (1.0 - sw); vec3 gut = vec3(.225, .22, .205) * (.65 + n2 * .6) * (.7 + mid * .5); gut *= 1.0 - .6 * line(e - .36, .012, aa) - .45 * line(e - .03, .02, aa); gut *= 1.0 - .5 * groove((wp.x + wp.z) / .85, .010, fwidth(wp.x + wp.z) / .85) * detail; a = mix(a, gut, sat(kerb)); }
        s.alb = a;
        float pud = smoothstep(.50, .57, nl.r + nz.r * .13) * road * smoothstep(.4, 1.0, wet) * step(.97, gn.y);
        if (pud > 0.0) { s.rough = mix(s.rough, .04, pud); s.alb *= 1.0 - .35 * pud;
            vec2 q = wp.xz * 3.0; float t = cam.w * 2.0 + h12(floor(q)) * 6.0; float rr = length(fract(q) - .5) - fract(t) * .5;
            s.n = normalize(mix(s.n, vec3(0, 1, 0), pud) + vec3(1, 0, 1) * sin(rr * 40.0) * .12 * exp(-abs(rr) * 18.0) * wx.x * pud); }
    } else if (TOWN && (m == 2u || m == 3u || m == 19u)) {          // building walls
        float grime = texture(tNoise, vec2(vUV.x * .06 + P, vUV.y * .02)).r; float siding = m == 2u ? line(fract(vUV.y * 3.3) - .5, .06, fwidth(vUV.y * 3.3)) : 0.0;
        s.alb *= (.80 + .35 * grime) * .68; s.alb *= 1.0 - siding * .18 * step(.5, h11(P * 91.0)) * detail;
        s.ao *= smoothstep(-.4, 2.2, vUV.y) * .45 + .55; s.rough = .85;
        facade(s, vUV, P * 255.0, float(vMat.z), m == 3u ? 1 : m == 19u ? 2 : 0, vRel, dist);
    } else if (TOWN && (m == 4u)) {                                 // kawara tiles
        vec2 t = vUV * vec2(3.6, 3.9); float aa = fwidth(t.x) + fwidth(t.y); float k = smoothstep(1.4, .4, aa);
        float wv = sin(t.x * 6.283), row = fract(t.y);
        s.alb *= (.78 + .3 * h12(floor(t))) * mix(1.0, .62 + .38 * smoothstep(0.0, .22, row) , k); s.alb *= .8 + nl.r * .4;
        vec3 tx = normalize(cross(vec3(0, 1, 0), gn) + 1e-4); vec3 up = normalize(cross(gn, tx) + 1e-4); up *= up.y < 0.0 ? -1.0 : 1.0; s.n = normalize(gn + tx * cos(t.x * 6.283) * .55 * k - up * (.30 - row * .15) * k); s.ao *= mix(1.0, (.55 + .45 * smoothstep(-1.0, .2, wv)) * (.55 + .45 * smoothstep(.0, .25, row)), k); float moss = smoothstep(.56, .74, texture(tNoise, vUV * .16 + P).r); s.alb = mix(s.alb, vec3(.10, .105, .062), moss * .45); s.rough = .46 + .25 * nz.g + moss * .2;
    } else if (!LEAF && !CROWD && (m == 5u)) { s.alb *= (.42 + .42 * nz.r) * (.75 + .5 * texture(tNoise, vUV * vec2(.35, .04)).g); s.alb = mix(s.alb, s.alb * vec3(.75, .45, .28), smoothstep(.62, .78, texture(tNoise, vUV * .23).r) * .6); s.rough = .8; float c = sin(vUV.x * 25.0) * smoothstep(.12, .03, fwidth(vUV.x)); s.n = normalize(gn + normalize(cross(gn, vec3(.3, .1, 1))) * c * .25 * P);
    } else if (TOWN && (m == 6u)) {                                 // ballast: cells as stones
        float h0, h1, h2, k = smoothstep(34.0, 3.0, dist); vec2 q = wp.xz * .52; s.alb = stones(q, h0); stones(q + vec2(.0022, 0), h1); stones(q + vec2(0, .0022), h2);
        s.n = normalize(gn - vec3(h1 - h0, 0, h2 - h0) * 6.5 * k); s.ao *= mix(1.0, .35 + .80 * h0, k); s.alb *= .72 + .5 * nz.r;
        float rust = sat(1.0 - abs(abs(vUV.x) - .56) * 2.6); s.alb = mix(s.alb, s.alb * vec3(.95, .62, .42), rust * .75); s.alb *= 1.0 - .30 * smoothstep(.45, .0, abs(vUV.x)) * nl.r;   // brake dust and oil
        float bay = abs(fract((vUV.y - .2) / .64 + .5) - .5) * .64; s.ao *= mix(1.0, mix(.42, 1.0, smoothstep(.09, .19, bay)), step(abs(vUV.x), 1.12) * smoothstep(60.0, 15.0, dist)); s.rough = .95;   // shade beside the sleepers
    } else if (m == 7u || m == 18u) { float g = texture(tNoise, vUV * vec2(.9, .06)).g; s.alb *= .45 + g * .95; if (m == 7u) { float g2 = texture(tNoise, vUV * vec2(2.6, .11) + .4).g; s.alb *= 1.0 - .55 * smoothstep(.58, .74, g2); s.alb = mix(vec3(dot(s.alb, vec3(.33))), s.alb, .55); s.alb = mix(s.alb, s.alb * vec3(.98, .80, .66), nz.r * .5); s.alb *= .70 + .4 * nz.g; } s.n = bump(gn, wp, .8, 1.2 * detail); s.rough = m == 18u ? .6 : .92;
    } else if (TOWN && (m == 8u)) { float top = smoothstep(.7, .95, gn.y); s.metal = .9 * top; s.alb = mix(vec3(.13, .075, .045) * (.7 + nz.g * .6), vec3(.62, .61, .6), top); s.rough = mix(.85, .22, top);
    } else if (m == 9u) { float g = texture(tNoise, (abs(gn.y) > .5 ? wp.xz : vec2(wp.x + wp.z, wp.y)) * .17).r; s.alb *= .80 * (.55 + g * .55) * (.82 + .30 * texture(tNoise, (abs(gn.y) > .5 ? wp.xz : vec2(wp.x + wp.z, wp.y)) * .8).g); s.alb *= 1.0 - .45 * smoothstep(.5, .9, texture(tNoise, vec2((wp.x + wp.z) * .2, wp.y * .012)).r) * step(abs(gn.y), .5); s.n = bump(gn, wp, 1.1, .55 * detail); s.rough = .9;
    } else if (TOWN && (m == 11u)) {                                // brick
        vec2 b = vUV * vec2(4.4, 13.0); b.x += .5 * mod(floor(b.y), 2.0); vec2 f = fract(b); float k = smoothstep(.7, .15, fwidth(b.y));
        float mor = max(line(f.y, .09, .04), line(f.x, .035, .02)) * k; s.alb = mix(vec3(.30, .11, .065) * (.5 + h12(floor(b)) * .8), vec3(.30, .28, .25), mor); s.alb *= .6 + nz.r * .6; s.rough = .9; s.n = bump(gn, wp, .6, .6 * detail);
    } else if (LEAF && (m == 13u)) {                                // foliage
        float hgt = vCol.r;
        if (vMat.z == 1u) {                               // a spray of leaves drawn on a card
            float k; vec4 leaf = LEAFCARD(vUV, vMat.w, k);
            s.n = normalize(gn + vec3(leaf.b - .5, leaf.a - .5, fract(leaf.b * 7.0 + leaf.a * 3.0) - .5) * .7 * k); s.ao = vCol.a * mix(1.0, .72 + leaf.g * .5, k);
        } else s.ao = vCol.a;
        float n = texture(tNoise, vObj.xz * .21 + vObj.y * .17).g, k = texture(tNoise, vObj.xy * .53 + vObj.z * .39).g;
        float rim = dot(gn, v); if (vMat.z == 0u) { s.n = normalize(gn + (vec3(n, k, fract(n * 7.0 + k)) - .5) * 1.3); } float t = vPar.x;
        vec3 c = mix(vec3(.040, .072, .018), vec3(.120, .155, .042), t * .7 + n * .3);
        float se = truesun.w; if (se < .5) c = mix(c, vec3(.75, .47, .50), step(.86, t)); else if (se > 1.5 && se < 2.5) c = mix(c, mix(vec3(.42, .10, .03), vec3(.45, .28, .04), fract(t * 9.0)), step(.45, t)); else if (se > 2.5) c = mix(c, vec3(.16, .13, .08), step(.6, t) * .8);
        s.alb = c * (.55 + k * .8) * (vMat.z == 0u ? .45 : 1.0); s.trans = .6; s.rough = .62; s.ao *= .40 + .60 * hgt;
    } else if (TRAIN && (m == 12u)) {                                // glazing (alpha blended pass)
        s.alb = vec3(.02, .028, .03); s.rough = .04; alpha = mix(.18, .92, pow(1.0 - abs(dot(gn, v)), 3.0)); s.n = normalize(gn + (nz.rgb - .5) * .006);
        if (vMat.y > 0u) alpha *= .30;
        if (vMat.z == 3u) {                               // the shade a car stands in
            vec2 e = vCol.rg * 255.0 / vec2(80.0, 40.0) - .30, q = abs(vUV) - (e - .34); float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0); oCol = vec4(0, 0, 0, .80 * smoothstep(.42, -.22, d) * smoothstep(120.0, 60.0, dist)); oDepth = 1.0 / dist; return;
        }
        if (vMat.z == 4u) {                               // pools of its headlamps on the road
            float w = .16 + vUV.y * .75, b = exp(-pow((abs(vUV.x) - .12 - vUV.y * .10) / w * 2.2, 2.0)) * smoothstep(0.0, .10, vUV.y) * pow(1.0 - vUV.y, 1.6); oCol = vec4(vec3(1., .90, .72) * .16, b * .75 * vPar.x * smoothstep(200.0, 90.0, dist)); oDepth = 1.0 / dist; return;
        }
        if (vMat.z == 2u) {                               // instrument glass: only what it mirrors, plus a little dust
            vec3 r = reflect(-v, gn); float F = .04 + .96 * pow(1.0 - sat(dot(gn, v)), 5.0); vec3 cp = carPos(vRel);
            float w = cabp.x > .5 ? cabWindows(cp, carDir(r), .30) : .4; float dust = fbm(vObj, 5.0) * .035;
            vec3 sky = skyLod(normalize(vec3(r.x, abs(r.y) + .01, r.z)), 1.5) * w;
            float a = max(F * 1.3, .004) + dust; oCol = vec4((sky * F * 1.3 + skyLod(vec3(0, 1, 0), 5.0) * .5 * dust * vCol.a) / a, a); oDepth = 1.0 / dist; return;
        }
    } else if (m == 14u) { vec2 q = fract(vUV / .3) - .5; float d = smoothstep(.13, .09, length(fract(vUV * 13.33) - .5) * .35 + .0) ; s.alb = vec3(.62, .42, .03) * (.75 + nz.r * .35); s.alb *= 1.0 - .25 * max(line(q.x, .49, .01) < .5 ? 1.0 : 0.0, 0.0); s.alb *= .85 + .3 * d * detail; s.rough = .75;
    } else if (!LEAF && m == 15u) { vec4 t = SIGN(TRAIN && vMat.z == 4u ? vUV + vec2((floor(length(vPar.zw) + .5) - 1.0) * 132.0 / 4096.0, 0) : vUV); s.alb = t.rgb * t.rgb; s.rough = .4; s.emi = s.alb * P * (vMat.z == 1u ? 1.2 : vMat.z == 4u ? night * .10 : vMat.z >= 2u ? cabp.y * (vMat.z == 2u ? .22 : .45) : night * .85); if (t.a < .4) discard;
        if (dot(normalize(vN), v) < 0.0) { s.alb = vec3(.32, .33, .33); s.emi = vec3(0); }   // bare metal behind
        if (vMat.z == 2u) { s.metal = .55; s.rough = .36 + .25 * fbm(vObj, 6.0); s.alb *= .8 + .35 * fine(vObj, 9.0); }   // engraved plate
        if (vMat.z == 3u) s.rough = .55;
    } else if (m == 16u) { float on = vMat.z == 0u ? night : vMat.z == 1u ? 1.0 : vMat.z == 2u ? vPar.x : vMat.z == 3u ? vPar.y : vMat.z == 4u ? vPar.z : vPar.w; s.emi = s.alb * P * 14.0 * on; s.alb *= .35; s.rough = .3;
    } else if (TRAIN && (m == 17u)) {                                // coach enamel: brushed-on coats over sheet steel
        bool roof = vMat.z == 1u; float big = fbm(vObj, .9), sm = fine(vObj, 2.2), grit = fine(vObj, 11.0);
        float k = smoothstep(.02, .002, px);
        #define EN(p) ((fbm(p, .55) * .0045 + fine(p, 3.0) * .00022 * k))
        float h = EN(vObj); s.n = relief(gn, pX, pY, EN(vObj + oX) - h, EN(vObj + oY) - h);
        s.rough = .16 + .16 * sm; s.alb *= .93 + .12 * big;
        vec2 f = face(vObj); float run = texture(tNoise, vec2(f.x * 2.3, f.y * .10)).g * step(abs(oN.y), .6);
        float streak = smoothstep(.55, .85, run) * smoothstep(1.0, 1.9, 3.3 - vObj.y) ; s.alb = mix(s.alb, s.alb * .62 + vec3(.012, .010, .008), streak * .38); s.rough += streak * .18;
        float dust = smoothstep(1.55, .75, vObj.y + (big - .5) * .5); s.alb = mix(s.alb, vec3(.155, .125, .095) * (.7 + grit * .6), dust * (.28 + .30 * grit)); s.rough += dust * .35;
        if (roof) { float soot = smoothstep(.75, .1, abs(vObj.x)) * .55 + fbm(vObj, .35) * .5; s.alb = mix(s.alb, vec3(.035, .030, .027), sat(soot) * .62) * (.75 + grit * .5); s.rough = .82; }
        float chip = smoothstep(.80, .84, cells(vObj, 1.7) * .55 + grit * .5) * dust; s.alb = mix(s.alb, vec3(.10, .045, .025), chip);
    } else if (TRAIN && (m == 25u)) {                                // wrinkle paint
        float k = smoothstep(.0011, .00025, px);
        #define WR(p) (cells(p, 26.0) * .00030 + fine(p, 40.0) * .00010)
        float h = WR(vObj); s.n = relief(gn, pX, pY, (WR(vObj + oX) - h) * k, (WR(vObj + oY) - h) * k);
        float wear = fbm(vObj, 3.0), dust = fine(vObj, 7.0); s.rough = mix(.62, .46, k) + .15 * wear; s.alb *= .82 + .30 * wear; s.ao *= mix(1.0, .72 + .5 * cells(vObj, 26.0), k);
        s.alb += vec3(.030, .027, .022) * smoothstep(.55, .95, dust) * sat(gn.y);
        float edge = sat(length(fwidth(gn)) / (px * 260.0) - .45); s.alb = mix(s.alb, vec3(.30, .29, .27), sat(edge) * smoothstep(.45, .7, dust) * .6);   // paint rubbed off the corners
    } else if (!LEAF && (m == 26u)) {                                // brushed, turned or plated metal
        vec2 f = face(vObj); float k = smoothstep(.004, .0006, px), a = texture(tNoise, vec2(f.x * 1.5, f.y * 60.0)).g, smear = fbm(vObj, 7.0);
        s.metal = .95; s.rough = .07 + P * .62 + .16 * smear * smear + .05 * a * k; s.alb *= .90 + .14 * a * k - .10 * smear;
        s.n = normalize(gn + (a - .5) * .05 * k * P * normalize(pY)); 
    } else if (m == 27u) {                                // plush moquette
        vec2 f = face(vObj); float k = smoothstep(.0016, .0004, px), wv = weave(f); float d = abs(fract(f.x * 16.0) - .5) + abs(fract(f.y * 16.0) - .5);
        s.alb *= mix(1.0, 1.45, smoothstep(.17, .13, d) * (vMat.z == 1u ? 0.0 : .7)) * mix(.82, .55 + .55 * wv, k) * (.8 + .4 * fbm(vObj, 1.6));
        s.rough = .95; s.alb += s.alb * pow(1.0 - sat(dot(gn, v)), 3.0) * 1.6;
        #define PL(p) (fine(p, 14.0) * .0009)
        float h = PL(vObj); s.n = relief(gn, pX, pY, PL(vObj + oX) - h, PL(vObj + oY) - h);
    } else if (m == 28u) {                                // oiled floor boards, worn pale down the middle
        float bw = .088, x = vUV.x / bw, id = floor(x), fx = fract(x) - .5, z = vUV.y + h11(id + 3.0) * 7.0, id2 = floor(z / 2.6), aa = fwidth(x) + .004;
        float g = texture(tNoise, vec2(x * .35 + id * .37, z * .22 + id2)).g, ring = texture(tNoise, vec2(x * .9 + id * .7, z * .035)).r;
        s.alb *= (.70 + .45 * h11(id * 7.0 + id2)) * (.62 + .60 * g) * (.75 + .5 * ring);
        float gap = max(line(abs(fx) - .5, .035, aa), line((fract(z / 2.6) - .5) * 2.6 - 1.298, .003, fwidth(z)));
        float walk = smoothstep(.75, .1, abs(vUV.x)); s.alb = mix(s.alb, vec3(dot(s.alb, vec3(.33))) * vec3(1.25, 1.12, .95), walk * .35);
        s.alb *= 1.0 - gap * .85; s.rough = mix(.30, .55, walk * .7 + g * .3) + gap * .4; s.n = normalize(gn + vec3(g - .5, 0, 0) * .10);
    } else if (TRAIN && (m == 29u)) {                                // underframe: paint, brake dust, oil, rust
        if (vMat.z == 1u) {                               // hammered grey enamel on cab castings
            float k = smoothstep(.0016, .0004, px);
            #define HM(p) (cells(p, 9.0) * .0007)
            float h = HM(vObj); s.n = relief(gn, pX, pY, (HM(vObj + oX) - h) * k, (HM(vObj + oY) - h) * k); s.rough = .24 + .1 * fbm(vObj, 4.0); s.alb *= .85 + .3 * cells(vObj, 9.0);
        } else {
            float a = fbm(vObj, 1.4), g = fine(vObj, 6.0), k = smoothstep(.012, .002, px); s.rough = .45 + P * .4;
            s.alb = mix(s.alb, vec3(.128, .100, .076) * (.55 + g * .9), sat(.30 + .55 * sat(gn.y) + (a - .5) * 1.3) * .75);
            s.alb = mix(s.alb, vec3(.120, .062, .034), smoothstep(.64, .84, a * .6 + g * .5) * .45);
            float oil = smoothstep(.62, .75, fbm(vObj + 3.7, 1.1)); s.alb *= 1.0 - .55 * oil; s.rough = mix(s.rough, .28, oil * .8);
            #define UN(p) (fine(p, 9.0) * .0016 + cells(p, 5.0) * .0006)
            float h = UN(vObj); s.n = relief(gn, pX, pY, (UN(vObj + oX) - h) * k, (UN(vObj + oY) - h) * k);
        }
    } else if (m == 20u) { s.metal = .85; s.rough = .35 + P * .5; s.alb *= .8 + nz.g * .3;
    } else if (TRAIN && m == 21u) {                                  // lacquered paint, with metal flakes in it for most colours
        float flake = vMat.z == 1u ? P : fract(vPar.y); s.metal = flake * .75; s.rough = mix(.55, .38, flake); s.coat = 1.0;
        float near = smoothstep(.0035, .0008, px) * flake; if (near > 0.0) { vec3 q = floor(vObj / .0011); s.n = normalize(gn + (h32(q.xy + q.z * 17.0) - .5) * .30 * near); }
        float dirt = (vMat.w == 1u ? smoothstep(.75, .22, vObj.y) : .3) * (.25 + .9 * nz.g) * .45 + (nl.r - .4) * .10; dirt = sat(dirt * .8); s.alb = mix(s.alb, vec3(.21, .19, .16), dirt * .55); s.coat *= 1.0 - .75 * dirt; s.metal *= 1.0 - dirt; s.rough = mix(s.rough, .8, dirt);
        if (gn.y < -.6 && vMat.w == 1u) { s.alb = vec3(.02); s.coat = 0.0; s.metal = 0.0; s.rough = .9; }
    } else if (TRAIN && m == 40u) {                                  // car windows: a ray goes on into the cabin that is not there
        float hw = P * 1.5, belt = vCol.r * 3.0 + .55, zf = vCol.g * 12.0 - 6.0, zr = vCol.b * 12.0 - 6.0; vec2 f = normalize(vPar.zw); bool tinted = vMat.z == 1u;
        vec3 d = -v, r = vec3(d.x * f.y - d.z * f.x, d.y, d.x * f.x + d.z * f.y), o = vObj; vec3 amb = skyLod(vec3(0, 1, 0), 5.0), c = vec3(0); float best = 1e3; bool open = false;
        vec3 irr = suncol.rgb * max(sun.y, 0.0) * .5 + amb; hw -= .06; surroundings(wp, 1.5);
        { float t = ((r.x > 0.0 ? hw : -hw) - o.x) / (abs(r.x) < 1e-4 ? 1e-4 : r.x); t = t < .05 ? 1e3 : t; vec3 q = o + r * t; best = t; open = q.y > belt; c = vec3(.030) * irr; }
        { float t = (belt - .62 - o.y) / min(r.y, -1e-4); if (t > 0.0 && t < best) { best = t; open = false; c = vec3(.018) * irr; } }
        for (int i = 0; i < 2; i++) {                                 // seats: squab and headrest
            float z = i == 0 ? zf : zr, t = (z - o.z) / (abs(r.z) < 1e-4 ? 1e-4 : r.z); if (t > .02 && t < best) { vec3 q = o + r * t; float x = abs(q.x) - hw * .50;
                float sq = length(max(abs(vec2(x, q.y - belt + .26)) - vec2(hw * .30, .34), 0.0)) - .06, hd = length(max(abs(vec2(x, q.y - belt - .20)) - vec2(.07, .035), 0.0)) - .055;
                if (min(sq, hd) < 0.0) { best = t; open = false; float e = smoothstep(.0, -.05, min(sq, hd)); c = vec3(.050, .050, .054) * irr * (.35 + .65 * e) * (.55 + .45 * smoothstep(belt - .6, belt + .3, q.y)); } } }
        if (vPar.x >= 0.0) { float z = zf + .22, t = (z - o.z) / (abs(r.z) < 1e-4 ? 1e-4 : r.z); if (t > .02 && t < best) { vec3 q = o + r * t; vec2 e = vec2(q.x + hw * .50, q.y - belt);   // the driver, on the right
                if (length((e - vec2(0, .17)) / vec2(.085, .12)) < 1.0) { open = false; best = t; c = (e.y > .20 ? vec3(.022, .018, .016) : vec3(.33, .21, .15)) * irr * .6; }
                else if (length(max(abs(e + vec2(0, .24)) - vec2(.12, .17), 0.0)) < .10) { open = false; best = t; c = mix(vec3(.05, .09, .16), vec3(.35, .34, .32), h11(length(vPar.zw) * 3.7)) * irr * .5; } } }
        if (open) { vec3 w = d; c = localEnv(w, .10, irr * .8, wp) * (tinted ? .35 : .72); }
        s.emi = c * (tinted ? .22 : .78); s.alb = vec3(.004); s.rough = .035; if (vPar.x > .5) s.emi += vec3(.02, .018, .012) * night;
    } else if (TRAIN && m == 41u) {                                  // lamps and grilles, uv across the outline
        vec2 q = vUV; float on = vPar.x > .5 ? 1.0 : 0.0, brake = step(1.0, vPar.y); vec2 sz = 1.0 / max(fwidth(vUV) / px, vec2(1e-3));
        if (vMat.z == 0u) {                                          // clear lens over a chromed bowl with a projector in it
            float n = max(floor(sz.x / max(sz.y, .02) + .5), 1.0); vec2 e = vec2((fract(q.x * n) - .5) * sz.x / n, (q.y - .5) * sz.y); float R = min(sz.x / n, sz.y) * .40, l = length(e);
            vec3 t = normalize(cross(vec3(0, 1, 0), gn)); s.n = normalize(gn + (t * e.x + vec3(0, 1, 0) * e.y) / max(R, .01) * (l < R ? 1.1 : -.5)); s.metal = .95; s.alb = vec3(.62, .64, .66) * (.45 + .55 * smoothstep(R * 1.15, R * .75, l)); s.rough = .12;
            if (l < R * .55) { s.alb = vec3(.03, .035, .045); s.metal = 0.0; s.n = normalize(gn + (t * e.x + vec3(0, 1, 0) * e.y) / R * 1.2); s.rough = .05; }
            s.coat = 1.0; s.emi = vec3(1., .93, .80) * on * mix(1.2, 30.0, smoothstep(R * .75, R * .3, l)) * (.35 + .65 * max(night, .3));
        } else if (vMat.z == 1u) { vec2 g = abs(fract(q * sz / .022) - .5); float k = smoothstep(.02, .004, px); s.n = normalize(gn + vec3(g.x - .25, g.y - .25, 0) * .5 * k); s.rough = .25; s.coat = 1.0; s.alb *= .55 + .45 * smoothstep(.5, .3, max(g.x, g.y)); s.emi = vec3(1., .03, .015) * (on * .55 + brake * 3.2) * (.6 + .8 * smoothstep(.5, .1, max(g.x, g.y)));
        } else if (vMat.z == 2u) { s.rough = .25; s.coat = 1.0;
        } else if (vMat.z == 3u) { float y = fract(q.y * sz.y / .042), k = smoothstep(.02, .004, px); s.alb = mix(vec3(.010), vec3(.045), smoothstep(.45, .6, y) * k + (1.0 - k) * .35); s.n = normalize(gn + vec3(0, (y - .75) * 2.0 * k * step(.5, y), 0)); s.rough = .35;
        } else if (vMat.z == 4u) { s.alb = vec3(.004); s.rough = .06; }
        else { s.emi = s.alb * on * 1.5; s.rough = .35; }
    } else if (TRAIN && m == 42u) {                                  // tyre: tread blocks, lettering and dust on the wall
        float l = length(vUV.x) ; s.rough = .86; s.alb = vec3(.026) * (.75 + .5 * nz.g); float k = smoothstep(.006, .0015, px); if (abs(gn.x) < .5) { float b = max(smoothstep(.42, .48, abs(fract(vUV.y / .034) - .5)), smoothstep(.40, .48, abs(fract(vUV.x / .030 + floor(vUV.y / .034) * .5) - .5))); s.alb *= 1.0 - .7 * b * k; s.ao *= 1.0 - .5 * b * k; } else s.alb = mix(s.alb, vec3(.09, .08, .07), .25 * nz.r);
    } else if (TRAIN && (m == 22u)) {                                // painted lining of saloon and cab
        s.inside = 1.0; s.rough = .42 + .2 * nz.g; outdoors = 0.0; s.alb *= .93 + .10 * fbm(vObj, .8);
        if (!car) { s.rough = .6; s.emi = s.alb * vec3(1., .93, .8) * lampOn * (.30 + .35 * sat(gn.y * .5 + .5)); }
        #define IN(p) (fine(p, 6.0) * .00012)
        float h = IN(vObj), k = smoothstep(.006, .001, px); s.n = relief(gn, pX, pY, (IN(vObj + oX) - h) * k, (IN(vObj + oY) - h) * k);
        float scuff = smoothstep(1.75, 1.1, vObj.y) * smoothstep(.55, .8, fine(vObj, 1.3)); s.alb *= 1.0 - .22 * scuff;
    } else if (TOWN && (m == 23u)) {                                // plant bed / grass strip
        float n = texture(tNoise, wp.xz * .8).g; s.alb *= .5 + n; s.rough = .95; s.trans = .3;
    } else if (TOWN && (m == 24u)) {                                // stone paving between street rails
        vec2 q = vUV * vec2(1.6, 1.1); q.x += .5 * mod(floor(q.y), 2.0); vec2 f = fract(q); s.alb *= .70 * (.72 + .4 * h12(floor(q))) * (.70 + .30 * nz.g + .30 * texture(tNoise, wp.xz * .5).r) * (1.0 - .35 * smoothstep(.55, .72, nl.r)); s.n = bump(gn, wp, 1.1, .5 * detail); s.alb *= 1.0 - .4 * max(line(f.x, .03, .02), line(f.y, .03, .02)) * detail; s.rough = .85;
    } else if (CROWD && (m >= 30u && m <= 32u)) { person(s, m, v, gn, pX, pY, px); if (vPar.w > .5) outdoors = 0.0;
    } else if (TOWN && (m == 33u)) cladding(s, gn, pX, pY, vUV, P, vMat.z, dist);
    else if (TOWN && (m == 34u)) glazed(s, gn, v, pX, pY, vUV, vCol.rg * 6.0, P, vMat.z, night);
    else if (TOWN && (m == 35u)) {                                  // hollow concrete blocks
        vec2 q = vUV / vec2(.40, .20); q.x += .5 * mod(floor(q.y), 2.0); vec2 aa = fwidth(q); float g = max(groove(q.x, .018, aa.x), groove(q.y, .036, aa.y)); float n2 = texture(tNoise, vUV * .9).g, run = texture(tNoise, vec2(vUV.x * .4 + wp.x * .1, vUV.y * .05)).g;
        s.alb *= (.62 + .3 * n2 + .2 * h12(floor(q))) * (1.0 - .45 * g) * (1.0 - .40 * smoothstep(.45, .75, run)); s.alb = mix(s.alb, vec3(.075, .080, .045), smoothstep(.50, .1, vUV.y - .3 + nz.r * .4) * .45); s.ao *= (.6 + .4 * smoothstep(.3, 1.0, vUV.y)) * (1.0 - .35 * g); s.n = bump(gn, wp, 1.3, 1.1 * detail); s.rough = .93;
    } else if (TOWN && (m == 36u)) {                                // blades of grass and weeds
        float t = vCol.r; s.alb = turfColour(sat(.30 + t * .45 + vUV.y * .40), vPar.x * .75 - .22 + (nl.r - .5) * 1.1); if (vMat.z == 1u) s.alb *= vec3(.75, 1.0, .80); if (vMat.z == 2u) s.alb = truesun.w < .5 ? vec3(.62, .48, .05) : truesun.w < 1.5 ? vec3(.62, .60, .55) : vec3(.26, .20, .12);
        s.ao = mix(.30, 1.0, sat(vUV.y * 1.3)); s.trans = .55; s.rough = .58; s.n = normalize(gn + vec3(0, .6, 0));
    } else if (TOWN && (m == 37u)) { s.alb *= vMat.z == 1u ? .55 + .6 * nz.g : .42 + .25 * vPar.x + .2 * nz.g; s.rough = .92; if (vMat.z == 0u) s.ao *= .55 + .45 * sat(gn.y + .4);
    } else if (TOWN && (m == 38u)) { float r = vUV.y / .085, k = smoothstep(.05, .01, fwidth(vUV.y)); s.alb *= (.75 + .3 * nz.r) * (1.0 - .45 * groove(r, .10, fwidth(r)) * k); s.n = normalize(gn + vec3(0, cos(r * 6.283) * .35 * k, 0)); s.rough = .5; s.metal = .3;
    } else if (TOWN && (m == 39u)) {                                // guard and blades of an outdoor unit
        float r = length(vUV), aa = fwidth(r), a = atan(vUV.y, vUV.x), in_ = 1.0 - smoothstep(.215, .215 + aa, r); float bl = smoothstep(.1, .5, sin(a * 3.0 + r * 9.0)); vec3 dark = vec3(.012 + .05 * bl); float wire = groove(r / .022, .16, aa / .022); s.alb = mix(s.alb, mix(dark, s.alb * .7, wire * .8), in_ * step(.5, abs(gn.y) < .5 ? 1.0 : 0.0)); s.rough = .5;
    } else s.rough = max(P, .05);
    bool saloon = TRAIN && car && m != 17u && m != 12u && m != 16u && abs(vObj.x) < 1.16 && vObj.y > 1.0 && vObj.y < 3.49 && vObj.z > .15 && vObj.z < 10.47;
    if (saloon || (!car && m == 26u && vObj.x < 0.0 && vObj.x > -.03 && vObj.y > 1.0)) room = 1.0;
    if (saloon) {                                         // two rows of tubes; the lining bounces most of it
        outdoors = 0.0; vec3 a = vec3(.42, 3.37, vObj.z) - vObj, b = vec3(-.42, 3.37, vObj.z) - vObj; vec3 L = vec3(1., .93, .80) * lampOn;
        float d = .55 + .45 * sat(gn.y); d *= .5 / (.35 + min(dot(a, a), dot(b, b)) * .32);
        s.emi += s.alb * (1.0 - s.metal * .5) * L * d * mix(.35, 1.0, s.ao) * .55;
        if (s.metal > .5) { vec3 r = reflect(-v, s.n); s.emi += s.alb * L * pow(sat(r.y), mix(40., 3., s.rough)) * .6; }
    }
    if ((TRAIN || CROWD) && inCab(carPos(vRel))) { outdoors = 0.0; if (m != 12u && m != 16u && m != 15u) s.emi += s.alb * vec3(1., .74, .45) * cabp.y * .012 * s.ao; }
    if (outdoors > .5 && m != 12u && m != 16u) {          // rain darkens and smooths upward faces
        float up = sat(gn.y * 1.2 + .15), por = sat((s.rough - .4) / .4) * (1.0 - s.metal); s.alb *= mix(1.0, .42, wet * up * por);   // pores fill and darken; a film of water levels the grain
        s.rough = mix(s.rough, (.10 + .22 * nz.g) + .25 * (1.0 - up), wet * up * .92); s.n = normalize(mix(s.n, gn, wet * up * .7));
    }
    if ((m >= 25u && m <= 29u) || m == 17u || m == 22u || (vMat.w == 1u && m == 0u)) s.ao *= 1.0 - headd.w * .95;   // rolling stock in the tunnel; headd.w is per view
    if (!car && m == 0u) s.alb *= .80;                    // sun-bleached paint is never pure white
    if (outdoors > .5 && dist < 1500.0) {                 // the town around: less sky between houses, pools of lamplight in the streets
        vec2 uv = (wp.xz - map.xy) / map.zw; vec4 town = texture(tRoad, uv); float up = wp.y - texture(tHeight, uv).r;
        surroundings(wp, up);
        if (!car) s.emi += s.alb * vec3(1., .80, .54) * town.b * night * .62 * exp(-max(up - 4.0, 0.0) * .9) * (.45 + .55 * sat(gn.y + .3));
    }
    vec3 c = shade(s, vRel, dist, gn);
    oCol = vec4(fog(c, vRel, dist), alpha); oDepth = 1.0 / dist;
}
