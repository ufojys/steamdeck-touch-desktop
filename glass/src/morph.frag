#version 140
// 최대화하거나 되돌릴 때: 이전 모습과 새 모습을 늘이지 않고 원래 크기로 겹침.
// 본문은 왼쪽 위에, 제목은 가운데에, 툴바의 오른쪽 단추는 움직이는 테두리에 붙어 있어 두 겹으로 보이지 않음
uniform sampler2D sampler;  // 새 모습
uniform sampler2D before;   // 이전 모습
uniform vec4 modulation;
uniform vec2 size;          // 지금 창 크기 (모두 장치 픽셀)
uniform vec4 parts;         // 제목 표시줄 높이, 툴바가 끝나는 높이, 툴바 오른쪽 단추 자리의 폭, 오른쪽 사이드바의 폭
uniform float foot;         // 상태 표시줄의 높이
uniform vec4 frameNew;      // 그림 속 창의 크기와 그림자 여백
uniform vec4 frameOld;
uniform vec4 texNew;        // 그림의 크기, y의 시작과 방향
uniform vec4 texOld;
uniform float mixing;       // 0이면 이전, 1이면 새 모습
uniform float see;
uniform int count;
uniform vec4 box[10];
uniform vec4 tint[10];
in vec2 uv;
in vec2 pos;
out vec4 fragColor;

// 그 자리에 보일 내용이 그림에 있으면 1. 없으면 가장 가까운 줄을 돌려줌
float pick(sampler2D tex, vec4 frame, vec4 t, out vec4 c)
{
    float has = 1.0;
    vec2 p = pos, end = pos - size + frame.xy; // 왼쪽 위에서 잰 자리, 오른쪽 아래에서 잰 자리
    if (any(lessThan(pos, vec2(0.0))) || any(greaterThanEqual(pos, size))) { // 그림자
        p = mix(min(pos, frame.xy * 0.5), max(end, frame.xy * 0.5), step(size * 0.5, pos));
    } else {
        float right = pos.y < parts.y ? parts.z : parts.w;
        if (pos.x >= size.x - right) {
            p.x = end.x;
        } else {
            float from = 0.0;
            if (pos.y < parts.x && pos.x >= parts.z * 0.4) {
                p.x = pos.x - floor((size.x - frame.x) * 0.5);
                from = parts.z * 0.4;
            }
            has = float(p.x >= from && p.x < frame.x - right);
            p.x = clamp(p.x, from + 0.5, max(frame.x - right - 0.5, from + 0.5));
        }
        if (pos.y >= size.y - foot) {
            p.y = end.y;
        } else {
            has *= float(pos.y < frame.y - foot);
            p.y = min(pos.y, frame.y - foot - 0.5);
        }
    }
    p += frame.zw;
    c = any(lessThan(p, vec2(0.0))) || any(greaterThan(p, t.xy)) ? vec4(0.0) : texture(tex, vec2(p.x / t.x, t.z + t.w * p.y / t.y));
    return has;
}

void main()
{
    vec4 a, b;
    float hasOld = pick(before, frameOld, texOld, a), hasNew = pick(sampler, frameNew, texNew, b);
    float m = hasNew < 0.5 && hasOld > 0.5 ? 0.0 : hasOld < 0.5 ? 1.0 : mixing;
    if (all(greaterThanEqual(pos, vec2(0.0))) && all(lessThan(pos, size))) { // 한쪽의 둥근 모서리가 창 안에 비쳐 보이지 않게
        m = a.a < 0.95 && b.a > a.a ? 1.0 : b.a < 0.95 && a.a > b.a ? 0.0 : m;
    }
    vec4 c = mix(a, b, m);
    if (c.a > 0.8) {
        c = vec4(c.rgb / c.a, 1.0);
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
