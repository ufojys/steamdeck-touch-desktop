// SPDX-License-Identifier: GPL-2.0-or-later
// 창 그림의 가로줄과 세로줄 몇 개만 보고 제목 표시줄·툴바·사이드바와 본문을 나눔
#pragma once
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdlib>
#include <vector>

namespace TouchLayout
{

using Pixel = std::array<uint8_t, 4>;
static constexpr int s_lines = 32; // 가로줄과 세로줄을 각각 몇 개 볼지
static constexpr int s_same = 2; // 같은 색으로 보는 차이 (0~255)

struct Band
{
    float start = 0, size = 0; // 그 쪽 가장자리에서부터 (논리 픽셀)
    Pixel color{};
};
// 유리로 할 띠. 창 크기가 바뀌어도 가장자리에 붙어 있음
struct Layout
{
    std::vector<Band> top, left, right, bottom;
    float leftTop = 0; // 사이드바가 시작하는 높이 (창 맨 위까지 이어진 사이드바도 있음)
};

inline bool same(const Pixel &a, const Pixel &b, int limit = s_same)
{
    return std::abs(a[0] - b[0]) <= limit && std::abs(a[1] - b[1]) <= limit && std::abs(a[2] - b[2]) <= limit;
}

inline bool alike(const std::vector<Band> &a, const std::vector<Band> &b)
{
    return std::equal(a.begin(), a.end(), b.begin(), b.end(), [](const Band &x, const Band &y) {
        return std::abs(x.start - y.start) < 0.5f && std::abs(x.size - y.size) < 0.5f;
    });
}
inline bool alike(const Layout &a, const Layout &b)
{
    return alike(a.top, b.top) && alike(a.left, b.left) && alike(a.right, b.right) && alike(a.bottom, b.bottom) && std::abs(a.leftTop - b.leftTop) < 0.5f;
}

struct Tone
{
    Pixel color{};
    float share = 0; // 이 색이 차지하는 비율
};

inline Tone common(const std::vector<Pixel> &v)
{
    Tone best;
    size_t most = 0;
    for (size_t i = 0; i < v.size(); ++i) {
        if (v[i][3] < 200 || (most && same(v[i], best.color, 0))) {
            continue;
        }
        const size_t n = std::count_if(v.begin(), v.end(), [&](const Pixel &p) {
            return p[3] >= 200 && same(p, v[i]);
        });
        if (n > most) {
            most = n;
            best.color = v[i];
        }
    }
    best.share = v.empty() ? 0 : float(most) / v.size();
    return best;
}

// rows: 가로줄 s_lines개(각각 w칸), cols: 세로줄 s_lines개를 세로로 읽은 것(높이 h줄, 줄마다 s_lines칸)
class Reader
{
public:
    Reader(const Pixel *rows, const Pixel *cols, int w, int h, float scale)
        : m_rows(rows), m_cols(cols), m_w(w), m_h(h), m_scale(scale)
    {
    }

    // decoration: KWin이 그린 제목 표시줄 높이. browser: 웹 페이지 안은 나누지 않음. 본문을 알 수 없으면 false
    bool read(float decoration, bool browser, Layout &out)
    {
        const float s = m_scale;
        std::vector<Pixel> middle;
        for (int j = 0; j < s_lines; ++j) {
            if (at(j, m_h) > m_h * 0.35 && at(j, m_h) < m_h * 0.92) {
                for (int i = 0; i < 40; ++i) {
                    middle.push_back(m_rows[j * m_w + int(m_w * (0.45 + 0.47 * i / 40))]);
                }
            }
        }
        const Tone body = common(middle);
        m_known = body.share >= 0.3f;
        m_body = body.color;

        // 위쪽: 제목 표시줄, 메뉴, 툴바, 탭
        std::vector<Tone> tones(m_h);
        for (int y = 0; y < m_h; ++y) {
            tones[y] = common(std::vector<Pixel>(m_cols + y * s_lines, m_cols + (y + 1) * s_lines));
        }
        const int title = std::clamp(int(decoration * s + 0.5f), 0, m_h);
        if (title > 0) {
            std::vector<Pixel> all;
            for (int y = 0; y < title; y += 2) {
                all.insert(all.end(), m_cols + y * s_lines, m_cols + (y + 1) * s_lines);
            }
            out.top.push_back({0, title / s, common(all).color});
        }
        walk(tones, title, 124 * s, 24 * s, 64 * s, browser, 64 * s, true, out.top);
        const int top = out.top.empty() ? 0 : int((out.top.back().start + out.top.back().size) * s + 0.5f);
        out.leftTop = top / s;
        if (browser) {
            return true;
        }

        // 아래쪽: 상태 표시줄
        std::vector<Tone> turned(tones.rbegin(), tones.rend() - top);
        walk(turned, 0, 60 * s, 0, 0, false, 0, false, out.bottom);
        if (extent(out.bottom) < 16) {
            out.bottom.clear();
        }
        const int bottom = m_h - int(extent(out.bottom) * s);

        // 왼쪽과 오른쪽: 사이드바
        std::vector<Tone> across(m_w);
        for (int x = 0; x < m_w; ++x) {
            std::vector<Pixel> v;
            for (int j = 0; j < s_lines; ++j) {
                if (const int y = at(j, m_h); y > top + 6 * s && y < bottom - 6 * s) {
                    v.push_back(m_rows[j * m_w + x]);
                }
            }
            across[x] = common(v);
        }
        walk(across, 0, m_w * 0.42f, 120 * s, m_w * 0.4f, false, 0, false, out.left);
        if (std::none_of(out.left.begin(), out.left.end(), [](const Band &b) {
                return b.size >= 64;
            })) {
            out.left.clear(); // 줄 번호나 단추 한 줄은 사이드바로 보지 않음
        }
        std::reverse(across.begin(), across.end());
        walk(across, 0, m_w * 0.4f, 140 * s, m_w * 0.4f, false, 0, false, out.right);
        if (extent(out.right) < 140) {
            out.right.clear();
        }

        // 사이드바가 툴바 옆으로 창 맨 위까지 이어지는지
        if (!out.left.empty()) {
            for (auto band = out.top.rbegin(); band != out.top.rend(); ++band) {
                std::vector<Pixel> v;
                for (int y = band->start * s + 2; y < (band->start + band->size) * s - 2; y += 2) {
                    for (int i = 0; i < s_lines; ++i) {
                        if (at(i, m_w) > out.left.back().start * s && at(i, m_w) < extent(out.left) * s) {
                            v.push_back(m_cols[y * s_lines + i]);
                        }
                    }
                }
                const Tone t = common(v);
                if (t.share < 0.4f || !same(t.color, out.left.back().color) || same(t.color, band->color)) {
                    break;
                }
                out.leftTop = band->start;
            }
        }
        return m_known;
    }

private:
    static int at(int i, int size)
    {
        return int((i + 0.5) * size / s_lines);
    }
    static float extent(const std::vector<Band> &v)
    {
        return v.empty() ? 0 : v.back().start + v.back().size;
    }

    // 가장자리에서 안쪽으로 가며 본문이 시작되기 전까지의 띠를 모음.
    // 본문과 색이 같은 띠는 구분선으로 막혀 있고 크기가 twinMin~twinMax일 때 한 번만 인정
    void walk(const std::vector<Tone> &tones, int from, float limit, float twinMin, float twinMax, bool stopAtLine, float lineAfter, bool join, std::vector<Band> &out) const
    {
        struct Run
        {
            int start, size;
            Pixel color;
            float share;
            bool noise;
        };
        std::vector<Run> runs;
        const int count = tones.size();
        for (int i = from; i < count; ++i) {
            const bool noise = tones[i].share < 0.4f;
            if (!runs.empty() && noise == runs.back().noise && (noise || same(tones[i].color, runs.back().color))) {
                runs.back().size++;
                runs.back().share = std::min(runs.back().share, tones[i].share);
            } else {
                // 글자나 그림 때문에 잠깐 끊긴 것은 이음
                if (runs.size() >= 2 && !noise && runs.back().noise && runs.back().size <= 12 * m_scale && same(runs[runs.size() - 2].color, tones[i].color)) {
                    const int gap = runs.back().size;
                    runs.pop_back();
                    runs.back().size += gap + 1;
                } else {
                    runs.push_back({i, 1, tones[i].color, tones[i].share, noise});
                }
            }
            if (i - from > limit + twinMax + 8 * m_scale) {
                break;
            }
        }
        const int thin = std::max(3, int(2 * m_scale + 0.5f));
        // 넓은 입력란이 있는 툴바: 위아래로 같은 색 사이에 낀 다른 색은 한 띠로 봄
        for (size_t k = 0; join && k + 2 < runs.size(); ++k) {
            for (size_t n = k + 2; n < runs.size() && n <= k + 4; ++n) {
                if (runs[k].size > 1 && !runs[k].noise && !runs[n].noise && runs[n].size > 1 && same(runs[k].color, runs[n].color) && runs[n].start + runs[n].size - runs[k].start <= 64 * m_scale && runs[n - 1].start - runs[k].start - runs[k].size + runs[n - 1].size > 16 * m_scale) {
                    runs[k].size = runs[n].start + runs[n].size - runs[k].start;
                    runs.erase(runs.begin() + k + 1, runs.begin() + n + 1);
                    break;
                }
            }
        }
        const auto isLine = [&](size_t k) {
            return k < runs.size() && !runs[k].noise && runs[k].size <= thin && runs[k].share >= 0.85f;
        };
        for (size_t k = 0; k < runs.size(); ++k) {
            const Run &r = runs[k];
            if (r.noise) {
                break;
            }
            if (r.size <= thin) {
                if (stopAtLine && isLine(k) && r.start >= lineAfter) {
                    break;
                }
                continue;
            }
            if (r.start + r.size > limit) {
                break;
            }
            const bool twin = m_known && same(r.color, m_body);
            if (twin && !(isLine(k + 1) && r.size >= twinMin && r.size <= twinMax)) {
                break;
            }
            out.push_back({r.start / m_scale, r.size / m_scale, r.color});
            if (twin) {
                break;
            }
        }
    }

    const Pixel *m_rows, *m_cols;
    int m_w, m_h;
    float m_scale;
    bool m_known = false;
    Pixel m_body{};
};

}
