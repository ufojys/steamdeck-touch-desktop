#version 140
// 앱 창이 어두운 화면인지 밝은 화면인지를 창 곳곳을 찍어 보고 정함
uniform mat4 modelViewProjectionMatrix;
uniform sampler2D sampler;
in vec2 position;
in vec2 texcoord;
out vec2 uv;
flat out float dark;
void main()
{
    gl_Position = modelViewProjectionMatrix * vec4(position, 0.0, 1.0);
    uv = texcoord;
    float night = 0.0, total = 0.001;
    for (int i = 0; i < 144; ++i) {
        vec4 c = textureLod(sampler, (vec2(float(i % 12), float(i / 12)) + 0.5) / 12.0, 0.0);
        if (c.a > 0.8) { // 그림자는 빼고
            night += 1.0 - step(0.5, dot(c.rgb / c.a, vec3(0.299, 0.587, 0.114)));
            total += 1.0;
        }
    }
    dark = smoothstep(0.4, 0.6, night / total);
}
