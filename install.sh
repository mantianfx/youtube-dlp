#!/bin/bash
set -euo pipefail

REPO="mantianfx/youtube-dlp"
VERSION="1.0.1"
RELEASE_NAME="YouTube-Click-Download-macOS-arm64-v${VERSION}.zip"
RELEASE_ROOT="YouTube-Click-Download-v${VERSION}"
APP_NAME="YouTube Click Download Bridge.app"
USER_SCRIPT_NAME="YouTube-Click-Download.user.js"
BASE_URL="${YCD_BASE_URL:-https://raw.githubusercontent.com/${REPO}/main/release}"

die() {
  printf '\n错误：%s\n' "$*" >&2
  exit 1
}

info() {
  printf '\n==> %s\n' "$*"
}

[[ "$(uname -s)" == "Darwin" ]] || die "此安装脚本只支持 macOS。"
[[ "$(uname -m)" == "arm64" ]] || die "正式版目前仅支持 Apple Silicon（arm64）。"

MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[[ "$MACOS_MAJOR" -ge 12 ]] || die "需要 macOS 12.0 或更高版本，当前为 $(sw_vers -productVersion)。"

load_homebrew() {
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
  elif command -v brew >/dev/null 2>&1; then
    eval "$(brew shellenv)"
  else
    return 1
  fi
}

if ! load_homebrew; then
  info "未找到 Homebrew，正在调用 Homebrew 官方安装脚本"
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  load_homebrew || die "Homebrew 安装后仍未找到 brew 命令。"
fi

info "安装依赖：yt-dlp、ffmpeg"
brew install yt-dlp ffmpeg

info "下载正式版 v${VERSION}"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/youtube-click-download.XXXXXX")"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT INT TERM

curl -fL --retry 3 --silent --show-error \
  -o "$WORK_DIR/$RELEASE_NAME" \
  "$BASE_URL/$RELEASE_NAME"
curl -fL --retry 3 --silent --show-error \
  -o "$WORK_DIR/SHA256SUMS" \
  "$BASE_URL/SHA256SUMS"

info "校验下载文件"
(
  cd "$WORK_DIR"
  shasum -a 256 -c SHA256SUMS
)

mkdir -p "$WORK_DIR/unpacked"
ditto -x -k "$WORK_DIR/$RELEASE_NAME" "$WORK_DIR/unpacked"

APP_SOURCE="$WORK_DIR/unpacked/$RELEASE_ROOT/$APP_NAME"
USER_SCRIPT_SOURCE="$WORK_DIR/unpacked/$RELEASE_ROOT/$USER_SCRIPT_NAME"
[[ -d "$APP_SOURCE" ]] || die "发布包中缺少下载桥 App。"
[[ -f "$USER_SCRIPT_SOURCE" ]] || die "发布包中缺少用户脚本。"

APPLICATIONS_DIR="$HOME/Applications"
APP_DESTINATION="$APPLICATIONS_DIR/$APP_NAME"
mkdir -p "$APPLICATIONS_DIR"
ditto "$APP_SOURCE" "$APP_DESTINATION"

# 发布包已通过固定 SHA-256 校验；移除隔离标记，避免自签名 App 被首次启动拦截。
xattr -dr com.apple.quarantine "$APP_DESTINATION" 2>/dev/null || true
codesign --verify --deep --strict "$APP_DESTINATION"

info "注册 ytclick:// 下载协议"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
if [[ -x "$LSREGISTER" ]]; then
  "$LSREGISTER" -f "$APP_DESTINATION" >/dev/null 2>&1 || true
fi
open -n -W "$APP_DESTINATION"

info "复制用户脚本到下载文件夹"
mkdir -p "$HOME/Downloads"
SCRIPT_DESTINATION="$HOME/Downloads/$USER_SCRIPT_NAME"
cp "$USER_SCRIPT_SOURCE" "$SCRIPT_DESTINATION"

printf '\n安装完成。\n\n'
printf '下载桥：%s\n' "$APP_DESTINATION"
printf '用户脚本：%s\n' "$SCRIPT_DESTINATION"
printf '\n接下来请：\n'
printf '1. 在浏览器中安装 Tampermonkey。\n'
printf '2. 确认安装刚刚打开的 YouTube 点击下载用户脚本。\n'
printf '3. 打开 YouTube，鼠标移到播放器上，点击左上角红色按钮。\n'
printf '4. 第一次点击时允许浏览器打开 YouTube Click Download Bridge。\n'
printf '\n文件会保存到：~/Downloads\n'
printf '失败日志：~/Library/Logs/YouTubeClickDownload.log\n'

open "https://raw.githubusercontent.com/${REPO}/main/userscript/${USER_SCRIPT_NAME}" >/dev/null 2>&1 || open "$SCRIPT_DESTINATION" >/dev/null 2>&1 || true
