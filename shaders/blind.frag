#version 450
// Depth only, in a pass that has colour targets. Signs and dials keep their cut-out corners, as in world.frag.
layout(set = 2, binding = 3) uniform sampler2D tSign;
layout(location = 3) in vec2 vUV; layout(location = 4) flat in uvec4 vMat;
layout(location = 0) out vec4 oCol; layout(location = 1) out float oDepth;
void main() { float a = texture(tSign, vUV).a; if (vMat.x == 15u && a < .4) discard; oCol = vec4(0); oDepth = 0.0; }
