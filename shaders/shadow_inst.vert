#version 450
layout(location = 0) in vec3 aPos; layout(location = 5) in vec4 iPos; layout(location = 6) in vec4 iPar;
layout(std140, set = 1, binding = 0) uniform S { mat4 lvp; vec4 scam; };
void main() {
    float c = cos(iPar.x), s = sin(iPar.x); mat3 r = mat3(c, 0, s, 0, 1, 0, -s, 0, c);
    gl_Position = lvp * vec4(r * (aPos * vec3(1, iPar.y, 1)) * iPos.w + iPos.xyz - scam.xyz, 1.0);
}
