#!/bin/bash
# 지금 스팀OS의 KWin에 맞춰 유리 효과를 다시 빌드. 시스템은 바꾸지 않고 컨테이너 안에서 빌드합니다 (약 500MB 다운로드).
if [ -f /run/.containerenv ]; then exec distrobox-host-exec bash "$(realpath "$0")" "$@"; fi
set -e
G=$(dirname "$(realpath "$0")"); W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; V=$(kwin_wayland --version | awk '{print $NF}')
mkdir "$W/kr" "$W/out"; cp /usr/share/pacman/keyrings/* "$W/kr/"
{ printf '[options]\nArchitecture = x86_64\nParallelDownloads = 10\nDisableSandbox\nSigLevel = Required DatabaseOptional\n'
  pacman-conf --repo-list | grep -E '^(jupiter|holo|core|extra)' | while read -r r; do printf '[%s]\nServer = https://steamdeck-packages.steamos.cloud/archlinux-mirror/$repo/os/$arch\n' "$r"; done; } > "$W/pac.conf"
cat > "$W/Containerfile" <<'C'
FROM docker.io/library/archlinux:latest
COPY kr/ /usr/share/pacman/keyrings/
COPY pac.conf /etc/pacman.conf
RUN pacman-key --init && pacman-key --populate && pacman -Syyuu --noconfirm --overwrite '*' base-devel cmake ninja extra-cmake-modules kwin kdecoration kcmutils ki18n kconfig kcoreaddons kwindowsystem kguiaddons kwidgetsaddons knotifications kglobalaccel kcrash kio kdeclarative kconfigwidgets libepoxy libdrm vulkan-headers wayland qt6-base qt6-declarative qt6-tools plasma-wayland-protocols && pacman -Scc --noconfirm
C
podman build -t glass-build -f "$W/Containerfile" "$W"
podman run --rm --network none -v "$G/src:/src:ro" -v "$W/out:/out" glass-build bash -c 'cmake -S /src -B /tmp/b -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr && ninja -C /tmp/b && DESTDIR=/out ninja -C /tmp/b install; pacman -Q kwin | cut -d" " -f2 > /out/kwin'
got=$(sed 's/-.*//' "$W/out/kwin"); [ "$got" = "$V" ] || { echo "저장소의 KWin($got)이 이 스팀덱($V)과 달라 설치하지 않았습니다."; exit 1; }
mkdir -p "$G/plugins/kwin/effects/plugins"; cp --remove-destination "$(find "$W/out" -name touchglass.so)" "$G/plugins/kwin/effects/plugins/"; echo "$V" > "$G/kwin-version"
echo "빌드했습니다. install.sh를 실행한 뒤 유리 효과를 다시 켜 주세요."
