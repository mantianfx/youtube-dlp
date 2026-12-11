#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="$(plutil -extract CFBundleShortVersionString raw "$ROOT/bridge/Info.plist")"
USER_SCRIPT_VERSION="$(sed -n 's|^// @version[[:space:]]*||p' "$ROOT/userscript/YouTube-Click-Download.user.js" | head -n 1)"
RELEASE_NAME="YouTube-Click-Download-macOS-arm64-v${VERSION}.zip"
RELEASE_ROOT="YouTube-Click-Download-v${VERSION}"
APP_NAME="YouTube Click Download Bridge.app"
EXECUTABLE_NAME="YouTubeClickDownloadBridge"

[[ "$(uname -s)" == "Darwin" ]] || {
  echo "错误：正式版只能在 macOS 上构建。" >&2
  exit 1
}
[[ "$(uname -m)" == "arm64" ]] || {
  echo "错误：正式版目标架构为 arm64，请在 Apple Silicon Mac 上构建。" >&2
  exit 1
}
[[ "$VERSION" == "$USER_SCRIPT_VERSION" ]] || {
  echo "错误：App 版本 $VERSION 与用户脚本版本 $USER_SCRIPT_VERSION 不一致。" >&2
  exit 1
}

BUILD_ROOT="$ROOT/build"
STAGE_ROOT="$BUILD_ROOT/$RELEASE_ROOT"
APP_PATH="$STAGE_ROOT/$APP_NAME"
BINARY_PATH="$APP_PATH/Contents/MacOS/$EXECUTABLE_NAME"
rm -rf "$BUILD_ROOT"
mkdir -p "$BUILD_ROOT/tmp" "$APP_PATH/Contents/MacOS" "$ROOT/release"

export TMPDIR="$BUILD_ROOT/tmp"
export CLANG_MODULE_CACHE_PATH="$BUILD_ROOT/tmp/clang"
export SWIFT_MODULE_CACHE_PATH="$BUILD_ROOT/tmp/swift"

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"

echo "==> 编译下载桥 $VERSION (arm64, macOS 12.0+)"
xcrun --sdk macosx swiftc \
  -sdk "$SDK_PATH" \
  -target arm64-apple-macos12.0 \
  -O \
  -o "$BINARY_PATH" \
  "$ROOT/bridge/main.swift"

cp "$ROOT/bridge/Info.plist" "$APP_PATH/Contents/Info.plist"
printf 'APPL????' > "$APP_PATH/Contents/PkgInfo"

echo "==> 签名并验证 App"
codesign --force --deep --sign - "$APP_PATH"
codesign --verify --deep --strict "$APP_PATH"

MINOS="$(otool -l "$BINARY_PATH" | awk '
  /LC_BUILD_VERSION/ { in_build = 1; next }
  in_build && /minos/ { print $2; exit }
')"
[[ "$MINOS" == "12.0" ]] || {
  echo "错误：Mach-O minos 为 $MINOS，预期 12.0。" >&2
  exit 1
}

cp "$ROOT/userscript/YouTube-Click-Download.user.js" "$STAGE_ROOT/"
cp "$ROOT/README.md" "$STAGE_ROOT/"
cp "$ROOT/CHANGELOG.md" "$STAGE_ROOT/"
cp "$ROOT/Brewfile" "$STAGE_ROOT/"

ZIP_PATH="$ROOT/release/$RELEASE_NAME"
rm -f "$ZIP_PATH" "$ROOT/release/SHA256SUMS"
(cd "$BUILD_ROOT" && /usr/bin/zip -qry -X "$ZIP_PATH" "$RELEASE_ROOT")

(
  cd "$ROOT/release"
  shasum -a 256 "$RELEASE_NAME" > SHA256SUMS
)

echo
echo "正式版已生成："
echo "  $ZIP_PATH"
echo "  $ROOT/release/SHA256SUMS"
echo "  Mach-O minos: $MINOS"
