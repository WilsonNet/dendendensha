// A box from gl_VertexIndex (30 vertices, five faces): see src/kit.odin.
layout(location = 0) in vec4 kPos; layout(location = 1) in uvec4 kDat;   // centre, turn; half extents, colour, material
vec3 kitCorner(out vec3 n, out vec2 uv) {
    const vec2 Q[6] = vec2[](vec2(-1, -1), vec2(1, -1), vec2(1, 1), vec2(-1, -1), vec2(1, 1), vec2(-1, 1));
    vec2 q = Q[gl_VertexIndex % 6]; int f = gl_VertexIndex / 6; vec3 h = vec3(unpackHalf2x16(kDat.x), unpackHalf2x16(kDat.y).x), p;
    if (f == 0) { p = vec3(q, 1); n = vec3(0, 0, 1); uv = q * h.xy; }
    else if (f == 1) { p = vec3(1, q.y, -q.x); n = vec3(1, 0, 0); uv = q * h.zy; }
    else if (f == 2) { p = vec3(-1, q.y, q.x); n = vec3(-1, 0, 0); uv = q * h.zy; }
    else if (f == 3) { p = vec3(q.x, 1, -q.y); n = vec3(0, 1, 0); uv = q * h.xz; }
    else { p = vec3(q.x, -1, q.y); n = vec3(0, -1, 0); uv = q * h.xz; }
    float c = cos(kPos.w), s = sin(kPos.w); mat3 r = mat3(c, 0, -s, 0, 1, 0, s, 0, c);
    n = r * n; return r * (p * h);
}
