import QtQuick
import org.kde.kirigami as Kirigami

// 트레이 앱 아이콘: 파일 경로, 테마 아이콘, 픽셀 데이터 순서로 시도합니다.
Item {
    id: ic
    property var entry
    Image {
        id: file
        anchors.fill: parent; fillMode: Image.PreserveAspectFit; sourceSize: Qt.size(64, 64)
        source: ic.entry.iconPath && ic.entry.iconName ? "file://" + ic.entry.iconPath + "/" + ic.entry.iconName + ".png" : ""
        visible: status === Image.Ready
    }
    Kirigami.Icon {
        anchors.fill: parent
        visible: !file.visible && !ic.entry.pixels
        source: ic.entry.iconName || "application-x-executable"
        fallback: "application-x-executable"
    }
    Image {
        anchors.fill: parent; fillMode: Image.PreserveAspectFit; smooth: true; mipmap: true
        visible: !file.visible && !!ic.entry.pixels
        source: ic.entry.pixels ? ic.toBmp(ic.entry.pixels) : ""
    }
    // ARGB 픽셀을 투명도가 있는 32비트 BMP(V4 헤더) data URI로 바꿉니다.
    function toBmp(p) {
        const b = [], u32 = v => b.push(v & 255, (v >>> 8) & 255, (v >>> 16) & 255, (v >>> 24) & 255), u16 = v => b.push(v & 255, (v >>> 8) & 255)
        const size = p.w * p.h * 4
        b.push(66, 77); u32(122 + size); u32(0); u32(122)
        u32(108); u32(p.w); u32(p.h); u16(1); u16(32); u32(3); u32(size); u32(2835); u32(2835); u32(0); u32(0)
        u32(0x00ff0000); u32(0x0000ff00); u32(0x000000ff); u32(0xff000000); u32(0x73524742)
        for (let i = 0; i < 48; i++) b.push(0)
        for (let y = p.h - 1; y >= 0; y--) for (let x = 0; x < p.w; x++) {
            const o = (y * p.w + x) * 4
            b.push(p.data[o + 3], p.data[o + 2], p.data[o + 1], p.data[o])
        }
        const t = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", out = []
        for (let i = 0; i < b.length; i += 3) {
            const n = (b[i] << 16) | ((b[i + 1] || 0) << 8) | (b[i + 2] || 0)
            out.push(t[n >> 18], t[(n >> 12) & 63], i + 1 < b.length ? t[(n >> 6) & 63] : "=", i + 2 < b.length ? t[n & 63] : "=")
        }
        return "data:image/bmp;base64," + out.join("")
    }
}
