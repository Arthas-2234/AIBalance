#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AIBalance"
APP_BUNDLE="${ROOT_DIR}/${APP_NAME}.app"
ICNS_PATH="${ROOT_DIR}/Resources/AppIcon.icns"

echo "🔨 正在编译 ${APP_NAME} (Release)..."
cd "${ROOT_DIR}"
mkdir -p /tmp/aibalance-module-cache
export CLANG_MODULE_CACHE_PATH="/tmp/aibalance-module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="/tmp/aibalance-module-cache"
swift build -c release --disable-sandbox --scratch-path "${ROOT_DIR}/.build"

BIN_PATH="$(swift build -c release --disable-sandbox --scratch-path "${ROOT_DIR}/.build" --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "❌ 未找到编译产物：${BIN_PATH}"
    exit 1
fi

if [[ ! -f "${ICNS_PATH}" || "${1:-}" == "--regen-icon" ]]; then
    echo "🎨 正在生成高清应用图标 AppIcon.icns..."
    MASTER_PNG="/tmp/AIBalance_Master_1024.png"
    ICON_DIR="/tmp/AIBalance_Icons"
    rm -rf "${MASTER_PNG}" "${ICON_DIR}"
    mkdir -p "${ICON_DIR}"
    "${BIN_PATH}" --export-master-icon "${MASTER_PNG}"

    sips -z 16 16     "${MASTER_PNG}" --out "${ICON_DIR}/16.png" >/dev/null
    sips -z 32 32     "${MASTER_PNG}" --out "${ICON_DIR}/32.png" >/dev/null
    sips -z 64 64     "${MASTER_PNG}" --out "${ICON_DIR}/64.png" >/dev/null
    sips -z 128 128   "${MASTER_PNG}" --out "${ICON_DIR}/128.png" >/dev/null
    sips -z 256 256   "${MASTER_PNG}" --out "${ICON_DIR}/256.png" >/dev/null
    sips -z 512 512   "${MASTER_PNG}" --out "${ICON_DIR}/512.png" >/dev/null
    cp "${MASTER_PNG}" "${ICON_DIR}/1024.png"

    python3 - "${ICON_DIR}" "${ICNS_PATH}" <<'PY'
import pathlib, struct, sys
d = pathlib.Path(sys.argv[1])
out = pathlib.Path(sys.argv[2])
chunks = [
    (b"icp4", (d / "16.png").read_bytes()),
    (b"icp5", (d / "32.png").read_bytes()),
    (b"icp6", (d / "64.png").read_bytes()),
    (b"ic07", (d / "128.png").read_bytes()),
    (b"ic08", (d / "256.png").read_bytes()),
    (b"ic09", (d / "512.png").read_bytes()),
    (b"ic10", (d / "1024.png").read_bytes()),
]
body = b"".join(tag + struct.pack(">I", 8 + len(data)) + data for tag, data in chunks)
out.write_bytes(b"icns" + struct.pack(">I", 8 + len(body)) + body)
PY
    rm -rf "${MASTER_PNG}" "${ICON_DIR}"
fi

echo "📦 正在组装 ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
if [[ -f "${ICNS_PATH}" ]]; then
    cp "${ICNS_PATH}" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

echo "🔏 正在进行本地 Ad-Hoc 签名..."
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "✅ 打包完成：${APP_BUNDLE}"
echo "👉 双击 AIBalance.app 或执行 open \"${APP_BUNDLE}\" 即可在系统顶部状态栏启动。"
