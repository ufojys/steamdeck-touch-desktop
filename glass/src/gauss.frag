#version 140
// 가우스 흐림 한 방향. 원본의 밉맵(1/4 크기)을 읽어 1/4 크기 그림에 그림
uniform sampler2D src;
uniform vec2 dir;       // 한 칸의 uv 크기 (가로 또는 세로)
uniform float sigma;    // 1/4 크기에서의 표준편차
uniform float lod;
in vec2 uv;
out vec4 fragColor;
void main()
{
    vec3 sum = textureLod(src, uv, lod).rgb;
    float total = 1.0;
    int n = int(min(ceil(sigma * 2.6), 16.0));
    for (int i = 1; i <= n; ++i) {
        float w = exp(-0.5 * float(i * i) / (sigma * sigma));
        sum += (textureLod(src, uv + dir * float(i), lod).rgb + textureLod(src, uv - dir * float(i), lod).rgb) * w;
        total += 2.0 * w;
    }
    fragColor = vec4(sum / total, 1.0);
}
