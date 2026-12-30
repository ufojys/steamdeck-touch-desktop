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
#include <epoxy/gl.h>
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

TouchGlass::TouchGlass()
{
    m_glass = ShaderManager::instance()->loadShaderFromCode(s_screenVert, glassFrag);
    m_gauss = ShaderManager::instance()->loadShaderFromCode(s_fullVert, gaussFrag);
    m_app = ShaderManager::instance()->loadShaderFromCode(appVert, appFrag);
    m_morph = ShaderManager::instance()->loadShaderFromCode(appVert, morphFrag);
    m_probe = ShaderManager::instance()->loadShaderFromCode(probeVert, probeFrag);
    if (!m_glass || !m_gauss || !m_app || !m_morph || !m_probe) {
        qWarning("touchglass: 셰이더를 만들지 못함");
        m_glass.reset();
        return;
    }
    if (QFile mark(runningMark()); !isRunningKWin(markOwner()) && mark.open(QIODevice::WriteOnly)) {
        mark.write(QByteArray::number(QCoreApplication::applicationPid()));
    }
    m_collect.setInterval(12);
    connect(&m_collect, &QTimer::timeout, this, &TouchGlass::collect);
    m_clock.start();
    m_since.start();
    const auto use = [this](EffectWindow *w) {
        // 패널, 시작 메뉴, 팝업을 여는 동안에는 쓰던 앱이 앞에 있는 것으로 봄
        if (w && !w->isDeleted() && w->window() && !w->isPopupWindow() && (w->isNormalWindow() || w->isDialog() || w->isUtility()) && layerScope(w).isEmpty() && !w->window()->resourceClass().endsWith(QLatin1String("plasmashell"))) {
            m_front = w;
            effects->addRepaintFull();
        }
    };
    use(effects->activeWindow());
    connect(effects, &EffectsHandler::windowActivated, this, use);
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
    m_rows = Picture();
    m_cols = Picture();
    m_probe.reset();
    m_app.reset();
    m_morph.reset();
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
    m_appDim = num("AppDim", 1.0);
    m_seeFront = std::min(num("AppBars", 0.25), 1.0f);
    m_seeBack = std::min(num("AppBarsBehind", 0.1), 1.0f);
    m_apps = c.readEntry("Apps", true);
    m_solid = c.readEntry("AppExclude", QStringList()) + QStringList{QStringLiteral("mpv"), QStringLiteral("vlc"), QStringLiteral("haruna"), QStringLiteral("gamescope"), QStringLiteral("spectacle"), QStringLiteral("steam_app_"), QStringLiteral("moonlight"), QStringLiteral("retroarch"), QStringLiteral("kdenlive"), QStringLiteral("krita"), QStringLiteral("gimp"), QStringLiteral("gwenview"), QStringLiteral("obsproject"),
        // 창으로 띄운 게임: Wine과 에뮬레이터
        QStringLiteral(".exe"), QStringLiteral("minecraft"), QStringLiteral("dolphin-emu"), QStringLiteral("dolphinemu"), QStringLiteral("pcsx2"), QStringLiteral("ppsspp"), QStringLiteral("rpcs3"), QStringLiteral("cemu"), QStringLiteral("duckstation"), QStringLiteral("azahar"), QStringLiteral("ryujinx")};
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
    if (layerScope(w) == QLatin1String("touch-start-menu")) {
        // 메뉴는 닫히기 시작할 때 글자 입력을 내려놓으므로 그것으로 알 수 있음
        LayerSurfaceV1Interface *const layer = static_cast<LayerShellV1Window *>(w->window())->*layerSurface(LayerSurfaceTag());
        connect(layer, &LayerSurfaceV1Interface::acceptsFocusChanged, w, [this, w, layer]() {
            if (const auto it = m_panes.find(w); it != m_panes.end()) {
                it->second.goal = layer->acceptsFocus() ? 1 : 0;
                w->addRepaintFull();
            }
        });
    }
    connect(w, &EffectWindow::windowDamaged, this, [this](EffectWindow *w) {
        if (const auto it = m_panes.find(w); it != m_panes.end()) {
            it->second.dirty = true;
        }
    });
    connect(w, &EffectWindow::windowFrameGeometryChanged, this, [this, w](EffectWindow *, const RectF &old) {
        if (const auto it = m_panes.find(w); it != m_panes.end() && it->second.app && old.size() != w->frameGeometry().size()) {
            // 사이드바가 접히는 등 구획이 달라질 수 있음
            Pane &pane = it->second;
            if (!pane.hurry()) {
                pane.now = true;
                effects->makeOpenGLContextCurrent();
                pane.probe.reset(); // 바뀌기 전 모습을 읽던 것은 버림
            }
            pane.sized.start();
            pane.dirty = pane.stale = true;
        }
        update(w);
    });
    connect(w, &EffectWindow::windowMaximizedStateAboutToChange, this, &TouchGlass::keepBefore);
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
    if (const auto old = m_panes.find(w); old != m_panes.end() && old->second.app != app) {
        drop(w);
    }
    if (app) {
        Pane &pane = m_panes[w];
        if (!pane.app) {
            pane.app = true;
            redirect(w);
            setShader(w, m_app.get());
        }
        shapeApp(w, pane);
        return;
    }
    const Region shape = glassShape(w);
    const auto it = m_panes.find(w);
    const bool fresh = it == m_panes.end();
    if (shape.isEmpty()) {
        if (it != m_panes.end()) {
            drop(w);
        }
        return;
    }
    Pane &pane = m_panes[w];
    pane.shape = shape;
    if (fresh && layerScope(w) == QLatin1String("touch-start-menu")) {
        pane.menu = true;
        pane.seen = 0;
        w->addRepaintFull();
    }
    if (!pane.item) {
        pane.item = std::make_unique<BackgroundEffectItem>(w->windowItem());
        pane.item->setPixelsToExpandRepaintsBelowOpaqueRegions(s_margin);
    }
    pane.item->setEffectBoundingRect(RectF(shape.boundingRect().adjusted(-s_margin, -s_margin, s_margin, s_margin)));
}

TouchGlass::Probe::~Probe()
{
    if (fence) {
        glDeleteSync(fence);
    }
    if (buffer) {
        glDeleteBuffers(1, &buffer);
    }
}

bool TouchGlass::front(EffectWindow *w) const
{
    return m_front == w;
}

// 앱 창의 띠를 논리 픽셀 상자로 바꿈. 앞에 있는 것이 먼저
static std::vector<std::pair<RectF, TouchLayout::Pixel>> bars(const TouchLayout::Layout &l, const QSizeF &size)
{
    std::vector<std::pair<RectF, TouchLayout::Pixel>> out;
    const auto add = [&](double x, double y, double w, double h, const TouchLayout::Pixel &color) {
        const RectF r = RectF(x, y, w, h).intersected(RectF(0, 0, size.width(), size.height()));
        if (r.width() > 0 && r.height() > 0 && out.size() < 10) {
            out.push_back({r, color});
        }
    };
    const double below = l.top.empty() ? 0 : l.top.back().start + l.top.back().size;
    for (const auto &b : l.left) {
        add(b.start, l.leftTop, b.size, size.height() - l.leftTop, b.color);
    }
    for (const auto &b : l.top) {
        add(0, b.start, size.width(), b.size, b.color);
    }
    for (const auto &b : l.right) {
        add(size.width() - b.start - b.size, below, b.size, size.height() - below, b.color);
    }
    for (const auto &b : l.bottom) {
        add(0, size.height() - b.start - b.size, size.width(), b.size, b.color);
    }
    return out;
}

// 밝은 앱에서는 유리도 밝아야 검은 글자가 읽힘
static bool isLight(const TouchLayout::Layout &l)
{
    const TouchLayout::Pixel c = !l.top.empty() ? l.top.back().color : !l.left.empty() ? l.left.back().color : TouchLayout::Pixel{};
    return c[0] * 0.299 + c[1] * 0.587 + c[2] * 0.114 > 128;
}
static const QVector4D s_lightTone(0.38, 0.6, 0, 0);

Region TouchGlass::appShape(EffectWindow *w, const Pane &pane)
{
    Region shape;
    if (pane.settled) {
        for (const auto &[r, color] : bars(pane.layout, w->frameGeometry().size())) {
            shape += r.toAlignedRect();
        }
    }
    return shape;
}

// 그리는 도중에는 화면 구성을 바꿀 수 없으므로 다 그린 뒤에 맞춤
void TouchGlass::shapeLater(EffectWindow *w)
{
    QTimer::singleShot(0, this, [this, target = QPointer<EffectWindow>(w)]() {
        if (!target || target->isDeleted()) {
            return;
        }
        if (const auto it = m_panes.find(target); it != m_panes.end() && it->second.app) {
            it->second.shape = Region(); // 아래에서 새로 정하게 함
            shapeApp(target, it->second);
            target->addRepaintFull();
        }
    });
}

void TouchGlass::shapeApp(EffectWindow *w, Pane &pane)
{
    const Region shape = appShape(w, pane);
    if (shape == pane.shape && shape.isEmpty() == !pane.item) {
        return;
    }
    pane.shape = shape;
    if (shape.isEmpty()) {
        pane.item.reset();
    } else {
        if (!pane.item) {
            pane.item = std::make_unique<BackgroundEffectItem>(w->windowItem());
            pane.item->setPixelsToExpandRepaintsBelowOpaqueRegions(s_margin);
        }
        pane.item->setEffectBoundingRect(RectF(shape.boundingRect().adjusted(-s_margin, -s_margin, s_margin, s_margin)));
    }
    w->addRepaintFull();
}

// 창의 가로줄과 세로줄 몇 개를 그래픽 카드에서 읽어 오기 시작함 (기다리지 않음)
void TouchGlass::look(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, Pane &pane, WindowPaintData &data)
{
    const int wait = !pane.settled ? 60 : pane.hurry() ? 30 : 400;
    if (!pane.dirty || pane.probe || effects->activeFullScreenEffect()) {
        return;
    }
    if (!pane.now && pane.looked.isValid() && pane.looked.elapsed() < wait) {
        const int rest = wait - int(pane.looked.elapsed()) + 5;
        const qint64 now = m_since.elapsed();
        if (pane.due <= now || pane.due > now + rest + 5) { // 더 늦게 보려던 것이 있어도 앞당김
            pane.due = now + rest;
            QTimer::singleShot(rest, this, [this, target = QPointer<EffectWindow>(w)]() {
                if (!target) {
                    return;
                }
                if (const auto it = m_panes.find(target); it != m_panes.end() && it->second.dirty) {
                    target->addRepaintFull();
                }
            });
        }
        return;
    }
    const float scale = viewport.scale();
    const int width = std::lround(w->width() * scale), height = std::lround(w->height() * scale);
    constexpr int lines = TouchLayout::s_lines;
    if (width < 200 || height < 120 || width > 8192 || height > 8192 || !m_rows.make(GL_RGBA8, QSize(width, lines), 1) || !m_cols.make(GL_RGBA8, QSize(lines, height), 1)) {
        pane.dirty = pane.now = false;
        if (pane.stale) { // 아주 작아진 창은 전부 불투명하게
            pane.stale = false;
            pane.layout = {};
            shapeLater(w);
        }
        return;
    }
    pane.dirty = false;
    pane.looked.start();
    auto probe = std::make_unique<Probe>();
    probe->width = width;
    probe->height = height;
    probe->scale = scale;
    glGenBuffers(1, &probe->buffer);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, probe->buffer);
    glBufferData(GL_PIXEL_PACK_BUFFER, GLsizeiptr(width + height) * lines * 4, nullptr, GL_STREAM_READ);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    {
        ShaderBinder binder(m_probe.get());
        m_probe->setUniform("frame", QVector2D(width, height));
    }
    const bool fading = pane.faded.isValid();
    if (fading) {
        gather(w, pane.whole, 1); // 겹쳐 있는 이전 모습은 빼고 봄
    } else {
        setShader(w, m_probe.get());
    }
    qintptr offset = 0;
    for (Picture *picture : {&m_rows, &m_cols}) {
        EglContext::currentContext()->pushFramebuffer(picture->fbo.get());
        glClearColor(0, 0, 0, 0);
        glClear(GL_COLOR_BUFFER_BIT);
        WindowPaintData flat = data;
        flat.setOpacity(1);
        if (fading) {
            show(renderTarget, viewport, w, pane, m_probe.get(), Region::infinite(), flat);
        } else {
            OffscreenEffect::drawWindow(renderTarget, viewport, w, PAINT_WINDOW_TRANSFORMED, Region::infinite(), flat);
        }
        const QSize size = picture->texture->size();
        glBindBuffer(GL_PIXEL_PACK_BUFFER, probe->buffer);
        glPixelStorei(GL_PACK_ALIGNMENT, 4);
        glReadPixels(0, 0, size.width(), size.height(), GL_RGBA, GL_UNSIGNED_BYTE, reinterpret_cast<void *>(offset));
        glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
        offset += qintptr(size.width()) * size.height() * 4;
        EglContext::currentContext()->popFramebuffer();
    }
    if (!fading) {
        setShader(w, m_app.get());
    }
    probe->fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
    pane.probe = std::move(probe);
    m_collect.start();
}

// 최대화 효과는 창의 이전 모습을 새 모습에 겹쳐 서서히 없앰. OffscreenEffect는 그 진행 정도를 넘겨주지 않아
// 이전 모습만 담긴 그림을 계속 쓰므로, 전환 동안에는 창을 직접 모아 그림. progress가 0이면 이전 모습만, 1이면 새 모습만
void TouchGlass::gather(EffectWindow *w, Shot &shot, double progress)
{
    const double scale = w->screen()->scale();
    const RectF area = snapToPixels(w->expandedGeometry(), scale);
    const RectF frame = snapToPixels(w->frameGeometry(), scale);
    shot.frame = frame.size() * scale;
    shot.margin = (frame.topLeft() - area.topLeft()) * scale;
    if (!shot.picture.make(GL_RGBA8, (area.size() * scale).toSize(), 1)) {
        return;
    }
    const RenderTarget target(shot.picture.fbo.get());
    const RenderViewport viewport(area, scale, target, QPoint());
    EglContext::currentContext()->pushFramebuffer(shot.picture.fbo.get());
    glClearColor(0, 0, 0, 0);
    glClear(GL_COLOR_BUFFER_BIT);
    WindowPaintData data;
    data.setOpacity(1);
    data.setCrossFadeProgress(progress);
    effects->drawWindow(target, viewport, w, PAINT_WINDOW_TRANSFORMED | PAINT_WINDOW_TRANSLUCENT, Region::infinite(), data);
    EglContext::currentContext()->popFramebuffer();
}

// 모아 둔 창을 그림 (OffscreenEffect가 그리는 것과 같은 자리와 방식)
void TouchGlass::show(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, const Pane &pane, GLShader *shader, const Region &deviceRegion, const WindowPaintData &data)
{
    GLTexture *const texture = pane.whole.picture.texture.get();
    if (!texture) {
        return;
    }
    const double scale = viewport.scale();
    const RectF area = snapToPixels(w->expandedGeometry(), scale), frame = snapToPixels(w->frameGeometry(), scale);
    const RectF r((area.x() - frame.x()) * scale, (area.y() - frame.y()) * scale, area.width() * scale, area.height() * scale);
    const QMatrix4x4 turn = texture->matrix(NormalizedCoordinates);
    const auto at = [&](double x, double y) {
        return GLVertex2D{QVector2D(std::round(r.x() + r.width() * x), std::round(r.y() + r.height() * y)), QVector2D(turn.map(QPointF(x, y)))};
    };
    GLVertexBuffer *vbo = GLVertexBuffer::streamingBuffer();
    vbo->reset();
    vbo->setVertices(QList<GLVertex2D>{at(0, 0), at(1, 1), at(0, 1), at(0, 0), at(1, 0), at(1, 1)});
    vbo->bindArrays();
    ShaderBinder binder(shader);
    QMatrix4x4 matrix = viewport.projectionMatrix();
    matrix.translate(std::round(w->x() * scale), std::round(w->y() * scale));
    shader->setUniform(GLShader::Mat4Uniform::ModelViewProjectionMatrix, matrix * data.toMatrix(scale));
    const float light = data.brightness() * data.opacity();
    shader->setUniform(GLShader::Vec4Uniform::ModulationConstant, QVector4D(light, light, light, data.opacity()));
    const bool clip = deviceRegion != Region::infinite();
    if (clip) {
        glEnable(GL_SCISSOR_TEST);
    }
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glActiveTexture(GL_TEXTURE0);
    texture->bind();
    vbo->draw(clip ? viewport.transform().map(deviceRegion, renderTarget.transformedSize()) : Region::infinite(), GL_TRIANGLES, 0, 6, clip);
    texture->unbind();
    glDisable(GL_BLEND);
    if (clip) {
        glDisable(GL_SCISSOR_TEST);
    }
    vbo->unbindArrays();
}

// 다 읽힌 줄로 창의 구획을 정함
void TouchGlass::collect()
{
    effects->makeOpenGLContextCurrent();
    bool more = false;
    for (auto &[w, pane] : m_panes) {
        if (pane.probe && !finish(w, pane, 0)) {
            more = true;
        }
    }
    if (!more) {
        m_collect.stop();
    }
}

// wait(나노초)만큼 기다려 봄. 그리는 도중이면 0보다 큼. 아직 읽히지 않았으면 false
bool TouchGlass::finish(EffectWindow *w, Pane &pane, GLuint64 wait)
{
    const GLenum state = pane.probe->fence ? glClientWaitSync(pane.probe->fence, GL_SYNC_FLUSH_COMMANDS_BIT, wait) : GL_WAIT_FAILED;
    if (state == GL_TIMEOUT_EXPIRED) {
        return false;
    }
    const std::unique_ptr<Probe> probe = std::move(pane.probe);
    if (state == GL_WAIT_FAILED || w->isDeleted() || !w->window()) {
        return true;
    }
    const size_t rows = size_t(probe->width) * TouchLayout::s_lines, all = rows + size_t(probe->height) * TouchLayout::s_lines;
    std::vector<TouchLayout::Pixel> pixels(all);
    glBindBuffer(GL_PIXEL_PACK_BUFFER, probe->buffer);
    const void *mapped = glMapBufferRange(GL_PIXEL_PACK_BUFFER, 0, all * 4, GL_MAP_READ_BIT);
    if (mapped) {
        memcpy(pixels.data(), mapped, all * 4);
        glUnmapBuffer(GL_PIXEL_PACK_BUFFER);
    }
    glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
    if (!mapped) {
        return true;
    }
    static const QStringList browsers{QStringLiteral("chrome"), QStringLiteral("chromium"), QStringLiteral("firefox"), QStringLiteral("falkon"), QStringLiteral("brave"), QStringLiteral("vivaldi"), QStringLiteral("opera"), QStringLiteral("microsoft-edge"), QStringLiteral("librewolf"), QStringLiteral("zen")};
    const QString name = w->window()->resourceClass();
    const bool browser = std::any_of(browsers.begin(), browsers.end(), [&name](const QString &s) {
        return name.contains(s, Qt::CaseInsensitive);
    });
    TouchLayout::Layout found;
    TouchLayout::Reader reader(pixels.data(), pixels.data() + rows, probe->width, probe->height, probe->scale);
    const bool sure = reader.read(w->decoration() ? w->contentsRect().top() : 0, browser, found);
    const TouchLayout::Layout raw = found;
    if (pane.settled && !browser && reader.keep(pane.layout, pane.raw, found)) {
        pane.dirty = true;
    }
    // 영상이나 스크롤 때문에 잠깐 달리 보이는 것은 무시하고, 두 번 이어서 같을 때만 바꿈
    const bool first = !pane.settled;
    const bool unchanged = pane.settled && TouchLayout::alike(found, pane.layout);
    // 크기가 막 바뀌었으면 확신하는 대로 바로 바꾸고, 끝내 확신하지 못하면 마지막으로 본 대로 함
    const bool hurry = pane.hurry();
    const bool apply = unchanged || first || (sure && (hurry || TouchLayout::alike(found, pane.guess))) || (pane.stale && !hurry);
    if (apply) {
        pane.layout = found; // 모양이 같아도 색은 바뀌었을 수 있음
        pane.settled = true;
        pane.stale = pane.stale && (probe->width != std::lround(w->width() * probe->scale) || probe->height != std::lround(w->height() * probe->scale));
        if (wait) {
            shapeLater(w);
        } else {
            shapeApp(w, pane);
            w->addRepaintFull();
        }
    } else if (sure || pane.stale) {
        pane.dirty = true;
        if (wait) {
            shapeLater(w);
        } else {
            w->addRepaintFull();
        }
    }
    pane.guess = found;
    pane.raw = raw;
    if (qEnvironmentVariableIsSet("TOUCHGLASS_DEBUG")) {
        QString text;
        for (const auto &[r, c] : bars(found, w->frameGeometry().size())) {
            text += QStringLiteral(" [%1,%2 %3x%4 #%5%6%7]").arg(r.x()).arg(r.y()).arg(r.width()).arg(r.height()).arg(c[0], 2, 16, QLatin1Char('0')).arg(c[1], 2, 16, QLatin1Char('0')).arg(c[2], 2, 16, QLatin1Char('0'));
        }
        qWarning().noquote() << "touchglass 구획" << name << w->frameGeometry().size() << (sure ? "본문 확실" : "본문 모름") << (unchanged ? "그대로" : apply ? "바꿈" : "보류") << text;
    }
    return true;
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
    m_painting = true;
    m_view = data.view;
    const qint64 passed = m_clock.restart();
    const float step = std::min<qint64>(passed, 40) / 180.0f * std::abs(m_seeFront - m_seeBack);
    for (auto &[w, pane] : m_panes) {
        if (pane.app) {
            const float goal = !pane.settled ? 0 : front(w) ? m_seeFront : m_seeBack;
            pane.level = pane.level < goal ? std::min(pane.level + std::max(step, 0.002f), goal) : std::max(pane.level - std::max(step, 0.002f), goal);
        }
    }
    for (auto &[w, pane] : m_panes) {
        if (pane.menu && pane.seen != pane.goal) {
            // 메뉴 화면의 SoftValue.qml과 같은 스프링
            const float rate = 2 * M_PI / (pane.goal > 0 ? 0.34 : 0.24), dt = std::min<qint64>(passed, 34) / 1000.0f;
            const float x = pane.seen - pane.goal, c = pane.speed + rate * x, e = std::exp(-rate * dt);
            pane.seen = pane.goal + (x + c * dt) * e;
            pane.speed = (pane.speed - rate * c * dt) * e;
            if (effects->animationTimeFactor() <= 0 || (std::abs(pane.seen - pane.goal) < 0.004f && std::abs(pane.speed) < 0.1f)) {
                pane.seen = pane.goal;
                pane.speed = 0;
            }
        }
    }
    effects->prePaintScreen(data);
}

void TouchGlass::postPaintScreen()
{
    m_painting = false;
    for (auto &[w, pane] : m_panes) {
        if (pane.app && pane.settled && !pane.shape.isEmpty() && !w->isDeleted() && pane.level != (front(w) ? m_seeFront : m_seeBack)) {
            w->addRepaintFull();
        }
    }
    for (auto &[w, pane] : m_panes) {
        if (pane.menu && !w->isDeleted() && pane.seen != pane.goal) {
            w->addRepaintFull();
        }
    }
    effects->postPaintScreen();
}

void TouchGlass::prePaintWindow(RenderView *view, EffectWindow *w, WindowPrePaintData &data)
{
    effects->prePaintWindow(view, w, data);
    if (const auto it = m_panes.find(w); it != m_panes.end() && (!it->second.app || (it->second.level > 0 && !it->second.shape.isEmpty()))) {
        data.setTranslucent(); // 뒤의 창도 그리게 함
    }
}

void TouchGlass::drawWindow(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, int mask, const Region &deviceRegion, WindowPaintData &data)
{
    if (!m_painting) { // 최대화 효과 등이 창의 모습을 찍는 중. 뒤에 아무것도 없으므로 유리 없이
        effects->drawWindow(renderTarget, viewport, w, mask, deviceRegion, data);
        return;
    }
    const auto it = m_panes.find(w);
    if (it != m_panes.end()) {
        Pane &pane = it->second;
        // 첫 장면은 진행 정도가 0이어도 이미 크기가 바뀌어 있음
        if (pane.app && (data.crossFadeProgress() > 0 || (pane.before.picture.texture && (data.xScale() != 1 || data.yScale() != 1)))) {
            if (!pane.faded.isValid()) {
                fadeEnd(w);
            }
            pane.faded.start();
        }
        if (pane.app) {
            look(renderTarget, viewport, w, pane, data);
            if (pane.now && pane.probe) {
                pane.now = false;
                if (!pane.shape.isEmpty() && finish(w, pane, 8000000) && !pane.stale) {
                    pane.shape = appShape(w, pane); // 이번 화면부터 새 구획으로
                }
            }
        }
        if (pane.app && pane.faded.isValid() && pane.before.picture.texture && !effects->activeFullScreenEffect()) {
            morph(renderTarget, viewport, w, pane, deviceRegion, data);
            return;
        }
        const bool plain = effects->activeFullScreenEffect() || (pane.app && pane.level <= 0); // 창 전체 보기 같은 화면에서는 유리를 그리지 않으므로 앱 바탕도 원래대로
        if (!plain && !pane.shape.isEmpty()) {
            drawGlass(renderTarget, viewport, w, pane, deviceRegion, data, pane.shape, w->frameGeometry().size());
        }
        if (pane.app) {
            setBoxes(m_app.get(), pane, w->frameGeometry().size(), viewport.scale(), plain);
        }
        if (pane.app && pane.faded.isValid()) {
            gather(w, pane.whole, data.crossFadeProgress()); // 0이어도 이전 모습이 이미 치워졌으면 새 모습이 그려짐
            show(renderTarget, viewport, w, pane, m_app.get(), deviceRegion, data);
            return;
        }
    }
    OffscreenEffect::drawWindow(renderTarget, viewport, w, mask, deviceRegion, data);
}

// 비치게 할 띠를 셰이더에 넣음
void TouchGlass::setBoxes(GLShader *shader, const Pane &pane, const QSizeF &size, double scale, bool plain)
{
    const auto boxes = plain || !pane.settled ? decltype(bars(pane.layout, {})){} : bars(pane.layout, size);
    float box[40], tint[40];
    int n = 0;
    for (const auto &[r, color] : boxes) {
        const float edges[4] = {float(std::round(r.left() * scale)), float(std::round(r.top() * scale)), float(std::round(r.right() * scale)), float(std::round(r.bottom() * scale))};
        std::copy_n(edges, 4, box + n * 4);
        for (int k = 0; k < 4; ++k) {
            tint[n * 4 + k] = color[k] / 255.0f;
        }
        ++n;
    }
    ShaderBinder binder(shader);
    // 뒤가 검정일 때와 하양일 때의 차이가 설정한 값이 되게 함 (어두운 유리는 밝은 빛을 눌러서 덜 비침)
    shader->setUniform("see", std::min(pane.level / (isLight(pane.layout) ? 0.6f : 0.457f), 0.9f));
    shader->setUniform("count", n);
    if (n) {
        glUniform4fv(shader->uniformLocation("box"), n, box);
        glUniform4fv(shader->uniformLocation("tint"), n, tint);
    }
}

// 최대화하거나 되돌리기 바로 전 모습을 담아 둠
void TouchGlass::keepBefore(EffectWindow *w)
{
    const auto it = m_panes.find(w);
    if (it == m_panes.end() || !it->second.app || !it->second.settled || m_painting || w->isDeleted()) {
        return;
    }
    effects->makeOpenGLContextCurrent();
    gather(w, it->second.before, 1);
    QTimer::singleShot(800, this, [this, target = QPointer<EffectWindow>(w)]() {
        if (const auto it = target ? m_panes.find(target) : m_panes.end(); it != m_panes.end() && !it->second.faded.isValid()) {
            effects->makeOpenGLContextCurrent();
            it->second.before = {}; // 움직임을 꺼 두었으면 쓰지 않음
        }
    });
}

// 최대화하거나 되돌리는 동안의 창. 테두리만 움직이고 내용은 늘이지 않음
void TouchGlass::morph(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, Pane &pane, const Region &deviceRegion, const WindowPaintData &data)
{
    const double scale = viewport.scale();
    gather(w, pane.whole, 1);
    const Shot &now = pane.whole, &old = pane.before;
    if (!now.picture.texture) {
        return;
    }
    const QSizeF size(std::round(w->width() * data.xScale() * scale), std::round(w->height() * data.yScale() * scale));
    const QPointF place(std::round((w->x() + data.xTranslation()) * scale), std::round((w->y() + data.yTranslation()) * scale));
    const double wide = now.frame.width() - old.frame.width(), tall = now.frame.height() - old.frame.height();
    const double passed = std::max(std::abs(wide), std::abs(tall)) < 2 ? 1 : std::abs(wide) > std::abs(tall) ? (size.width() - old.frame.width()) / wide : (size.height() - old.frame.height()) / tall;

    WindowPaintData moved = data; // 크기는 직접 맞추고 자리만 옮김
    moved.setXScale(1);
    moved.setYScale(1);
    moved.setXTranslation(place.x() / scale - w->x());
    moved.setYTranslation(place.y() / scale - w->y());
    const bool plain = pane.level <= 0 || !pane.settled;
    if (!plain) {
        Region shape;
        for (const auto &[r, color] : bars(pane.layout, size / scale)) {
            shape += r.toAlignedRect();
        }
        if (!shape.isEmpty()) {
            drawGlass(renderTarget, viewport, w, pane, deviceRegion, moved, shape, size / scale);
        }
    }
    setBoxes(m_morph.get(), pane, size / scale, scale, plain);

    const auto about = [](const Shot &shot) {
        const QMatrix4x4 turn = shot.picture.texture->matrix(NormalizedCoordinates);
        const double y0 = turn.map(QPointF(0, 0)).y();
        return QVector4D(shot.picture.texture->width(), shot.picture.texture->height(), y0, turn.map(QPointF(0, 1)).y() - y0);
    };
    const auto frame = [](const Shot &shot) {
        return QVector4D(shot.frame.width(), shot.frame.height(), shot.margin.x(), shot.margin.y());
    };
    const double room = 64 * scale; // 그림자까지
    const auto at = [&](double x, double y) {
        return GLVertex2D{QVector2D(-room + (size.width() + room * 2) * x, -room + (size.height() + room * 2) * y), QVector2D(x, y)};
    };
    GLVertexBuffer *vbo = GLVertexBuffer::streamingBuffer();
    vbo->reset();
    vbo->setVertices(QList<GLVertex2D>{at(0, 0), at(1, 1), at(0, 1), at(0, 0), at(1, 0), at(1, 1)});
    vbo->bindArrays();
    ShaderBinder binder(m_morph.get());
    QMatrix4x4 matrix = viewport.projectionMatrix();
    matrix.translate(place.x(), place.y());
    m_morph->setUniform(GLShader::Mat4Uniform::ModelViewProjectionMatrix, matrix);
    const float light = data.brightness() * data.opacity(), t = std::clamp(passed / 0.8, 0.0, 1.0);
    m_morph->setUniform(GLShader::Vec4Uniform::ModulationConstant, QVector4D(light, light, light, data.opacity()));
    m_morph->setUniform("sampler", 0);
    m_morph->setUniform("before", 1);
    m_morph->setUniform("size", QVector2D(size.width(), size.height()));
    const auto &bands = pane.layout;
    const auto reach = [scale](const std::vector<TouchLayout::Band> &v) {
        return v.empty() ? 0.0 : std::round((v.back().start + v.back().size) * scale);
    };
    const double title = w->decoration() ? std::round(w->contentsRect().top() * scale) : 0;
    const double least = std::min({size.width(), now.frame.width(), old.frame.width()});
    m_morph->setUniform("parts", QVector4D(title, std::max(title, reach(bands.top)), std::round(std::min(150 * scale, least / 3)), std::min(reach(bands.right), std::round(least / 2))));
    m_morph->setUniform("foot", float(reach(bands.bottom)));
    m_morph->setUniform("frameNew", frame(now));
    m_morph->setUniform("frameOld", frame(old));
    m_morph->setUniform("texNew", about(now));
    m_morph->setUniform("texOld", about(old));
    m_morph->setUniform("mixing", t * t * (3 - 2 * t));
    const bool clip = deviceRegion != Region::infinite();
    if (clip) {
        glEnable(GL_SCISSOR_TEST);
    }
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
    glActiveTexture(GL_TEXTURE1);
    old.picture.texture->bind();
    glActiveTexture(GL_TEXTURE0);
    now.picture.texture->bind();
    vbo->draw(clip ? viewport.transform().map(deviceRegion, renderTarget.transformedSize()) : Region::infinite(), GL_TRIANGLES, 0, 6, clip);
    now.picture.texture->unbind();
    glDisable(GL_BLEND);
    if (clip) {
        glDisable(GL_SCISSOR_TEST);
    }
    vbo->unbindArrays();
}

// 전환이 끝나고 조금 뒤에 평소대로 되돌림
void TouchGlass::fadeEnd(EffectWindow *w)
{
    QTimer::singleShot(400, this, [this, target = QPointer<EffectWindow>(w)]() {
        const auto it = target ? m_panes.find(target) : m_panes.end();
        if (it == m_panes.end() || !it->second.faded.isValid()) {
            return;
        }
        if (it->second.faded.elapsed() < 350) {
            fadeEnd(target);
            return;
        }
        effects->makeOpenGLContextCurrent();
        it->second.faded.invalidate();
        it->second.whole = {};
        it->second.before = {};
        if (it->second.app && !target->isDeleted()) {
            unredirect(target);
            redirect(target);
            setShader(target, m_app.get());
        }
        target->addRepaintFull();
    });
}

void TouchGlass::drawGlass(const RenderTarget &renderTarget, const RenderViewport &viewport, EffectWindow *w, Pane &pane, const Region &deviceRegion, const WindowPaintData &data, const Region &shape, const QSizeF &frame)
{
    const double scale = viewport.scale();
    const double opacity = data.opacity() * w->opacity() * pane.seen;
    if (opacity <= 0) {
        return;
    }
    // 창이 움직이거나 커지는 중이면 유리도 따라감
    const auto place = [&](const RectF &r) {
        return RectF(w->x() + data.xTranslation() + r.x() * data.xScale(), w->y() + data.yTranslation() + r.y() * data.yScale(), r.width() * data.xScale(), r.height() * data.yScale());
    };
    const RectF part = place(RectF(shape.boundingRect()));
    const RectF glass = pane.app ? place(RectF(QPointF(0, 0), frame)) : part; // 앱 창은 창 전체가 유리 한 장이고 그 일부만 보이는 셈
    const RectF view = viewport.renderRect();

    // 읽어 올 범위: 유리와 그 둘레. 칸에 맞춰 넓힌 뒤 화면 안으로 자름
    const auto down = [](double v, double origin) {
        return int(origin + std::floor((v - origin) / s_grid) * s_grid);
    };
    const auto up = [](double v, double origin) {
        return int(origin + std::ceil((v - origin) / s_grid) * s_grid);
    };
    const RectF want = part.adjusted(-s_margin, -s_margin, s_margin, s_margin).intersected(view);
    if (want.isEmpty() || part.intersected(view).isEmpty()) {
        return;
    }
    const QPoint a(down(want.left(), view.x()), down(want.top(), view.y()));
    const QPoint b(std::min(up(want.right(), view.x()), int(std::ceil(view.right()))), std::min(up(want.bottom(), view.y()), int(std::ceil(view.bottom()))));
    const Rect area(a.x(), a.y(), b.x() - a.x(), b.y() - a.y());
    const QSize size(std::lround(area.width() * scale), std::lround(area.height() * scale));

    // 실제로 다시 칠할 조각
    const Rect areaDevice = viewport.mapToDeviceCoordinatesAligned(area);
    QList<RectF> pieces;
    for (const Rect &r : shape.rects()) {
        const RectF piece = viewport.mapToDeviceCoordinates(place(RectF(r))).rounded();
        if (deviceRegion == Region::infinite()) {
            pieces.append(piece);
        } else {
            for (const Rect &clip : deviceRegion.rects()) {
                if (const RectF cut = piece.intersected(RectF(clip)); !cut.isEmpty()) {
                    pieces.append(cut);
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
        const bool light = pane.app && isLight(pane.layout);
        m_glass->setUniform("tone", light ? s_lightTone : QVector4D(m_tone.x(), m_tone.y(), m_tone.z(), m_tone.w() * grow));
        m_glass->setUniform("sparkle", light ? 0.0f : m_sparkle);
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
