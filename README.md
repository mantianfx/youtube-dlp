# YouTube 点击下载

在 YouTube 播放器左上角加入一个红色下载按钮。点击时才会唤起本机下载桥，由 `yt-dlp` 下载并交给 `ffmpeg` 合并音视频，最终在 `~/Downloads` 生成可直接播放的 MP4。

适合个人保存少量视频后分享给朋友。下载桥不会常驻，也不会开放本地端口。

## 一键安装

适用于 **Apple Silicon Mac + macOS 12.0 或更高版本**。

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/mantianfx/youtube-dlp/main/install.sh)"
```

脚本会完成以下操作：

1. 检查 macOS 和 CPU 架构。
2. 如果未安装 Homebrew，则调用 Homebrew 官方安装脚本。
3. 安装 `yt-dlp` 和 `ffmpeg`。
4. 下载固定版本的正式发布包并校验 SHA-256。
5. 把下载桥安装到 `~/Applications`，并注册 `ytclick://`。
6. 把用户脚本复制到 `~/Downloads` 并打开安装页面。

安装后，在 Tampermonkey 中确认安装用户脚本即可。第一次点击下载按钮时，浏览器可能询问是否打开 **YouTube Click Download Bridge**，选择允许。

> `curl | bash` 会直接执行远程脚本。请先打开 [`install.sh`](https://github.com/mantianfx/youtube-dlp/blob/main/install.sh) 审阅；不放心时可使用下方手动安装。

## 手动安装

### 1. 安装依赖

先安装 Xcode Command Line Tools 和 Homebrew：

```bash
xcode-select --install
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

在仓库目录中安装本项目依赖：

```bash
brew bundle --file=Brewfile
```

等价命令：

```bash
brew install yt-dlp ffmpeg
```

当前验证版本：

| 依赖 | 验证版本 |
|---|---|
| macOS | 27.2.1；最低支持 12.0 |
| Homebrew | 7.0.20 |
| yt-dlp | 2026.12.6 |
| ffmpeg | 8.1.1 |

### 2. 安装下载桥

下载 [正式发布包](https://github.com/mantianfx/youtube-dlp/raw/main/release/YouTube-Click-Download-macOS-arm64-v1.0.1.zip)，解压后执行：

```bash
mkdir -p "$HOME/Applications"
ditto "YouTube Click Download Bridge.app" "$HOME/Applications/YouTube Click Download Bridge.app"
open -n -W "$HOME/Applications/YouTube Click Download Bridge.app"
```

App 会在大约 2 秒内自动退出，这一步同时完成 `ytclick://` 协议注册。

如果 macOS 拦截首次启动，在 Finder 中右键 App，选择“打开”。

### 3. 安装用户脚本

1. 在 Chrome、Edge 或 Firefox 中安装 Tampermonkey。
2. 打开 [`YouTube-Click-Download.user.js`](https://raw.githubusercontent.com/mantianfx/youtube-dlp/main/userscript/YouTube-Click-Download.user.js)。
3. 在 Tampermonkey 中确认安装。
4. 打开 YouTube 视频，鼠标移到播放器上，点击左上角红色按钮。

## 使用

- 点击后，下载桥才会启动。
- 视频和音频会合并为 MP4。
- 文件保存到 `~/Downloads`。
- 成功后 Finder 会自动定位到文件。
- 下载桥完成或失败后会自行退出。
- 失败日志：`~/Library/Logs/YouTubeClickDownload.log`。

## 重装系统后恢复

安装 Homebrew 后，一条命令即可：

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/mantianfx/youtube-dlp/main/install.sh)"
```

完成后只需在 Tampermonkey 中确认安装用户脚本。浏览器扩展本身无法由命令行安全地替你安装。

## 从源码构建正式版

需要 Xcode Command Line Tools；测试脚本还需要 Node.js 来检查用户脚本语法：

```bash
make test
make release
```

或直接执行：

```bash
./scripts/build-release.sh
```

构建脚本会固定 Swift 目标为 `arm64-apple-macos12.0`，避免生成最低系统版本过高的 App。输出位于：

```text
release/YouTube-Click-Download-macOS-arm64-v1.0.1.zip
release/SHA256SUMS
```

## 常见问题

### 提示“这个版本不能与此版本的 macOS 配合使用”

请使用 `v1.0.1` 或更高版本。旧构建曾错误地要求 macOS 28.0；正式构建脚本现已固定为 macOS 12.0。

### 浏览器能访问 YouTube，但下载失败

下载桥调用的是命令行版 `yt-dlp`，它必须同样能够访问 YouTube。请使用系统级 VPN/TUN、全局代理，或确认代理对命令行进程生效。详细原因见日志。

### 点击后没有反应

先确认 App 已安装到 `~/Applications` 并启动过一次。也可以在 Finder 中双击 App，让 macOS 重新注册 `ytclick://`。

### 下载文件在哪里

```text
~/Downloads
```

### 如何卸载

```bash
rm -rf "$HOME/Applications/YouTube Click Download Bridge.app"
rm -f "$HOME/Library/Logs/YouTubeClickDownload.log"
```

最后在 Tampermonkey 中删除“YouTube 点击下载”脚本。

## 项目结构

```text
bridge/                 macOS 下载桥源码与 Info.plist
userscript/             Tampermonkey 用户脚本
scripts/build-release.sh  构建、签名和打包正式版
scripts/test.sh         静态检查与发布包检查
install.sh              一键依赖安装和部署
Brewfile                Homebrew 依赖清单
release/                正式发布包与 SHA-256 校验
```

## 限制与说明

- 正式二进制目前仅支持 Apple Silicon（arm64）。
- 需要 macOS 12.0 或更高版本。
- App 使用本地 ad-hoc 签名，不是 Apple Developer ID 公证版本；首次启动可能需要右键“打开”。
- 不适合批量抓取。请小量、个人使用。
- “非原创”不代表自动获得再分发授权。请遵守 YouTube 服务条款和当地版权规定。
