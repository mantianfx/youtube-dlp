#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$ROOT/bridge/Info.plist")"
USER_SCRIPT_VERSION="$(sed -n 's|^// @version[[:space:]]*||p' "$ROOT/userscript/YouTube-Click-Download.user.js" | head -n 1)"
INSTALLER_VERSION="$(sed -n 's|^VERSION="\([^"]*\)"$|\1|p' "$ROOT/install.sh" | head -n 1)"

echo "==> 检查 shell 和 JavaScript 语法"
bash -n "$ROOT/install.sh"
bash -n "$ROOT/scripts/build-release.sh"
bash -n "$ROOT/scripts/test.sh"
node --check "$ROOT/userscript/YouTube-Click-Download.user.js"

echo "==> 检查版本和桥接令牌"
[[ "$VERSION" == "$USER_SCRIPT_VERSION" ]] || {
  echo "版本不一致：Info.plist=$VERSION userscript=$USER_SCRIPT_VERSION" >&2
  exit 1
}
[[ "$VERSION" == "$INSTALLER_VERSION" ]] || {
  echo "版本不一致：Info.plist=$VERSION install.sh=$INSTALLER_VERSION" >&2
  exit 1
}

SWIFT_TOKEN="$(sed -n 's|^private let bridgeToken = "\([^"]*\)"$|\1|p' "$ROOT/bridge/main.swift")"
JS_TOKEN="$(sed -n 's|^  const BRIDGE_TOKEN = "\([^"]*\)";$|\1|p' "$ROOT/userscript/YouTube-Click-Download.user.js")"
[[ -n "$SWIFT_TOKEN" && "$SWIFT_TOKEN" == "$JS_TOKEN" ]] || {
  echo "桥接令牌不一致。" >&2
  exit 1
}

plutil -lint "$ROOT/bridge/Info.plist"

echo "==> 检查当前依赖"
for command_name in yt-dlp ffmpeg; do
  command -v "$command_name" >/dev/null || {
    echo "缺少依赖：$command_name（运行 brew bundle --file=Brewfile）" >&2
    exit 1
  }
done

ZIP_NAME="YouTube-Click-Download-macOS-arm64-v${VERSION}.zip"
ZIP_PATH="$ROOT/release/$ZIP_NAME"
if [[ -f "$ZIP_PATH" ]]; then
  echo "==> 检查正式发布包"
  (
    cd "$ROOT/release"
    shasum -a 256 -c SHA256SUMS
  )

  TEST_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/ytcd-test.XXXXXX")"
  cleanup() {
    rm -rf "$TEST_ROOT"
  }
  trap cleanup EXIT INT TERM
  ditto -x -k "$ZIP_PATH" "$TEST_ROOT"
  PACKAGE_ROOT="$TEST_ROOT/YouTube-Click-Download-v${VERSION}"
  APP_PATH="$PACKAGE_ROOT/YouTube Click Download Bridge.app"
  BINARY_PATH="$APP_PATH/Contents/MacOS/YouTubeClickDownloadBridge"

  [[ -f "$PACKAGE_ROOT/YouTube-Click-Download.user.js" ]] || {
    echo "发布包缺少用户脚本。" >&2
    exit 1
  }
  node --check "$PACKAGE_ROOT/YouTube-Click-Download.user.js"
  codesign --verify --deep --strict "$APP_PATH"

  MINOS="$(otool -l "$BINARY_PATH" | awk '
    /LC_BUILD_VERSION/ { in_build = 1; next }
    in_build && /minos/ { print $2; exit }
  ')"
  [[ "$MINOS" == "12.0" ]] || {
    echo "发布包 Mach-O minos=$MINOS，预期 12.0。" >&2
    exit 1
  }
else
  echo "提示：尚未生成正式发布包；运行 ./scripts/build-release.sh 后再测试。"
fi

echo
echo "全部检查通过。"
