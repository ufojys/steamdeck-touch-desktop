// SPDX-License-Identifier: GPL-2.0-or-later
// 터치 유리: 패널·메뉴·팝업 뒤의 그림을 읽어 유리를 지난 것처럼 다시 그리는 KWin 효과
#include "touchglass.h"
#include "shaders.h"

#include "core/pixelgrid.h"
#include "core/renderloop.h"
#include "core/rendertarget.h"
#include "core/renderviewport.h"
#include "effect/effecthandler.h"
#include "opengl/eglcontext.h"
#include "opengl/glshadermanager.h"
#include "opengl/glvertexbuffer.h"
#include "scene/windowitem.h"
#include "layershellv1window.h"
#include "wayland/backgroundeffect_v1.h"
#include "wayland/layershell_v1.h"
#include "wayland/surface.h"
#include "wayland_server.h"
#include "window.h"

#include <KConfigGroup>
#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QMatrix4x4>
#include <QPointer>
#include <QProcess>
#include <algorithm>
#include <cmath>
#include <dlfcn.h>

namespace KWin
{

// KWin은 LayerShellV1Window의 함수를 플러그인에 내보내지 않아서 멤버를 직접 읽음 (플러그인은 같은 버전의 KWin에서만 켜짐)
struct LayerSurfaceTag
{
};
LayerSurfaceV1Interface *LayerShellV1Window::*layerSurface(LayerSurfaceTag);
template<LayerSurfaceV1Interface *LayerShellV1Window::*Member>
struct LayerSurfaceAccess
{
    friend LayerSurfaceV1Interface *LayerShellV1Window::*layerSurface(LayerSurfaceTag)
    {
        return Member;
    }
};
template struct LayerSurfaceAccess<&LayerShellV1Window::m_shellSurface>;

static constexpr int s_margin = 24; // 유리 바깥을 얼마나 더 읽을지 (반사와 흐림에 씀, 논리 픽셀)
static constexpr int s_grid = 4; // 배율 1.25에서도 장치 픽셀에 딱 맞는 칸

static const char *const s_screenVert = R"(#version 140
uniform mat4 modelViewProjectionMatrix;
in vec2 position;
in vec2 texcoord;
out vec2 pos;
void main() { gl_Position = modelViewProjectionMatrix * vec4(position, 0.0, 1.0); pos = texcoord; }
)";
static const char *const s_fullVert = R"(#version 140
in vec2 position;
in vec2 texcoord;
out vec2 uv;
void main() { gl_Position = vec4(position, 0.0, 1.0); uv = texcoord; }
)";

// 켜져 있는 동안만 있는 표시(KWin의 번호). 주인이 죽었는데 남아 있으면 유리를 켠 채 죽은 것
static QString runningMark()
{
    return qEnvironmentVariable("XDG_RUNTIME_DIR", QStringLiteral("/tmp")) + QStringLiteral("/touchglass.pid");
}

static qint64 markOwner()
{
    QFile mark(runningMark());
    return mark.open(QIODevice::ReadOnly) ? mark.readAll().trimmed().toLongLong() : 0;
}

static bool isRunningKWin(qint64 pid)
{
    QFile name(QStringLiteral("/proc/%1/comm").arg(pid));
    return pid > 0 && name.open(QIODevice::ReadOnly) && name.readAll().startsWith("kwin_wayland");
}

static bool crashedBefore()
{
    static const bool crashed = []() {
        const qint64 owner = markOwner();
        if (!QFile::exists(runningMark()) || owner == QCoreApplication::applicationPid() || isRunningKWin(owner)) {
            return false; // 창 안에서 따로 실행한 KWin일 수도 있음
        }
        // 되풀이해서 죽지 않게 다음 로그인까지 원래 화면으로 (glass.sh는 플러그인 폴더 위에 있음)
        Dl_info info;
        if (dladdr(reinterpret_cast<void *>(&runningMark), &info) && info.dli_fname) {
            const QString script = QDir::cleanPath(QFileInfo(QString::fromLocal8Bit(info.dli_fname)).absolutePath() + QStringLiteral("/../../../../glass.sh"));
            QProcess::startDetached(QStringLiteral("/bin/bash"), {script, QStringLiteral("crashed")});
        }
        return true;
    }();
    return crashed;
}

bool TouchGlass::supported()
{
    if (crashedBefore()) {
        return false;
    }
    return effects->isOpenGLCompositing() && effects->waylandDisplay();
}

TouchGlass::TouchGlass()
{
    m_glass = ShaderManager::instance()->loadShaderFromCode(s_screenVert, glassFrag);
    m_gauss = ShaderManager::instance()->loadShaderFromCode(s_fullVert, gaussFrag);
    m_app = ShaderManager::instance()->loadShaderFromCode(appVert, appFrag);
    if (!m_glass || !m_gauss || !m_app) {
        qWarning("touchglass: 셰이더를 만들지 못함");
        m_glass.reset();
        return;
    }
    if (QFile mark(runningMark()); !isRunningKWin(markOwner()) && mark.open(QIODevice::WriteOnly)) {
        mark.write(QByteArray::number(QCoreApplication::applicationPid()));
    }
    reconfigure(ReconfigureAll);
    waylandServer()->backgroundEffectManager()->addBlurCapability();
    connect(effects, &EffectsHandler::windowAdded, this, &TouchGlass::watch);
    connect(effects, &EffectsHandler::windowDeleted, this, [this](EffectWindow *w) {
        effects->makeOpenGLContextCurrent();
        m_panes.erase(w);
    });
    connect(effects, &EffectsHandler::activeFullScreenEffectChanged, this, []() {
        effects->addRepaintFull();
    });
    connect(effects, &EffectsHandler::viewRemoved, this, [this](RenderView *view) {
        effects->makeOpenGLContextCurrent();
        for (auto &[w, pane] : m_panes) {
            pane.backdrops.erase(view);
        }
    });
    const auto windows = effects->stackingOrder();
    for (EffectWindow *w : windows) {
        watch(w);
    }
}

TouchGlass::~TouchGlass()
{
    if (markOwner() == QCoreApplication::applicationPid()) {
        QFile::remove(runningMark());
    }
    if (m_glass) {
        waylandServer()->backgroundEffectManager()->removeBlurCapability();
    }
    effects->makeOpenGLContextCurrent();
    const auto windows = effects->stackingOrder();
    for (EffectWindow *w : windows) {
        drop(w);
    }
    m_panes.clear();
    m_app.reset();
    m_glass.reset();
    m_gauss.reset();
}

void TouchGlass::reconfigure(ReconfigureFlags)
{
    if (!m_glass) {
        return; // 셰이더를 만들지 못해 아무것도 그리지 않는 상태
    }
    effects->makeOpenGLContextCurrent();
    const KConfigGroup c = effects->config()->group(QStringLiteral("Effect-touchglass"));
    const auto num = [&c](const char *key, double fallback) {
        const double value = c.readEntry(key, fallback);
        return float(std::isfinite(value) ? std::clamp(value, 0.0, 200.0) : fallback);
    };
    m_bendMax = num("Refraction", 44);
    m_bendBand = std::max(num("RefractionBand", 20), 1.0f);
    m_bendPower = std::max(num("RefractionPower", 2.5), 1.0f);
    m_dispersion = num("Dispersion", 0.05);
    m_blur = num("Blur", 7.5);
    m_rim = num("Rim", 0.6);
    m_reflection = num("Reflection", 0.3);
    m_saturation = num("Saturation", 1.35);
    m_radius = num("Radius", 0);
    m_tone = QVector4D(num("Base", 0.125), num("Transmission", 0.8), num("Shoulder", 0.195), num("Protect", 0.155));
    m_sparkle = num("Sparkle", 0.22);
    m_appDim = num("AppDim", 0.7);
    m_apps = c.readEntry("Apps", true);
    m_solid = c.readEntry("AppExclude", QStringList()) + QStringList{QStringLiteral("mpv"), QStringLiteral("vlc"), QStringLiteral("haruna"), QStringLiteral("gamescope"), QStringLiteral("spectacle"), QStringLiteral("steam_app_"), QStringLiteral("moonlight"), QStringLiteral("retroarch"), QStringLiteral("kdenlive"), QStringLiteral("krita"), QStringLiteral("gimp"), QStringLiteral("gwenview"), QStringLiteral("obsproject"),
        // 창으로 띄운 게임: Wine과 에뮬레이터
        QStringLiteral(".exe"), QStringLiteral("minecraft"), QStringLiteral("dolphin-emu"), QStringLiteral("dolphinemu"), QStringLiteral("pcsx2"), QStringLiteral("ppsspp"), QStringLiteral("rpcs3"), QStringLiteral("cemu"), QStringLiteral("duckstation"), QStringLiteral("azahar"), QStringLiteral("ryujinx")};
    m_keep = QVector2D(std::min(num("AppDark", 0.4), 1.0f), std::min(num("AppLight", 0.8), 1.0f));
    m_windows = c.readEntry("Windows", QStringList());
    const auto windows = effects->stackingOrder();
    for (EffectWindow *w : windows) {
        update(w);
    }
    effects->addRepaintFull();
}

void TouchGlass::watch(EffectWindow *w)
{
    if (SurfaceInterface *surface = w->surface()) {
        // 팝업은 같은 surface로 창만 새로 만들어 다시 뜨므로, 이 연결이 창보다 오래 남을 수 있음
        connect(surface, &SurfaceInterface::blurChanged, this, [this, window = QPointer<EffectWindow>(w)]() {
            if (window) {
                update(window);
            }
        });
    }
    connect(w, &EffectWindow::windowFrameGeometryChanged, this, [this, w]() {
        update(w);
    });
    connect(w, &EffectWindow::windowFullScreenChanged, this, [this, w]() {
        update(w);
    });
    if (Window *window = w->window()) { // 앱 이름이 창보다 늦게 정해지는 경우
        connect(window, &Window::windowClassChanged, this, [this, target = QPointer<EffectWindow>(w)]() {
            if (target) {
                update(target);
            }
        });
    }
    update(w);
}

static QString layerScope(EffectWindow *w)
{
    // 창이 사라지는 중에는 KWin 쪽 정보가 없으므로, 살아 있을 때 읽어 둔 값을 씀
    static const char key[] = "touchglassScope";
    const QVariant known = w->property(key);
    if (known.isValid() || w->isDeleted() || !w->window()) {
        return known.toString();
    }
    QString scope;
    if (w->window()->inherits("KWin::LayerShellV1Window")) {
        if (const auto surface = static_cast<LayerShellV1Window *>(w->window())->*layerSurface(LayerSurfaceTag())) {
            scope = surface->scope();
        }
    }
    w->setProperty(key, scope);
    return scope;
}

bool TouchGlass::isApp(EffectWindow *w) const
{
    if (!m_apps || w->isFullScreen() || w->isDesktop() || w->isDock() || w->isPopupWindow() || !(w->isNormalWindow() || w->isDialog() || w->isUtility()) || !layerScope(w).isEmpty()) {
        return false;
    }
    const QString name = w->window()->resourceClass();
    if (name.isEmpty() || name.endsWith(QLatin1String("plasmashell"))) {
        return false;
    }
    return std::none_of(m_solid.begin(), m_solid.end(), [&name](const QString &s) {
        return name.contains(s, Qt::CaseInsensitive);
    });
}

Region TouchGlass::glassShape(EffectWindow *w) const
{
    SurfaceInterface *surface = w->surface();
    if (!surface || w->isDesktop()) {
        return Region();
    }
    const RectF contents = w->contentsRect();
    const RegionF asked = surface->blurRegion();
    if (!asked.isEmpty()) {
        Region shape;
        for (const RectF &r : asked.rects()) {
            shape += r.translated(contents.topLeft()).intersected(contents).toAlignedRect();
        }
        return shape;
    }
    const QString scope = layerScope(w);
    if (scope == QLatin1String("touch-keyboard")) {
        // 보이는 창은 늘 가장 클 때 크기이고, 자판이 차지한 만큼은 터치를 받는 창의 크기로 알 수 있음
        const auto windows = effects->stackingOrder();
        for (EffectWindow *other : windows) {
            if (!other->isDeleted() && layerScope(other) == QLatin1String("touch-keyboard-input")) {
                return Region(other->frameGeometry().translated(-w->pos()).intersected(contents).toAlignedRect());
            }
        }
        return Region();
    }
    const bool whole = scope == QLatin1String("touch-start-menu") || m_windows.contains(w->window()->resourceClass()) || m_windows.contains(w->caption());
    return whole ? Region(contents.toAlignedRect()) : Region();
}

void TouchGlass::drop(EffectWindow *w)
{
    const auto it = m_panes.find(w);
    if (it == m_panes.end()) {
        return;
    }
    if (it->second.app) {
        setShader(w, nullptr);
        unredirect(w);
        w->addRepaintFull();
    }
    effects->makeOpenGLContextCurrent();
    m_panes.erase(w);
}

void TouchGlass::update(EffectWindow *w)
{
    if (w->isDeleted()) {
        return; // 닫히는 동안에는 마지막 모습 그대로
    }
    if (layerScope(w) == QLatin1String("touch-keyboard-input")) {
        const auto windows = effects->stackingOrder();
        for (EffectWindow *other : windows) {
            if (layerScope(other) == QLatin1String("touch-keyboard")) {
                update(other);
            }
        }
        return;
    }
    const bool app = isApp(w);
    const Region shape = app ? Region(Rect(QPoint(0, 0), w->frameGeometry().toAlignedRect().size())) : glassShape(w);
    if (const auto old = m_panes.find(w); old != m_panes.end() && old->second.app != app) {
        drop(w);
    }
    const auto it = m_panes.find(w);
    if (shape.isEmpty()) {
        if (it != m_panes.end()) {
            drop(w);
        }
        return;
    }
    Pane &pane = m_panes[w];
    if (app && !pane.app) {
        pane.app = true;
        redirect(w);
        setShader(w, m_app.get());
    }
    pane.shape = shape;
    if (!pane.item) {
        pane.item = std::make_unique<BackgroundEffectItem>(w->windowItem());
        pane.item->setPixelsToExpandRepaintsBelowOpaqueRegions(s_margin);
    }
    pane.item->setEffectBoundingRect(RectF(shape.boundingRect().adjusted(-s_margin, -s_margin, s_margin, s_margin)));
}

bool TouchGlass::Picture::make(GLenum format, const QSize &size, int levels)
{
    if (texture && texture->size() == size && texture->internalFormat() == format) {
        return true;
    }
    fbo.reset();
    texture.reset();
    if (size.isEmpty()) {
        return false;
    }
    fresh = true;
    levels = std::min(levels, 1 + int(std::log2(std::max(size.width(), size.height())))); // 아주 작은 그림은 밉맵을 그만큼 만들 수 없음
    texture = GLTexture::allocate(format, size, levels);
    if (!texture) {
        return false;
    }
    texture->setFilter(levels > 1 ? GL_LINEAR_MIPMAP_LINEAR : GL_LINEAR);
    texture->setWrapMode(GL_CLAMP_TO_EDGE);
    fbo = std::make_unique<GLFramebuffer>(texture.get());
    if (!fbo->valid()) {
        texture.reset();
        return false;
    }
    EglContext::currentContext()->pushFramebuffer(fbo.get());
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    EglContext::currentContext()->popFramebuffer();
    return true;
}

void TouchGlass::prePaintScreen(ScreenPrePaintData &data)
{
    m_view = data.view;
    effects->prePaintScreen(data);
}

void TouchGlass::prePaintWindow(RenderView *view, EffectWindow *w, WindowPrePaintData &data)
{
    effects->prePaintWindow(view, w, data);
    if (m_panes.contains(w)) {
        data.setTranslucent(); // 뒤의 창도 그리게 함
    }
}

void TouchGlass::drawWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, int mask, const Region &deviceRegion, WindowPaintData &data)
{
    if (const auto it = m_panes.find(w); it != m_panes.end()) {
        const bool plain = effects->activeFullScreenEffect(); // 창 전체 보기 같은 화면에서는 유리를 그리지 않으므로 앱 바탕도 원래대로
        if (!plain) {
            drawGlass(renderTarget, viewport, w, it->second, deviceRegion, data);
        }
        if (it->second.app) {
            ShaderBinder binder(m_app.get());
            m_app->setUniform("keep", plain ? QVector2D(1, 1) : m_keep);
        }
    }
    OffscreenEffect::drawWindow(renderTarget, viewport, w, mask, deviceRegion, data);
}

void TouchGlass::drawGlass(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, Pane &pane, const Region &deviceRegion, const WindowPaintData &data)
{
    const double scale = viewport.scale();
    const double opacity = data.opacity() * w->opacity();
    if (opacity <= 0) {
        return;
    }
    // 창이 움직이거나 커지는 중이면 유리도 따라감
    const auto place = [&](const RectF &r) {
        return RectF(w->x() + data.xTranslation() + r.x() * data.xScale(), w->y() + data.yTranslation() + r.y() * data.yScale(), r.width() * data.xScale(), r.height() * data.yScale());
    };
    const RectF glass = place(RectF(pane.shape.boundingRect()));
    const RectF view = viewport.renderRect();

    // 읽어 올 범위: 유리와 그 둘레. 칸에 맞춰 넓힌 뒤 화면 안으로 자름
    const auto down = [](double v, double origin) {
        return int(origin + std::floor((v - origin) / s_grid) * s_grid);
    };
    const auto up = [](double v, double origin) {
        return int(origin + std::ceil((v - origin) / s_grid) * s_grid);
    };
    const RectF want = glass.adjusted(-s_margin, -s_margin, s_margin, s_margin).intersected(view);
    if (want.isEmpty() || glass.intersected(view).isEmpty()) {
        return;
    }
    const QPoint a(down(want.left(), view.x()), down(want.top(), view.y()));
    const QPoint b(std::min(up(want.right(), view.x()), int(std::ceil(view.right()))), std::min(up(want.bottom(), view.y()), int(std::ceil(view.bottom()))));
    const Rect area(a.x(), a.y(), b.x() - a.x(), b.y() - a.y());
    const QSize size(std::lround(area.width() * scale), std::lround(area.height() * scale));

    // 실제로 다시 칠할 조각
    const Rect areaDevice = viewport.mapToDeviceCoordinatesAligned(area);
    QList<RectF> pieces;
    for (const Rect &r : pane.shape.rects()) {
        const RectF piece = viewport.mapToDeviceCoordinates(place(RectF(r))).rounded();
        if (deviceRegion == Region::infinite()) {
            pieces.append(piece);
        } else {
            for (const Rect &clip : deviceRegion.rects()) {
                if (const RectF part = piece.intersected(RectF(clip)); !part.isEmpty()) {
                    pieces.append(part);
                }
            }
        }
    }
    if (pieces.isEmpty()) {
        return;
    }

    const GLenum format = renderTarget.texture() ? renderTarget.texture()->internalFormat() : GL_RGBA8;
    const QSize quarter((size.width() + 3) / 4, (size.height() + 3) / 4);
    if (pane.backdrops.size() > 4 && !pane.backdrops.contains(m_view)) {
        pane.backdrops.clear(); // 화면 사진처럼 잠깐 쓰고 버린 화면의 것
    }
    Backdrop &back = pane.backdrops[m_view];
    if (!back.sharp.make(format, size, 4) || !back.half.make(format, quarter, 1) || !back.soft.make(format, quarter, 4)) {
        return;
    }

    // 1. 유리 뒤의 그림을 읽음. 이번에 새로 그려진 부분만 (나머지에는 지난번 유리가 이미 그려져 있음)
    const auto copy = [&](const Rect &r) {
        const Rect to(std::lround((r.x() - area.x()) * scale), std::lround((r.y() - area.y()) * scale), std::lround(r.width() * scale), std::lround(r.height() * scale));
        back.sharp.fbo->blitFromRenderTarget(renderTarget, viewport, r, to);
    };
    if (deviceRegion == Region::infinite()) {
        copy(area);
    } else {
        const Region fresh = viewport.mapFromDeviceCoordinatesContained(deviceRegion & areaDevice) & area;
        for (const Rect &r : fresh.rects()) {
            const int x0 = r.left() == area.left() ? r.left() : up(r.left(), area.x()), y0 = r.top() == area.top() ? r.top() : up(r.top(), area.y());
            const int x1 = r.right() == area.right() ? r.right() : down(r.right(), area.x()), y1 = r.bottom() == area.bottom() ? r.bottom() : down(r.bottom(), area.y());
            if (x1 > x0 && y1 > y0) {
                copy(Rect(x0, y0, x1 - x0, y1 - y0));
            }
        }
    }
    if (back.sharp.fresh) {
        back.sharp.fresh = false;
        if (deviceRegion != Region::infinite() && !(Region(areaDevice) - deviceRegion).isEmpty()) {
            effects->addRepaint(area); // 일부만 읽었으므로 다음 화면에서 전체를 다시 읽음
        }
    }
    glActiveTexture(GL_TEXTURE0);
    back.sharp.texture->bind();
    back.sharp.texture->generateMipmaps();

    GLVertexBuffer *vbo = GLVertexBuffer::streamingBuffer();
    vbo->reset();
    QList<GLVertex2D> v;
    v.reserve(6 + pieces.size() * 6);
    const auto quad = [&v](const RectF &p, const RectF &t) {
        const auto at = [&](double x, double y) {
            return GLVertex2D{QVector2D(p.x() + p.width() * x, p.y() + p.height() * y), QVector2D(t.x() + t.width() * x, t.y() + t.height() * y)};
        };
        v << at(0, 0) << at(1, 1) << at(0, 1) << at(0, 0) << at(1, 0) << at(1, 1);
    };
    quad(RectF(-1, -1, 2, 2), RectF(0, 0, 1, 1));
    for (const RectF &p : std::as_const(pieces)) {
        quad(p, p.translated(-QPointF(areaDevice.topLeft())));
    }
    vbo->setVertices(v);
    vbo->bindArrays();
    glDisable(GL_BLEND);

    // 2. 흐림. 얇은 판은 맑고 큰 판일수록 뿌옇게
    const double thin = std::min(glass.width(), glass.height());
    const double grow = std::clamp((thin - 60.0) / 140.0, 0.0, 1.0);
    {
        ShaderBinder binder(m_gauss.get());
        m_gauss->setUniform("src", 0);
        m_gauss->setUniform("sigma", float(std::max(m_blur * scale / 4.0, 0.3)));
        m_gauss->setUniform("lod", 2.0f);
        m_gauss->setUniform("dir", QVector2D(1.0f / quarter.width(), 0));
        EglContext::currentContext()->pushFramebuffer(back.half.fbo.get());
        vbo->draw(GL_TRIANGLES, 0, 6);
        EglContext::currentContext()->popFramebuffer();
        back.half.texture->bind();
        m_gauss->setUniform("lod", 0.0f);
        m_gauss->setUniform("dir", QVector2D(0, 1.0f / quarter.height()));
        EglContext::currentContext()->pushFramebuffer(back.soft.fbo.get());
        vbo->draw(GL_TRIANGLES, 0, 6);
        EglContext::currentContext()->popFramebuffer();
    }
    glActiveTexture(GL_TEXTURE1);
    back.soft.texture->bind();
    back.soft.texture->generateMipmaps();
    glActiveTexture(GL_TEXTURE0);
    back.sharp.texture->bind();

    // 3. 유리
    {
        ShaderBinder binder(m_glass.get());
        const RectF box = RectF(viewport.mapToDeviceCoordinates(glass).rounded()).translated(-QPointF(areaDevice.topLeft()));
        m_glass->setUniform(GLShader::Mat4Uniform::ModelViewProjectionMatrix, viewport.projectionMatrix());
        m_glass->setUniform("sharp", 0);
        m_glass->setUniform("soft", 1);
        m_glass->setUniform("texSize", QVector2D(size.width(), size.height()));
        m_glass->setUniform("box", QVector4D(box.x() + box.width() / 2, box.y() + box.height() / 2, box.width() / 2, box.height() / 2));
        m_glass->setUniform("scale", float(scale));
        m_glass->setUniform("radius", m_radius);
        m_glass->setUniform("bendMax", float(std::min<double>(m_bendMax, thin * 0.48)));
        m_glass->setUniform("bendBand", float(std::min<double>(m_bendBand, thin / 3)));
        m_glass->setUniform("bendPower", m_bendPower);
        m_glass->setUniform("dispersion", m_dispersion);
        m_glass->setUniform("blurMix", m_blur > 0 ? float(grow) : 0.0f);
        m_glass->setUniform("rim", m_rim);
        m_glass->setUniform("reflection", m_reflection);
        m_glass->setUniform("saturation", m_saturation);
        m_glass->setUniform("tone", QVector4D(m_tone.x(), m_tone.y(), m_tone.z(), m_tone.w() * grow));
        m_glass->setUniform("sparkle", m_sparkle);
        m_glass->setUniform("dim", pane.app ? m_appDim : 1.0f);
        m_glass->setUniform("opacity", float(opacity));
        glEnable(GL_BLEND);
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        vbo->draw(GL_TRIANGLES, 6, pieces.size() * 6);
        glDisable(GL_BLEND);
    }
    vbo->unbindArrays();
}

bool TouchGlass::provides(Feature feature)
{
    return feature == Blur;
}

bool TouchGlass::blocksDirectScanout() const
{
    // 유리나 비치는 앱 창이 맨 위에 보이는 동안에는 KWin이 창을 화면에 바로 보내면 안 됨(유리가 빠짐).
    // 전체 화면 앱이 맨 위면 게임과 영상은 그대로 바로 보냄
    const auto windows = effects->stackingOrder();
    for (auto it = windows.rbegin(); it != windows.rend(); ++it) {
        EffectWindow *w = *it;
        if (w->isDeleted() || w->isMinimized() || w->isHidden() || !w->isOnCurrentDesktop() || w->opacity() <= 0) {
            continue;
        }
        if (m_panes.contains(w)) {
            return true;
        }
        if (w->isFullScreen()) {
            return false;
        }
    }
    return false;
}

bool TouchGlass::isActive() const
{
    return m_glass && !effects->isScreenLocked();
}

KWIN_EFFECT_FACTORY_SUPPORTED(TouchGlass, "metadata.json", return TouchGlass::supported();)

}

#include "touchglass.moc"
