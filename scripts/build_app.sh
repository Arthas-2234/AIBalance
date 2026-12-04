#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AIBalance"
APP_BUNDLE="${ROOT_DIR}/${APP_NAME}.app"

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

echo "📦 正在组装 ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

echo "🔏 正在进行本地 Ad-Hoc 签名..."
codesign --force --deep --sign - "${APP_BUNDLE}"

echo "✅ 打包完成：${APP_BUNDLE}"
echo "👉 双击 AIBalance.app 或执行 open \"${APP_BUNDLE}\" 即可在系统顶部状态栏启动。"
