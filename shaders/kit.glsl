// A box from gl_VertexIndex (18 vertices, three faces): see src/kit.odin.
layout(location = 0) in vec4 kPos; layout(location = 1) in uvec4 kDat;   // centre, turn; half extents, colour, material
// `eye` is the direction from the box to whoever looks at it (camera or sun): of each pair of sides only the one
// facing there is made. The back, which lies on a wall, never is.
vec3 kitCorner(vec3 eye, bool parallel, out vec3 n, out vec2 uv) {
    const vec2 Q[6] = vec2[](vec2(-1, -1), vec2(1, -1), vec2(1, 1), vec2(-1, -1), vec2(1, 1), vec2(-1, 1));
    vec2 q = Q[gl_VertexIndex % 6]; int f = gl_VertexIndex / 6; vec3 h = vec3(unpackHalf2x16(kDat.x), unpackHalf2x16(kDat.y).x), p;
    float c = cos(kPos.w), s = sin(kPos.w); mat3 r = mat3(c, 0, -s, 0, 1, 0, s, 0, c); vec3 e = eye * r;
    if (f == 0) { if (!parallel && e.z < h.z || parallel && e.z < 0.0) q = vec2(0); p = vec3(q, 1); n = vec3(0, 0, 1); uv = q * h.xy; }
    else if (f == 1) { float g = e.x > 0.0 ? 1.0 : -1.0; p = vec3(g, q.y, -q.x * g); n = vec3(g, 0, 0); uv = q * h.zy; }
    else { float g = e.y > 0.0 ? 1.0 : -1.0; p = vec3(q.x, g, -q.y * g); n = vec3(0, g, 0); uv = q * h.xz; }
    n = r * n; return r * (p * h);
}
