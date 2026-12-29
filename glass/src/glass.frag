#version 140
// 유리 한 장. 길이는 모두 논리 픽셀(pt). 기본값은 macOS 27의 유리를 실제로 재서 맞춘 것
uniform sampler2D sharp;     // 유리 뒤의 그림 (밉맵 있음, 유리보다 margin만큼 넓게 담음)
uniform sampler2D soft;      // 흐리게 한 것 (밉맵: 주변 평균 밝기)
uniform vec2 texSize;        // 담은 그림의 크기 (장치 픽셀)
uniform vec4 box;            // 유리의 가운데와 반쪽 크기 (장치 픽셀, 그림 안의 좌표)
uniform float scale;         // 화면 배율
uniform float radius;        // 모서리 반지름
uniform float bendMax, bendBand, bendPower;   // 굴절: 가장자리에서 휘는 거리, 휘는 띠의 폭, 줄어드는 정도
uniform float dispersion;    // 분광: 빨강은 덜, 파랑은 더 휘는 비율
uniform float blurMix;       // 0 선명, 1 흐림
uniform float rim, reflection, saturation;
uniform vec4 tone;           // 바탕 밝기, 통과율, 밝은 빛을 눌러 주는 정도, 밝은 배경의 큰 판을 더 어둡게
uniform float dim;           // 앱 창 뒤의 유리는 글자가 잘 읽히게 더 어둡게
uniform float sparkle;       // 어두운 배경 속 밝은 점을 눌러 주는 정도
uniform float opacity;
in vec2 pos;                 // 그림 안의 좌표 (장치 픽셀, 위가 0)
out vec4 fragColor;

vec2 toUv(vec2 p) { return vec2(p.x / texSize.x, 1.0 - p.y / texSize.y); }

vec3 curve(vec3 c) { return tone.x + tone.y * c - tone.z * c * c; }

float edgeDistance(vec2 p, float r)
{
    vec2 q = abs(p) - box.zw + r;
    return -(length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r);
}

vec3 behind(vec2 p, float lod)
{
    vec2 uv = toUv(p);
    return mix(textureLod(sharp, uv, lod).rgb, textureLod(soft, uv, 0.0).rgb, blurMix);
}

void main()
{
    vec2 p = pos - box.xy;
    float r = radius * scale;
    float dpx = edgeDistance(p, r);
    if (dpx < -0.5) discard;
    float d = max(dpx, 0.0) / scale;

    // 바깥을 향하는 방향
    vec2 q = abs(p) - box.zw + r;
    vec2 n = (q.x > 0.0 && q.y > 0.0) ? normalize(q) : (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    n *= vec2(p.x < 0.0 ? -1.0 : 1.0, p.y < 0.0 ? -1.0 : 1.0);

    // 굴절: 볼록한 가장자리를 지난 빛은 안쪽에서 옴. 색마다 휘는 양이 달라 가장자리에 무지개빛이 생김
    float t = clamp(1.0 - d / bendBand, 0.0, 1.0);
    float bend = bendMax * pow(t, bendPower);
    float squeeze = abs(bendMax * bendPower * pow(t, bendPower - 1.0) / bendBand - 1.0);     // 몇 배로 눌려 보이는지 (계단 현상 방지)
    float lod = log2(max(squeeze, 1.0));
    vec2 in_ = -n * bend * scale;
    vec3 c;
    if (bend * dispersion * scale > 0.25) {
        c.r = behind(pos + in_ * (1.0 - dispersion), lod).r;
        c.g = behind(pos + in_, lod).g;
        c.b = behind(pos + in_ * (1.0 + dispersion), lod).b;
    } else {
        c = behind(pos + in_, lod);
    }

    // 투과: 글자가 읽히도록 밝기 범위를 좁힘. 주변이 밝으면 더 어둡게
    vec3 local = textureLod(soft, toUv(pos + in_), 3.0).rgb;
    float m = dot(local, vec3(0.299, 0.587, 0.114));
    float y = dot(c, vec3(0.299, 0.587, 0.114));
    c = max(mix(vec3(y), c, saturation), 0.0);
    c = curve(c) - sparkle * max(c - m, 0.0) - tone.w * smoothstep(0.5, 1.0, m);

    // 반사: 가장자리 바로 바깥의 그림이 거울처럼 비침 (비스듬할수록 많이 반사)
    vec3 outside = textureLod(sharp, toUv(pos + n * (2.0 * d + 1.0) * scale), 1.0).rgb;
    float fresnel = reflection * exp(-d / 1.6);
    c = mix(c, curve(outside), fresnel);

    // 위아래 모서리에 맺히는 빛. 바깥 색이 조금 섞임
    float px = 0.5 / scale;
    float a = max(d, px * 0.5);
    float glint = 0.10 * exp(-a / 2.2) + 0.36 * exp(-(a / 0.75) * (a / 0.75));
    c += rim * glint * abs(n.y) * mix(vec3(1.0), 0.4 + outside, 0.35);

    c *= dim;

    // 띠가 보이지 않게 아주 작은 잡음
    c += (fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715)))) - 0.5) / 255.0;

    float cover = clamp(dpx + 0.5, 0.0, 1.0) * opacity;
    fragColor = vec4(clamp(c, 0.0, 1.0) * cover, cover);
}
