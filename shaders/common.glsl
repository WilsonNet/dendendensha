// Shared frame data. FSET is the uniform set of the stage: 1 for vertex, 3 for fragment (SDL_GPU convention).
layout(std140, set = FSET, binding = 0) uniform Frame {
    mat4 vp;            // camera-relative world -> clip (reverse z)
    mat4 shadow[3];     // camera-relative world -> shadow atlas uv, depth
    vec4 cam;           // xyz, time
    vec4 right;         // xyz, tan(fovx/2)
    vec4 up;            // xyz, tan(fovy/2)
    vec4 fwd;           // xyz, exposure
    vec4 sun;           // direction to the key light (sun or moon), w = 1 when it is the moon
    vec4 suncol;        // rgb, w = night 0..1
    vec4 wx;            // rain, wetness, cloud cover, fog density
    vec4 headp;         // headlight position (camera relative), intensity
    vec4 headd;         // headlight direction, tunnel darkness 0..1
    vec4 misc;          // resolution xy, light count, true sun elevation (radians)
    vec4 map;           // world x0, z0, size x, size z
    vec4 truesun;       // direction to the sun, w = season (0 spring .. 3 winter)
    vec4 cabp;          // 1 when seen from the cab, cab darkness, reach of the sharpest shadows, -
    vec4 lights[32];    // (camera relative xyz, radius), (rgb, -)
};
const float PI = 3.14159265;
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
float h11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
float h12(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
vec3 h32(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
vec2 skyUV(vec3 d) {
    float el = asin(clamp(d.y, -1.0, 1.0));
    return vec2(atan(d.z, d.x) / (2.0 * PI), 0.5 - 0.5 * sign(el) * sqrt(abs(el) / (PI * .5)));
}
// Unit vector folded on to a square (forge.oct).
vec3 unoct(vec2 e) { vec3 n = vec3(e, 1.0 - abs(e.x) - abs(e.y)); float t = max(-n.z, 0.0); n.xy += vec2(n.x < 0.0 ? t : -t, n.y < 0.0 ? t : -t); return normalize(n); }
