// Leaf cards: coverage comes from an atlas baked by leaf_atlas_make (src/gpu.odin): coverage, tone, two of the
// leaf's own tilt. Four by four sprays, broad leaves on the left and needles on the right.
layout(set = 2, binding = 3) uniform sampler2D tLeaf;
vec4 leafCard(vec2 uv, uint needle, out float k) {
    vec2 dx = dFdx(uv), dy = dFdy(uv), id = floor(uv), q = uv - id; float px = max(length(abs(dx) + abs(dy)), 1e-4); k = smoothstep(.24, .09, px);
    float lod = log2(max(max(length(dx), length(dy)) * 128.0, 1e-3));
    vec2 cell = mod(id, 4.0); vec4 t = textureLod(tLeaf, vec2((cell.x + q.x) * .125 + (needle == 1u ? .5 : 0.0), (cell.y + q.y) * .25), clamp(lod, 0.0, 4.0));
    t.r = sat((t.r - .5) * max(1.0, exp2(-lod) * .8) + .5);  // keeps edges crisp from close by
    float blob = smoothstep(.50, .30, length(q - .5) + (texture(tNoise, uv * .35).g - .5) * .35); t.r = mix(blob, t.r, k); return t;
}
bool coreGone(vec3 obj, vec3 gn, vec3 v, float dist) {    // the dark heart of a crown, eaten away at its rim
    float n = texture(tNoise, obj.xz * .21 + obj.y * .17).g, k = texture(tNoise, obj.xy * .53 + obj.z * .39).g, rim = dot(gn, v);
    return dist < 220.0 && rim < .42 && n * .6 + k * .6 < .72 - rim * .9;
}
