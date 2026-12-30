#version 140
// 창 전체를 아주 납작하게 그려 가로줄이나 세로줄 몇 개만 얻음 (첫 줄이 창의 맨 위)
uniform vec2 frame;     // 창 크기 (장치 픽셀)
in vec2 position;
in vec2 texcoord;
out vec2 uv;
void main()
{
    gl_Position = vec4(position / frame * 2.0 - 1.0, 0.0, 1.0);
    uv = texcoord;
}
