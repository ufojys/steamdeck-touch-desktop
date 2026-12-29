// SPDX-License-Identifier: GPL-2.0-or-later
#pragma once
#include "core/region.h"
#include "effect/offscreeneffect.h"
#include "opengl/glframebuffer.h"
#include "opengl/glshader.h"
#include "opengl/gltexture.h"
#include "scene/backgroundeffectitem.h"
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
    struct Pane
    {
        Region shape; // 창 안에서 유리인 부분
        bool app = false; // 바탕색만 비치게 한 앱 창
        std::unique_ptr<BackgroundEffectItem> item; // 뒤가 바뀌면 다시 그리게 함
        std::unordered_map<RenderView *, Backdrop> backdrops;
    };

    void watch(EffectWindow *w);
    void update(EffectWindow *w);
    void drop(EffectWindow *w);
    bool isApp(EffectWindow *w) const;
    Region glassShape(EffectWindow *w) const;
    void drawGlass(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, Pane &pane, const Region &deviceRegion, const WindowPaintData &data);

    std::unordered_map<EffectWindow *, Pane> m_panes;
    std::unique_ptr<GLShader> m_glass, m_gauss, m_app;
    RenderView *m_view = nullptr;
    QStringList m_windows; // 창 전체를 유리로 할 프로그램
    float m_bendMax, m_bendBand, m_bendPower, m_dispersion, m_blur, m_rim, m_reflection, m_saturation, m_radius, m_sparkle, m_appDim;
    bool m_apps = true;
    QStringList m_solid; // 유리로 하지 않을 앱
    QVector4D m_tone;
    QVector2D m_keep; // 앱 바탕색을 남기는 정도: 어두운 앱, 밝은 앱

    void prePaintScreen(ScreenPrePaintData &data) override;
};

}
