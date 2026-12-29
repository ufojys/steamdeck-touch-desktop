#version 140
// 앱 창에서 바탕색만 비치게 함. 글자와 그림, 색이 있는 단추는 그대로
uniform sampler2D sampler;
uniform vec4 modulation;
uniform vec2 keep;      // 바탕을 얼마나 남길지: 어두운 앱, 밝은 앱
in vec2 uv;
flat in float dark;
out vec4 fragColor;
void main()
{
    vec4 c = texture(sampler, uv);
    if (c.a > 0.8) { // 그림자는 그대로
        vec3 t = c.rgb / c.a;
        float hi = max(t.r, max(t.g, t.b)), lo = min(t.r, min(t.g, t.b));
        float night = mix(keep.x, 1.0, smoothstep(0.20, 0.44, hi));
        float day = mix(1.0, keep.y, smoothstep(0.80, 0.94, lo));
        c *= mix(day, night, dark);
    }
    fragColor = c * modulation;
}
