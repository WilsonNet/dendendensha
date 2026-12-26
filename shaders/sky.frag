#version 450
#define FSET 3
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
#include "lib.frag.glsl"
layout(location = 0) in vec2 uv; layout(location = 0) out vec4 oCol; layout(location = 1) out float oDepth;
float ridge(float az, float c, float w, float h, float seed) { float x = (az - c) / w; return h * exp(-x * x) * (.72 + .5 * texture(tNoise, vec2(az * 1.9 + seed, seed)).r + .12 * texture(tNoise, vec2(az * 11.0, seed)).g); }
float cloud(vec2 p) { vec4 a = texture(tNoise, p * .00011 + cam.w * vec2(.00035, .0001)); float b = texture(tNoise, p * .00046 - cam.w * vec2(.0003, .0)).r, c = texture(tNoise, p * .0021).r; return a.r * .62 + b * .27 + c * .11; }
void main() {
    vec3 d = normalize(fwd.xyz + right.xyz * right.w * (uv.x * 2.0 - 1.0) + up.xyz * up.w * (1.0 - uv.y * 2.0));
    vec3 c = skyLod(d, 0.0); float night = suncol.w, el = asin(d.y), az = atan(d.x, -d.z), hz = max(d.y, 0.0);   // az clockwise from north
    vec3 sd = truesun.xyz; float mu = dot(d, sd), clear = 1.0 - smoothstep(.5, .95, wx.z);
    vec3 disc = suncol.w < .9 ? suncol.rgb : vec3(0);
    if (sun.w < .5) c += disc * (smoothstep(.99995, .999975, mu) * 700.0 + pow(sat(mu), 1800.0) * 5.0 + pow(sat(mu), 90.0) * .12) * (clear * .97 + .03);
    if (night > .02) {
        vec3 q = d * 210.0; vec2 cell = floor(vec2(az, el) * vec2(160.0 * cos(el), 160.0)); vec3 r = h32(cell); vec2 f = fract(vec2(az, el) * vec2(160.0 * cos(el), 160.0)) - .5 - (r.xy - .5) * .7;
        float tw = .7 + .3 * sin(cam.w * 3.0 + r.x * 60.0); c += mix(vec3(1., .85, .7), vec3(.75, .85, 1.), r.y) * step(.90, r.z) * smoothstep(.10, .0, length(f)) * pow(r.x, 3.0) * .20 * tw * night * clear * smoothstep(.02, .2, el);
        vec3 md = sun.xyz; float mm = dot(d, md); if (sun.w > .5) { c += vec3(.9, .93, 1.) * smoothstep(.99990, .99992, mm) * (.55 + .4 * texture(tNoise, d.xy * 9.0).r) * 1.6 * clear + vec3(.5, .6, .8) * pow(sat(mm), 500.0) * .05 * clear; }
    }
    // distant land: Fuji due west across the bay (3776 m at 72 km), Hakone and Tanzawa, Izu, Miura
    float fuji = 0.0; { float x = abs(az + PI - radians(274.8) + PI); x = min(x, abs(az - radians(274.8) + 2.0 * PI)); x = min(x, abs(az - radians(274.8) + 0.0));
        float r = x * 72000.0; float hh = 3776.0 * pow(max(1.0 - r / 21000.0, 0.0), 1.75) * (1.0 + .10 * exp(-r * r / 9e6)); hh = min(hh, 3700.0 + 60.0 * texture(tNoise, vec2(az * 60.0, .3)).r); fuji = (hh - 330.0) / 72000.0;
        float t = smoothstep(0.0, .0012, fuji - el); if (el > -.02 && fuji > .001 && t > 0.0) {
            float alt = (el * 72000.0 + 330.0), nn = texture(tNoise, vec2(az * 40.0, el * 25.0)).r; float se = truesun.w, line = se > 2.5 ? 1500.0 : se > 1.5 ? 2900.0 : se < .5 ? 2100.0 : 3650.0;
            float snow = smoothstep(line - 200.0, line + 350.0, alt + (nn - .5) * 1500.0); vec3 rock = vec3(.07, .085, .12); float sideL = .6 + .4 * sat(dot(normalize(vec3(sin(az) + (az < radians(-85.2) ? .5 : -.5), .5, 0)), sun.xyz) + .3);
            vec3 mc = mix(rock, vec3(.85, .88, .95), snow) * (suncol.rgb * sideL * .55 + skyLod(vec3(0, 1, 0), 5.0)); float haze = 1.0 - exp(-72000.0 * (wx.w * .13 + 6e-6)); c = mix(c, mix(mc, skyLod(normalize(vec3(d.x, .03, d.z)), 1.0), sat(haze)), t * (1.0 - smoothstep(.5, .9, wx.z))); } }
    float A = az < 0.0 ? az + 2.0 * PI : az;
    float r1 = max(ridge(A, 4.92, .22, .021, .13), ridge(A, 4.45, .20, .015, .47)), r2 = max(ridge(A, 3.95, .22, .009, .77), ridge(A, 1.95, .5, .009, .31));
    float rr = max(r1, r2); if (el > -.03 && rr > .002) { float t = smoothstep(0.0, .0012, rr - .002 - el); vec3 hc = skyLod(normalize(vec3(d.x, .03, d.z)), 1.0); c = mix(c, mix(vec3(.05, .075, .11) * (suncol.rgb * .5 + skyLod(vec3(0, 1, 0), 5.0)), hc, .45 + wx.z * .4 + (r2 > r1 ? .1 : 0.0)), t * (1.0 - smoothstep(.75, 1.0, wx.z))); }
    if (d.y > .012 && (el > max(rr, fuji))) {
        vec2 p = d.xz / (d.y + .035) * 1900.0 + cam.xz * .4; float cov = mix(.70, .30, wx.z), n = cloud(p), dn = smoothstep(cov, cov + .22, n);
        if (dn > 0.0) {
            float l = cloud(p + sun.xz * 420.0 / (abs(sun.y) + .4)), shd = exp(-sat(smoothstep(cov, cov + .3, l)) * 1.7);
            vec3 am = skyLod(vec3(0, 1, 0), 4.0), cc = am * (1.15 - dn * .45) + suncol.rgb * (shd * .85 + pow(sat(mu), 14.0) * 1.6 * (1.0 - dn)) * (sun.w > .5 ? 1.0 : 1.0) * mix(.62, .14, smoothstep(.6, 1.0, wx.z));
            c = mix(c, mix(skyLod(normalize(vec3(d.x, .03, d.z)), 2.0), cc, smoothstep(.0, .22, d.y)), dn * smoothstep(.012, .10, d.y) * .96);
        }
        float ci = smoothstep(.45, .9, texture(tNoise, p * vec2(.00009, .0004) + .3).r) * .28 * clear * smoothstep(.05, .4, d.y); c = mix(c, suncol.rgb * .55 + skyLod(vec3(0, 1, 0), 4.0), ci);
    }
    oCol = vec4(c, 1); oDepth = 60000.0;
}
