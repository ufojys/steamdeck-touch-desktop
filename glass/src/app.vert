#version 140
uniform mat4 modelViewProjectionMatrix;
in vec2 position;       // 창의 왼쪽 위가 0인 장치 픽셀
in vec2 texcoord;
out vec2 uv;
out vec2 pos;
void main()
{
    gl_Position = modelViewProjectionMatrix * vec4(position, 0.0, 1.0);
    uv = texcoord;
    pos = position;
}
