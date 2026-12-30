// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once
#include "core/region.h"
#include "layout.h"
#include "effect/offscreeneffect.h"
#include "opengl/glframebuffer.h"
#include "opengl/glshader.h"
#include "opengl/gltexture.h"
#include "scene/backgroundeffectitem.h"
#include <QElapsedTimer>
#include <QPointer>
#include <QTimer>
#include <memory>
#include <unordered_map>

namespace KWin
{

class TouchGlass : public OffscreenEffect
{
    Q_OBJECT
    Q_PROPERTY(bool keyboard READ keyboard CONSTANT) // 화면 키보드가 유리 모양으로 떠도 되는지 확인하는 값

public:
    TouchGlass();
    ~TouchGlass() override;

    static bool supported();
    void reconfigure(ReconfigureFlags flags) override;
    void drawWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, int mask, const Region &deviceRegion, WindowPaintData &data) override;
    bool provides(Feature feature) override;
    bool keyboard() const
    {
        return true;
    }
    bool isActive() const override;
    bool blocksDirectScanout() const override;
    void prePaintWindow(RenderView *view, EffectWindow *w, WindowPrePaintData &data) override;
    int requestedEffectChainPosition() const override
    {
        return 20;
    }

private:
    struct Picture
    {
        std::unique_ptr<GLTexture> texture;
        std::unique_ptr<GLFramebuffer> fbo;
        bool fresh = false; // 새로 만들어 아직 전체를 읽지 못함
        bool make(GLenum format, const QSize &size, int levels);
    };
    struct Backdrop
    {
        Picture sharp, half, soft; // 뒤의 그림, 가로로 흐린 것, 다 흐린 것
    };
    struct Probe // 그래픽 카드가 창의 줄을 복사해 주기를 기다리는 동안
    {
        GLuint buffer = 0;
        GLsync fence = nullptr;
        int width = 0, height = 0;
        float scale = 1;
        ~Probe();
    };
    struct Pane
    {
        Region shape; // 창 안에서 유리인 부분
        bool app = false; // 제목 표시줄·툴바·사이드바만 유리인 앱 창
        TouchLayout::Layout layout, guess; // 지금 쓰는 구획, 한 번 더 확인할 구획
        bool settled = false; // 구획을 한 번이라도 정했는지
        bool dirty = true, waiting = false; // 창이 바뀌어 다시 봐야 함, 다시 볼 때를 기다리는 중
        QElapsedTimer looked;
        std::unique_ptr<Probe> probe;
        bool menu = false; // 시작 메뉴: 열리고 닫힐 때 메뉴와 함께 부드럽게 나타나고 사라짐
        float seen = 1, speed = 0, goal = 1;
        float level = 0; // 지금 비치는 정도 (앞에 있는 창과 뒤로 간 창 사이를 부드럽게 오감)
        std::unique_ptr<BackgroundEffectItem> item; // 뒤가 바뀌면 다시 그리게 함
        std::unordered_map<RenderView *, Backdrop> backdrops;
    };

    void watch(EffectWindow *w);
    void update(EffectWindow *w);
    void drop(EffectWindow *w);
    bool isApp(EffectWindow *w) const;
    Region glassShape(EffectWindow *w) const;
    bool front(EffectWindow *w) const;
    void look(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, Pane &pane, WindowPaintData &data);
    void collect();
    void shapeApp(EffectWindow *w, Pane &pane);
    void drawGlass(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, Pane &pane, const Region &deviceRegion, const WindowPaintData &data);

    std::unordered_map<EffectWindow *, Pane> m_panes;
    std::unique_ptr<GLShader> m_glass, m_gauss, m_app, m_probe;
    RenderView *m_view = nullptr;
    QStringList m_windows; // 창 전체를 유리로 할 프로그램
    float m_bendMax, m_bendBand, m_bendPower, m_dispersion, m_blur, m_rim, m_reflection, m_saturation, m_radius, m_sparkle, m_appDim, m_seeFront, m_seeBack;
    bool m_apps = true;
    QStringList m_solid; // 유리로 하지 않을 앱
    QVector4D m_tone;
    QPointer<EffectWindow> m_front; // 마지막으로 쓴 앱 창. 시작 메뉴나 패널을 열어도 그대로
    Picture m_rows, m_cols;
    QTimer m_collect;
    QElapsedTimer m_clock;

    void prePaintScreen(ScreenPrePaintData &data) override;
    void postPaintScreen() override;
};

}
