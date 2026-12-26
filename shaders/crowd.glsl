// One person: 23 bones as 3x4 rows, 8 palette entries (colour, pattern), state. Matches Person_U in src/people.odin.
layout(std430, set = 0, binding = 0) readonly buffer People { vec4 ppl[]; };
layout(std430, set = 0, binding = 1) readonly buffer Ids { uint ids[]; };
const uint STRIDE = 79u;
void bones(uint o, vec2 bw, out vec4 a, out vec4 b, out vec4 c) {
    uint q = uint(bw.x + .5), i = o + (q & 31u) * 3u, j = o + (q >> 5) * 3u;
    a = mix(ppl[i], ppl[j], bw.y); b = mix(ppl[i + 1u], ppl[j + 1u], bw.y); c = mix(ppl[i + 2u], ppl[j + 2u], bw.y);
}
