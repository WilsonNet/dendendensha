#version 450
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
#include "lib.frag.glsl"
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

void main() {
    float dist = length(vRel); vec3 wp = vRel + cam.xyz; vec3 v = -vRel / dist;
    vec3 gn = normalize(vN); if (dot(gn, v) < 0.0 && vMat.x != 1u && vMat.x != 13u) gn = -gn;
    gl_SampleMask[0] = -1;
    Surf s; s.alb = vCol.rgb * vCol.rgb; s.n = gn; s.emi = vec3(0); s.rough = .7; s.metal = 0.0; s.ao = vCol.a; s.trans = 0.0; s.inside = 0.0;
    float P = float(vMat.y) / 255.0, night = suncol.w, wet = wx.y, outdoors = 1.0, alpha = 1.0;
    vec4 nz = texture(tNoise, wp.xz * .11), nl = texture(tNoise, wp.xz * .013);
    float detail = smoothstep(70.0, 8.0, dist);
    uint m = vMat.x;
    bool car = vPar.y > 1.9; float lampOn = car ? vPar.y - 2.0 : vPar.y;
    vec3 pX = dFdx(vRel), pY = dFdy(vRel); oX = dFdx(vObj); oY = dFdy(vObj); oN = normalize(cross(oX, oY) + 1e-12);
    float px = max(length(oX), length(oY)) + 1e-6;        // metres per pixel
    if (m == 1u) {                                        // terrain
        vec2 uv = (wp.xz - map.xy) / map.zw; vec4 L = texture(tLand, uv); vec2 rd = texture(tRoad, uv).rg;
        float slope = 1.0 - gn.y; float n1 = nz.r, n2 = texture(tNoise, wp.xz * .9).g;
        float season = truesun.w;
        vec3 gr = mix(vec3(.052, .078, .026), vec3(.125, .135, .055), n1) * (.7 + n2 * .6);
        gr = mix(gr, vec3(.24, .19, .09), season > 2.5 ? .65 : season > 1.5 ? .35 : 0.0);
        vec3 fo = mix(vec3(.028, .05, .016), vec3(.075, .095, .03), n1 * n2 * 2.0);
        vec3 ur = mix(vec3(.30, .295, .285), vec3(.16, .16, .163), smoothstep(.42, .60, nl.r)) * (.80 + n2 * .4);   // yards: concrete, old asphalt
        vec2 slab = abs(fract(wp.xz / 3.0) - .5); ur *= 1.0 - .22 * smoothstep(.485, .497, max(slab.x, slab.y)) * detail;
        ur = mix(ur, gr * 1.05, smoothstep(.47, .60, nl.g * .55 + n1 * .45 + slope * 2.2));                       // gardens and weeds
        vec3 sa = mix(vec3(.33, .29, .225), vec3(.23, .20, .16), n1) * (.85 + n2 * .3);
        vec3 a = mix(ur, gr, sat(L.a * 1.5 - .25 + (n1 - .5)));
        a = mix(a, fo, smoothstep(.25, .6, L.r + (n1 - .5) * .5));
        float sw = smoothstep(.3, .6, L.g + (n1 - .5) * .3); a = mix(a, sa, sw);
        float damp = smoothstep(.9, .1, wp.y + n1 * .5) * sw; a *= 1.0 - damp * .55; s.rough = mix(.93, .35, damp);
        a = mix(a, gr * .85, smoothstep(.05, .16, slope) * (1.0 - sw));
        a = mix(a, vec3(.20, .18, .15) * (.6 + n2 * .8), smoothstep(.42, .62, slope + n1 * .16 - .06));
        s.n = bump(gn, wp, .35, 1.1 * detail);
        float e = (rd.x * 255.0 - 128.0) / 16.0, cl = rd.y * 255.0 / 32.0, aa = max(fwidth(e), .02);
        float road = (1.0 - smoothstep(-aa, aa, e)) * (1.0 - sw * .85);
        if (road > 0.0) {
            vec3 as = vec3(.072, .073, .077) * (.72 + n2 * .55) * (.85 + nl.r * .35);
            float worn = smoothstep(.42, .7, nl.g); as *= 1.0 + worn * .25;
            float big = step(rd.y, .9) * step(cl - e, 4.6);   // only the major road's own edge
            float w = line(e + .22, .075, aa) * big, d = line(cl, .075, aa) * step(.35, fract((wp.x + wp.z) * .1));
            as = mix(as, vec3(.62), (w + d * big) * smoothstep(.2, .55, n2 + .32) * .85);
            a = mix(a, as, road); s.rough = mix(s.rough, .82, road); s.n = normalize(mix(s.n, gn, road * .75));
        } else { float kerb = line(e - .12, .13, aa) * L.b * 1.6 * (1.0 - sw); a = mix(a, vec3(.34, .335, .32), sat(kerb)); }
        s.alb = a;
        float pud = smoothstep(.52, .6, nl.r + nz.r * .15) * road * smoothstep(.4, 1.0, wet) * step(.97, gn.y);
        if (pud > 0.0) { s.rough = mix(s.rough, .04, pud); s.alb *= 1.0 - .6 * pud;
            vec2 q = wp.xz * 3.0; float t = cam.w * 2.0 + h12(floor(q)) * 6.0; float rr = length(fract(q) - .5) - fract(t) * .5;
            s.n = normalize(mix(s.n, vec3(0, 1, 0), pud) + vec3(1, 0, 1) * sin(rr * 40.0) * .12 * exp(-abs(rr) * 18.0) * wx.x * pud); }
    } else if (m == 2u || m == 3u || m == 19u) {          // building walls
        float grime = texture(tNoise, vec2(vUV.x * .06 + P, vUV.y * .02)).r; float siding = m == 2u ? line(fract(vUV.y * 3.3) - .5, .06, fwidth(vUV.y * 3.3)) : 0.0;
        s.alb *= .80 + .35 * grime; s.alb *= 1.0 - siding * .18 * step(.5, h11(P * 91.0)) * detail;
        s.ao *= smoothstep(-.4, 2.2, vUV.y) * .45 + .55; s.rough = .85;
        facade(s, vUV, P * 255.0, float(vMat.z), m == 3u ? 1 : m == 19u ? 2 : 0, vRel, dist);
    } else if (m == 4u) {                                 // kawara tiles
        vec2 t = vUV * vec2(3.6, 3.9); float aa = fwidth(t.x) + fwidth(t.y); float k = smoothstep(1.4, .4, aa);
        float wv = sin(t.x * 6.283), row = fract(t.y);
        s.alb *= (.78 + .3 * h12(floor(t))) * mix(1.0, .62 + .38 * smoothstep(0.0, .22, row) , k); s.alb *= .8 + nl.r * .4;
        vec3 tx = normalize(cross(vec3(0, 1, 0), gn) + 1e-4); s.n = normalize(gn + tx * cos(t.x * 6.283) * .35 * k); s.rough = .42 + .2 * nz.g;
    } else if (m == 5u) { s.alb *= .75 + .4 * nz.r; s.rough = .8; float c = sin(vUV.x * 25.0) * smoothstep(.12, .03, fwidth(vUV.x)); s.n = normalize(gn + normalize(cross(gn, vec3(.3, .1, 1))) * c * .25 * P);
    } else if (m == 6u) {                                 // ballast: cells as stones
        vec2 q = wp.xz * 1.9; vec4 a = texture(tNoise, q * .5), b = texture(tNoise, q * .5 + vec2(.0025, 0)), c = texture(tNoise, q * .5 + vec2(0, .0025));
        float k = smoothstep(60.0, 5.0, dist); s.n = normalize(gn - vec3(b.b - a.b, 0, c.b - a.b) * 5.0 * k);
        s.alb = mix(vec3(.20, .165, .135), vec3(.33, .30, .27), a.a) * (.55 + a.b * .75); s.alb = mix(s.alb, vec3(.20, .12, .075), sat(1.0 - abs(vUV.x) * .9) * .45); s.rough = .95;
    } else if (m == 7u || m == 18u) { float g = texture(tNoise, vUV * vec2(.9, .06)).g; s.alb *= .55 + g * .8; s.n = bump(gn, wp, .8, .8 * detail); s.rough = m == 18u ? .6 : .9;
    } else if (m == 8u) { float top = smoothstep(.7, .95, gn.y); s.metal = .9 * top; s.alb = mix(vec3(.13, .075, .045) * (.7 + nz.g * .6), vec3(.62, .61, .6), top); s.rough = mix(.85, .22, top);
    } else if (m == 9u) { float g = texture(tNoise, (abs(gn.y) > .5 ? wp.xz : vec2(wp.x + wp.z, wp.y)) * .17).r; s.alb *= .68 + g * .55; s.alb *= 1.0 - .3 * smoothstep(.5, .9, texture(tNoise, vec2((wp.x + wp.z) * .2, wp.y * .012)).r) * step(abs(gn.y), .5); s.n = bump(gn, wp, .5, .5 * detail); s.rough = .9;
    } else if (m == 11u) {                                // brick
        vec2 b = vUV * vec2(4.4, 13.0); b.x += .5 * mod(floor(b.y), 2.0); vec2 f = fract(b); float k = smoothstep(.7, .15, fwidth(b.y));
        float mor = max(line(f.y, .09, .04), line(f.x, .035, .02)) * k; s.alb = mix(vec3(.30, .11, .065) * (.5 + h12(floor(b)) * .8), vec3(.30, .28, .25), mor); s.alb *= .6 + nz.r * .6; s.rough = .9; s.n = bump(gn, wp, .6, .6 * detail);
    } else if (m == 13u) {                                // foliage
        float hgt = vCol.r;
        if (vMat.z == 1u) {                               // a spray of leaves drawn on a card
            vec2 q = fract(vUV) - .5, id0 = floor(vUV); float px = max(length(fwidth(vUV)), 1e-4), k = smoothstep(.10, .03, px), a = 0.0, tone = 0.0;
            float N = vMat.w == 1u ? 9.0 : 6.0; vec2 g = (q + .5) * N, gi = floor(g);
            for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
                vec2 id = gi + vec2(x, y); vec3 r = h32(id + id0 * 13.0); vec2 c = id + .5 + (r.xy - .5) * .8, d = g - c;
                if (length(c / N - .5) > .46) continue;
                float an = r.z * 6.283; d = mat2(cos(an), sin(an), -sin(an), cos(an)) * d; if (vMat.w == 1u) d *= vec2(.75, 3.2);
                float l = length(vec2(d.x * .85, d.y * 1.7 + d.x * d.x * .5)); float m = smoothstep(.62 + px * N, .62 - px * N, l);
                if (m > a) { a = m; tone = r.x * .7 + .3 * step(0.0, d.y); }
            }
            float blob = smoothstep(.50, .30, length(q) + (texture(tNoise, vUV * .35).g - .5) * .35);
            a = mix(blob, a, k); if (a < .12) discard;
            gl_SampleMask[0] = (1 << int(a * 4.0 + h12(gl_FragCoord.xy) * .9 + .1)) - 1; if (gl_SampleMask[0] == 0) discard;
            s.n = normalize(gn + (h32(gi + id0 * 7.0) - .5) * .7 * k); s.ao = vCol.a * mix(1.0, .72 + tone * .5, k);
        } else s.ao = vCol.a;
        float n = texture(tNoise, vObj.xz * .21 + vObj.y * .17).g, k = texture(tNoise, vObj.xy * .53 + vObj.z * .39).g;
        float rim = dot(gn, v); if (vMat.z == 0u) { if (dist < 220.0 && rim < .42 && n * .6 + k * .6 < .72 - rim * .9) discard; s.n = normalize(gn + (vec3(n, k, fract(n * 7.0 + k)) - .5) * 1.3); } float t = vPar.x;
        vec3 c = mix(vec3(.040, .072, .018), vec3(.120, .155, .042), t * .7 + n * .3);
        float se = truesun.w; if (se < .5) c = mix(c, vec3(.75, .47, .50), step(.86, t)); else if (se > 1.5 && se < 2.5) c = mix(c, mix(vec3(.42, .10, .03), vec3(.45, .28, .04), fract(t * 9.0)), step(.45, t)); else if (se > 2.5) c = mix(c, vec3(.16, .13, .08), step(.6, t) * .8);
        s.alb = c * (.55 + k * .8) * (vMat.z == 0u ? .45 : 1.0); s.trans = .6; s.rough = .62; s.ao *= .40 + .60 * hgt;
    } else if (m == 12u) {                                // glazing (alpha blended pass)
        s.alb = vec3(.02, .028, .03); s.rough = .04; alpha = mix(.18, .92, pow(1.0 - abs(dot(gn, v)), 3.0)); s.n = normalize(gn + (nz.rgb - .5) * .006);
        if (vMat.y > 0u) alpha *= .30;
        if (vMat.z == 2u) {                               // instrument glass: only what it mirrors, plus a little dust
            vec3 r = reflect(-v, gn); float F = .04 + .96 * pow(1.0 - sat(dot(gn, v)), 5.0); vec3 cp = carPos(vRel);
            float w = cabp.x > .5 ? cabWindows(cp, carDir(r), .30) : .4; float dust = fbm(vObj, 5.0) * .035;
            vec3 sky = skyLod(normalize(vec3(r.x, abs(r.y) + .01, r.z)), 1.5) * w;
            float a = max(F * 1.3, .004) + dust; oCol = vec4((sky * F * 1.3 + skyLod(vec3(0, 1, 0), 5.0) * .5 * dust * vCol.a) / a, a); oDepth = dist; return;
        }
    } else if (m == 14u) { vec2 q = fract(vUV / .3) - .5; float d = smoothstep(.13, .09, length(fract(vUV * 13.33) - .5) * .35 + .0) ; s.alb = vec3(.62, .42, .03) * (.75 + nz.r * .35); s.alb *= 1.0 - .25 * max(line(q.x, .49, .01) < .5 ? 1.0 : 0.0, 0.0); s.alb *= .85 + .3 * d * detail; s.rough = .75;
    } else if (m == 15u) { vec4 t = texture(tSign, vUV); s.alb = t.rgb * t.rgb; s.rough = .4; s.emi = s.alb * P * (vMat.z == 1u ? 1.2 : vMat.z >= 2u ? cabp.y * (vMat.z == 2u ? .22 : .45) : night * .85); if (t.a < .4) discard;
        if (dot(normalize(vN), v) < 0.0) { s.alb = vec3(.32, .33, .33); s.emi = vec3(0); }   // bare metal behind
        if (vMat.z == 2u) { s.metal = .55; s.rough = .36 + .25 * fbm(vObj, 6.0); s.alb *= .8 + .35 * fine(vObj, 9.0); }   // engraved plate
        if (vMat.z == 3u) s.rough = .55;
    } else if (m == 16u) { float on = vMat.z == 0u ? night : vMat.z == 1u ? 1.0 : vMat.z == 2u ? vPar.x : vMat.z == 3u ? vPar.y : vMat.z == 4u ? vPar.z : vPar.w; s.emi = s.alb * P * 14.0 * on; s.alb *= .35; s.rough = .3;
    } else if (m == 17u) {                                // coach enamel: brushed-on coats over sheet steel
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
    } else if (m == 25u) {                                // wrinkle paint
        float k = smoothstep(.0011, .00025, px);
        #define WR(p) (cells(p, 26.0) * .00030 + fine(p, 40.0) * .00010)
        float h = WR(vObj); s.n = relief(gn, pX, pY, (WR(vObj + oX) - h) * k, (WR(vObj + oY) - h) * k);
        float wear = fbm(vObj, 3.0), dust = fine(vObj, 7.0); s.rough = mix(.62, .46, k) + .15 * wear; s.alb *= .82 + .30 * wear; s.ao *= mix(1.0, .72 + .5 * cells(vObj, 26.0), k);
        s.alb += vec3(.030, .027, .022) * smoothstep(.55, .95, dust) * sat(gn.y);
        float edge = sat(length(fwidth(gn)) / (px * 260.0) - .45); s.alb = mix(s.alb, vec3(.30, .29, .27), sat(edge) * smoothstep(.45, .7, dust) * .6);   // paint rubbed off the corners
    } else if (m == 26u) {                                // brushed, turned or plated metal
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
    } else if (m == 29u) {                                // underframe: paint, brake dust, oil, rust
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
    } else if (m == 21u) { s.rough = .16; if (vObj.y < .32) { s.rough = .8; }
    } else if (m == 22u) {                                // painted lining of saloon and cab
        s.inside = 1.0; s.rough = .42 + .2 * nz.g; outdoors = 0.0; s.alb *= .93 + .10 * fbm(vObj, .8);
        if (!car) { s.rough = .6; s.emi = s.alb * vec3(1., .93, .8) * lampOn * (.30 + .35 * sat(gn.y * .5 + .5)); }
        #define IN(p) (fine(p, 6.0) * .00012)
        float h = IN(vObj), k = smoothstep(.006, .001, px); s.n = relief(gn, pX, pY, (IN(vObj + oX) - h) * k, (IN(vObj + oY) - h) * k);
        float scuff = smoothstep(1.75, 1.1, vObj.y) * smoothstep(.55, .8, fine(vObj, 1.3)); s.alb *= 1.0 - .22 * scuff;
    } else if (m == 23u) {                                // plant bed / grass strip
        float n = texture(tNoise, wp.xz * .8).g; s.alb *= .5 + n; s.rough = .95; s.trans = .3;
    } else if (m == 24u) {                                // stone paving between street rails
        vec2 q = vUV * vec2(1.6, 1.1); q.x += .5 * mod(floor(q.y), 2.0); vec2 f = fract(q); s.alb *= .75 + .4 * h12(floor(q)); s.alb *= 1.0 - .4 * max(line(f.x, .03, .02), line(f.y, .03, .02)) * detail; s.rough = .85;
    } else if (m >= 30u && m <= 32u) { person(s, m, v, gn, pX, pY, px); if (vPar.w > .5) outdoors = 0.0;
    } else s.rough = max(P, .05);
    bool saloon = car && m != 17u && m != 12u && m != 16u && abs(vObj.x) < 1.16 && vObj.y > 1.0 && vObj.y < 3.49 && vObj.z > .15 && vObj.z < 10.47;
    if (saloon || (!car && m == 26u && vObj.x < 0.0 && vObj.x > -.03 && vObj.y > 1.0)) room = 1.0;
    if (saloon) {                                         // two rows of tubes; the lining bounces most of it
        outdoors = 0.0; vec3 a = vec3(.42, 3.37, vObj.z) - vObj, b = vec3(-.42, 3.37, vObj.z) - vObj; vec3 L = vec3(1., .93, .80) * lampOn;
        float d = .55 + .45 * sat(gn.y); d *= .5 / (.35 + min(dot(a, a), dot(b, b)) * .32);
        s.emi += s.alb * (1.0 - s.metal * .5) * L * d * mix(.35, 1.0, s.ao) * .55;
        if (s.metal > .5) { vec3 r = reflect(-v, s.n); s.emi += s.alb * L * pow(sat(r.y), mix(40., 3., s.rough)) * .6; }
    }
    if (inCab(carPos(vRel))) { outdoors = 0.0; if (m != 12u && m != 16u && m != 15u) s.emi += s.alb * vec3(1., .74, .45) * cabp.y * .012 * s.ao; }
    if (outdoors > .5 && m != 12u && m != 16u) {          // rain darkens and smooths upward faces
        float up = sat(gn.y * 1.2 + .15); s.alb *= 1.0 - wet * .35 * up; s.rough = mix(s.rough, s.rough * .35 + .03, wet * up * .85);
    }
    if ((m >= 25u && m <= 29u) || m == 17u || m == 22u || (vMat.w == 1u && m == 0u)) s.ao *= 1.0 - headd.w * .95;   // rolling stock in the tunnel; headd.w is per view
    vec3 c = shade(s, vRel, dist, gn);
    oCol = vec4(fog(c, vRel, dist), alpha); oDepth = dist;
}
