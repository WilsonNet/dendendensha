#version 450
#define FSET 1
#extension GL_GOOGLE_include_directive : require
#include "common.glsl"
layout(location = 0) in vec3 aPos; layout(location = 1) in vec2 aNrm; layout(location = 2) in vec4 aCol;
layout(location = 3) in vec2 aUV; layout(location = 4) in uvec4 aMat;
layout(std140, set = 1, binding = 1) uniform Obj { mat4 model; vec4 tint; vec4 par; };
layout(location = 0) out vec3 vRel; layout(location = 1) out vec3 vN; layout(location = 2) out vec4 vCol;
layout(location = 3) out vec2 vUV; layout(location = 4) flat out uvec4 vMat; layout(location = 5) out vec3 vObj; layout(location = 6) flat out vec4 vPar;
invariant gl_Position;              // the depth pass and the shading pass must agree to the last bit
void main() {
    vec3 nrm = unoct(aNrm);
    vec4 p = model * vec4(aPos, 1.0);
    vRel = p.xyz; vN = mat3(model) * nrm; vObj = aPos; vPar = par;
    vCol = vec4(aMat.w == 1u ? tint.rgb : aCol.rgb, aCol.a); vUV = aUV; vMat = aMat;
    gl_Position = vp * vec4(p.xyz, 1.0);
}
