import AppKit
import Foundation

private let bridgeToken = "7d3fab38e0ae4449b770ae7f73926899"

private final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        lock.lock()
        data.append(chunk)
        if data.count > 64_000 {
            data = data.suffix(64_000)
        }
        lock.unlock()
    }

    func text() -> String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}

private struct RunningJob {
    let process: Process
    let collector: OutputCollector
}

private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let fileManager = FileManager.default
    private var jobs: [UUID: RunningJob] = [:]
    private var receivedURL = false
    private var idleExitWorkItem: DispatchWorkItem?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if !receivedURL {
            scheduleIdleExit(after: 2.0)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            handleBridgeURL(url)
        }
    }

    private func handleBridgeURL(_ bridgeURL: URL) {
        receivedURL = true
        cancelIdleExit()

        guard bridgeURL.scheme?.lowercased() == "ytclick",
              bridgeURL.host?.lowercased() == "download",
              let components = URLComponents(url: bridgeURL, resolvingAgainstBaseURL: false) else {
            showFailure(title: "下载桥链接无效", detail: "没有收到有效的 ytclick:// 下载请求。")
            scheduleIdleExit(after: 1.5)
            return
        }

        var query: [String: String] = [:]
        for item in components.queryItems ?? [] {
            if query[item.name] == nil {
                query[item.name] = item.value
            }
        }

        guard query["key"] == bridgeToken else {
            showFailure(title: "下载桥校验失败", detail: "脚本与下载桥的校验信息不一致，请重新安装配套版本。")
            scheduleIdleExit(after: 1.5)
            return
        }

        guard let rawURL = query["url"],
              let videoURL = canonicalYouTubeURL(rawURL) else {
            showFailure(title: "链接不受支持", detail: "下载桥只接受 YouTube 单个视频或 Shorts 的链接。")
            scheduleIdleExit(after: 1.5)
            return
        }

        startDownload(videoURL)
    }

    private func canonicalYouTubeURL(_ rawValue: String) -> URL? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host?.lowercased() else {
            return nil
        }

        let isYouTube = host == "youtube.com" || host.hasSuffix(".youtube.com")
        let isShortURL = host == "youtu.be"
        guard isYouTube || isShortURL else { return nil }

        let pathParts = components.path.split(separator: "/").map(String.init)
        var videoID: String?

        if isShortURL {
            videoID = pathParts.first
        } else if components.path == "/watch" || components.path == "/watch/" {
            videoID = components.queryItems?.first(where: { $0.name == "v" })?.value
        } else if pathParts.count >= 2, pathParts[0] == "shorts" || pathParts[0] == "live" {
            videoID = pathParts[1]
        }

        guard let id = videoID,
              id.range(of: "^[A-Za-z0-9_-]{6,}$", options: .regularExpression) != nil else {
            return nil
        }

        return URL(string: "https://www.youtube.com/watch?v=\(id)")
    }

    private func findExecutable(_ candidates: [String]) -> URL? {
        for path in candidates where fileManager.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    private func startDownload(_ videoURL: URL) {
        guard let ytDLP = findExecutable([
            "/opt/homebrew/bin/yt-dlp",
            "/usr/local/bin/yt-dlp",
            (NSHomeDirectory() as NSString).appendingPathComponent(".local/bin/yt-dlp")
        ]) else {
            showFailure(title: "未找到 yt-dlp", detail: "请先安装 yt-dlp，或在终端运行：brew install yt-dlp ffmpeg")
            scheduleIdleExit(after: 1.5)
            return
        }

        let downloadsURL = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        do {
            try fileManager.createDirectory(at: downloadsURL, withIntermediateDirectories: true)
        } catch {
            showFailure(title: "无法访问下载文件夹", detail: error.localizedDescription)
            scheduleIdleExit(after: 1.5)
            return
        }

        let process = Process()
        let pipe = Pipe()
        let collector = OutputCollector()
        let jobID = UUID()

        process.executableURL = ytDLP
        process.currentDirectoryURL = downloadsURL
        process.standardOutput = pipe
        process.standardError = pipe

        var environment = ProcessInfo.processInfo.environment
        let searchPath = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ].joined(separator: ":")
        environment["PATH"] = searchPath + ":" + (environment["PATH"] ?? "")
        environment["PYTHONUNBUFFERED"] = "1"
        process.environment = environment

        process.arguments = [
            "--no-playlist",
            "--no-simulate",
            "--newline",
            "-f", "bv*[vcodec^=avc1]+ba[acodec^=mp4a]/b[ext=mp4]/bv*+ba/b",
            "--merge-output-format", "mp4",
            "--windows-filenames",
            "-P", downloadsURL.path,
            "-o", "%(title).180B [%(id)s].%(ext)s",
            "--print", "after_move:__YTC_FILE__:%(filepath)s",
            videoURL.absoluteString
        ]

        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            collector.append(chunk)
        }

        process.terminationHandler = { [weak self] finishedProcess in
            pipe.fileHandleForReading.readabilityHandler = nil
            let remainder = pipe.fileHandleForReading.readDataToEndOfFile()
            collector.append(remainder)

            DispatchQueue.main.async {
                guard let self else { return }
                self.jobs.removeValue(forKey: jobID)
                self.finishJob(status: finishedProcess.terminationStatus, output: collector.text(), downloadsURL: downloadsURL)
                if self.jobs.isEmpty {
                    self.scheduleIdleExit(after: 0.8)
                }
            }
        }

        jobs[jobID] = RunningJob(process: process, collector: collector)

        do {
            try process.run()
        } catch {
            jobs.removeValue(forKey: jobID)
            pipe.fileHandleForReading.readabilityHandler = nil
            showFailure(title: "启动下载失败", detail: error.localizedDescription)
            if jobs.isEmpty { scheduleIdleExit(after: 1.5) }
        }
    }

    private func finishJob(status: Int32, output: String, downloadsURL: URL) {
        appendLog(output)

        if status == 0 {
            if let finalPath = finalFilePath(from: output) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: finalPath)])
            } else {
                NSWorkspace.shared.open(downloadsURL)
            }
            return
        }

        let detail = errorLine(from: output)
        showFailure(title: "YouTube 下载失败", detail: detail.isEmpty ? "yt-dlp 返回错误，详情已写入日志。" : detail)
    }

    private func finalFilePath(from output: String) -> String? {
        for line in output.split(whereSeparator: \.isNewline).reversed() {
            let text = String(line)
            if let range = text.range(of: "__YTC_FILE__:") {
                let path = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !path.isEmpty, fileManager.fileExists(atPath: path) {
                    return path
                }
            }
        }
        return nil
    }

    private func errorLine(from output: String) -> String {
        let lines = output.split(whereSeparator: \.isNewline).map(String.init)
        return lines.reversed().first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? ""
    }

    private func appendLog(_ output: String) {
        guard !output.isEmpty,
              let data = output.data(using: .utf8) else { return }

        let logsDirectory = fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs", isDirectory: true)
        let logURL = logsDirectory.appendingPathComponent("YouTubeClickDownload.log")
        let stamp = ISO8601DateFormatter().string(from: Date())
        let entry = "\n===== \(stamp) =====\n" + String(decoding: data, as: UTF8.self) + "\n"

        do {
            try fileManager.createDirectory(at: logsDirectory, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: logURL.path) {
                let handle = try FileHandle(forWritingTo: logURL)
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(entry.utf8))
                try handle.close()
            } else {
                try Data(entry.utf8).write(to: logURL, options: .atomic)
            }
        } catch {
            NSLog("YouTube Click Download bridge log error: %@", error.localizedDescription)
        }
    }

    private func showFailure(title: String, detail: String) {
        appendLog("ERROR: \(title)\n\(detail)")
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = title
        alert.informativeText = String(detail.prefix(2_000))
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    private func cancelIdleExit() {
        idleExitWorkItem?.cancel()
        idleExitWorkItem = nil
    }

    private func scheduleIdleExit(after delay: TimeInterval) {
        cancelIdleExit()
        guard jobs.isEmpty else { return }
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, self.jobs.isEmpty else { return }
            NSApp.terminate(nil)
        }
        idleExitWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }
}

private let application = NSApplication.shared
private let delegate = AppDelegate()
application.delegate = delegate
application.run()
