#version 140
// 앱 창의 제목 표시줄·툴바·사이드바에서 바탕색만 비치게 함. 본문과 글자, 그림, 단추는 그대로
uniform sampler2D sampler;
uniform vec4 modulation;
uniform float see;          // 바탕이 비치는 정도
uniform int count;          // 0이면 전부 불투명
uniform vec4 box[10];       // 띠의 왼쪽, 위, 오른쪽, 아래 (장치 픽셀)
uniform vec4 tint[10];      // 그 띠의 바탕색
in vec2 uv;
in vec2 pos;
out vec4 fragColor;
void main()
{
    vec4 c = texture(sampler, uv);
    if (c.a > 0.8) { // 그림자는 그대로
        c = vec4(c.rgb / c.a, 1.0); // 앱이 스스로 반투명해도 본문은 불투명하게
        for (int i = 0; i < count; ++i) {
            if (pos.x >= box[i].x && pos.y >= box[i].y && pos.x < box[i].z && pos.y < box[i].w) {
                vec3 d = abs(c.rgb - tint[i].rgb);
                c *= 1.0 - see * (1.0 - smoothstep(0.012, 0.10, max(d.r, max(d.g, d.b))));
                break;
            }
        }
    }
    fragColor = c * modulation;
}
