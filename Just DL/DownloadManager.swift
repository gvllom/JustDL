import Foundation
import AppKit
import Combine
import os.log

private let logger = Logger(subsystem: "com.gvllom.justDL", category: "download")

// MARK: - Models

enum MediaFormat: String, CaseIterable, Identifiable {
    case mp4 = "MP4"
    case mp3 = "MP3"
    case wav = "WAV"
    case webm = "WEBM"

    var id: String { rawValue }
    var isAudio: Bool { self == .mp3 || self == .wav }

    var icon: String {
        switch self {
        case .mp4:  return "play.rectangle.fill"
        case .mp3:  return "music.note"
        case .wav:  return "waveform"
        case .webm: return "bolt.fill"
        }
    }

    var subtitle: String {
        switch self {
        case .mp4:  return "Vidéo"
        case .mp3:  return "Audio"
        case .wav:  return "Lossless"
        case .webm: return "Web"
        }
    }
}

enum VideoQuality: String, CaseIterable, Identifiable {
    case best  = "Meilleure"
    case q1080 = "1080p"
    case q720  = "720p"
    case q480  = "480p"
    case q360  = "360p"
    
    var id: String { rawValue }
    
    var ytdlpFormat: String {
        switch self {
        case .best:  return "bv*+ba/b"
        case .q1080: return "bv*[height<=1080]+ba/b[height<=1080]"
        case .q720:  return "bv*[height<=720]+ba/b[height<=720]"
        case .q480:  return "bv*[height<=480]+ba/b[height<=480]"
        case .q360:  return "bv*[height<=360]+ba/b[height<=360]"
        }
    }
}

enum AudioQuality: String, CaseIterable, Identifiable {
    case q320 = "320 kbps"
    case q256 = "256 kbps"
    case q192 = "192 kbps"
    case q128 = "128 kbps"

    var id: String { rawValue }

    var value: String {
        switch self {
        case .q320: return "320K"
        case .q256: return "256K"
        case .q192: return "192K"
        case .q128: return "128K"
        }
    }
}

enum DownloadStatus {
    case pending
    case downloading(progress: Double, speed: String, eta: String)
    case converting
    case done
    case failed(String)

    var label: String {
        switch self {
        case .pending:                          return "En attente"
        case .downloading(_, let s, let e):    return "Téléchargement… \(s) — ETA \(e)"
        case .converting:                       return "Conversion…"
        case .done:                             return "Terminé"
        case .failed(let msg):                  return "Erreur : \(msg)"
        }
    }

    var isDone: Bool {
        if case .done = self { return true }
        return false
    }
}

class DownloadItem: Identifiable, ObservableObject {
    let id = UUID()
    let url: String
    let format: MediaFormat
    let quality: String
    let outputPath: String
    let date: Date

    @Published var status: DownloadStatus = .pending
    @Published var progress: Double = 0

    init(url: String, format: MediaFormat, quality: String, outputPath: String) {
        self.url        = url
        self.format     = format
        self.quality    = quality
        self.outputPath = outputPath
        self.date       = Date()
    }

    var shortURL: String {
        url
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "www.", with: "")
    }
}

// MARK: - Download Manager

class DownloadManager: ObservableObject {
    static let shared = DownloadManager()

    @Published var items: [DownloadItem] = []
    @Published var ytdlpFound: Bool  = false
    @Published var ffmpegFound: Bool = false
    @Published var ytdlpVersion: String = "—"
    @Published var isUpdatingYtdlp: Bool = false
    @Published var updateMessage: String? = nil

    private var processes: [UUID: Process] = [:]
    private var outputBuffers: [UUID: String] = [:]

    private let ytdlpPath  = "/opt/homebrew/bin/yt-dlp"
    private let ffmpegPath = "/opt/homebrew/bin/ffmpeg"

    private var brewPath: String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
            .first { FileManager.default.fileExists(atPath: $0) }
    }

    init() { checkDependencies() }

    func checkDependencies() {
        ytdlpFound  = FileManager.default.fileExists(atPath: ytdlpPath)
        ffmpegFound = FileManager.default.fileExists(atPath: ffmpegPath)
        logger.info("yt-dlp found: \(self.ytdlpFound), ffmpeg found: \(self.ffmpegFound)")
        refreshYtdlpVersion()
    }

    // MARK: - Version

    func refreshYtdlpVersion() {
        guard ytdlpFound else {
            DispatchQueue.main.async { self.ytdlpVersion = "—" }
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: self.ytdlpPath)
            process.arguments = ["--version"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError  = Pipe()
            do {
                try process.run()
                process.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let version = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
                DispatchQueue.main.async { self.ytdlpVersion = version.isEmpty ? "?" : version }
            } catch {
                DispatchQueue.main.async { self.ytdlpVersion = "?" }
            }
        }
    }

    // MARK: - Update yt-dlp

    /// Met à jour yt-dlp via Homebrew (l'installe s'il est absent), supprime l'ancienne
    /// version conservée dans le cache Homebrew, puis rafraîchit l'état/la version affichée.
    func updateYtDlp(completion: @escaping (Bool, String) -> Void) {
        guard let brew = brewPath else {
            let msg = "Homebrew introuvable. Installez-le depuis brew.sh"
            logger.error("updateYtDlp: \(msg)")
            DispatchQueue.main.async {
                self.updateMessage = msg
                completion(false, msg)
            }
            return
        }

        let previousVersion = ytdlpVersion
        let wasInstalled     = ytdlpFound

        DispatchQueue.main.async {
            self.isUpdatingYtdlp = true
            self.updateMessage   = "Mise à jour en cours…"
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }

            // upgrade (ou install si absent), puis cleanup pour supprimer l'ancienne version du cache
            let cmd = wasInstalled
                ? "\(brew) upgrade yt-dlp; \(brew) cleanup yt-dlp"
                : "\(brew) install yt-dlp; \(brew) cleanup yt-dlp"

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-c", cmd]

            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env["HOMEBREW_NO_ENV_HINTS"] = "1"
            process.environment = env

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError  = pipe

            var output = ""
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
                output += s
                logger.info("brew update output: \(s)")
            }

            do {
                try process.run()
                process.waitUntilExit()
                pipe.fileHandleForReading.readabilityHandler = nil

                self.checkDependencies()

                DispatchQueue.main.async {
                    self.isUpdatingYtdlp = false
                    // laisse le temps à refreshYtdlpVersion() (async) de mettre à jour ytdlpVersion
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        let success = process.terminationStatus == 0 && self.ytdlpFound
                        let msg = success
                            ? "yt-dlp à jour : \(previousVersion) → \(self.ytdlpVersion)"
                            : "Échec de la mise à jour (code \(process.terminationStatus))"
                        self.updateMessage = msg
                        completion(success, msg)
                    }
                }
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                logger.error("updateYtDlp failed: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self.isUpdatingYtdlp = false
                    let msg = "Erreur : \(error.localizedDescription)"
                    self.updateMessage = msg
                    completion(false, msg)
                }
            }
        }
    }

    // MARK: - Environment

    private func configureEnvironment(for process: Process) {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["HOME"] = NSHomeDirectory()
        env["DENO_DIR"] = NSHomeDirectory() + "/.deno"
        process.environment = env
        logger.info("PATH configured: \(env["PATH"] ?? "nil")")
    }

    // MARK: - Start

    func startDownload(url: String,
                       format: MediaFormat,
                       videoQuality: VideoQuality,
                       audioQuality: AudioQuality,
                       outputPath: String) {
        let qualityLabel = format.isAudio ? audioQuality.value : videoQuality.rawValue
        let item = DownloadItem(url: url, format: format, quality: qualityLabel, outputPath: outputPath)
        DispatchQueue.main.async { self.items.insert(item, at: 0) }
        runYtDlp(item: item, videoQuality: videoQuality, audioQuality: audioQuality)
    }

    // MARK: - Run yt-dlp

    private func runYtDlp(item: DownloadItem, videoQuality: VideoQuality, audioQuality: AudioQuality) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ytdlpPath)

        let expandedPath   = (item.outputPath as NSString).expandingTildeInPath
        let outputTemplate = (expandedPath as NSString).appendingPathComponent("%(title)s.%(ext)s")

        var args: [String]

        if item.format.isAudio {
            args = [
                "-x",
                "--audio-format", item.format.rawValue.lowercased(),
                "--audio-quality", audioQuality.value,
                "--ffmpeg-location", ffmpegPath,
                "-o", outputTemplate,
                "--newline",
                item.url
            ]
        } else {
            args = [
                "-f", videoQuality.ytdlpFormat,
                "--merge-output-format", "mp4",
                "--ffmpeg-location", ffmpegPath,
                "-o", outputTemplate,
                "--newline",
                item.url
            ]
        }

        logger.info("Launching yt-dlp with args: \(args.joined(separator: " "))")

        process.arguments = args
        outputBuffers[item.id] = ""

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError  = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let line = String(data: data, encoding: .utf8) else { return }
            logger.debug("yt-dlp output: \(line)")
            self?.outputBuffers[item.id, default: ""] += line
            self?.parseProgress(line: line, item: item)
        }

        process.terminationHandler = { [weak self] proc in
            let fullOutput = self?.outputBuffers[item.id] ?? ""
            logger.error("yt-dlp terminated with code: \(proc.terminationStatus)\nFull output:\n\(fullOutput)")

            DispatchQueue.main.async {
                if proc.terminationStatus == 0 {
                    item.status   = .done
                    item.progress = 1.0
                } else {
                    // Extraire le message d'erreur pertinent
                    let lines = fullOutput.components(separatedBy: "\n")
                    let errorLine = lines.last(where: {
                        $0.contains("ERROR") || $0.contains("error") || $0.contains("WARNING")
                    }) ?? "Code \(proc.terminationStatus)"
                    item.status = .failed(errorLine)
                    logger.error("Error detail: \(errorLine)")
                }
                self?.processes.removeValue(forKey: item.id)
                self?.outputBuffers.removeValue(forKey: item.id)
                self?.objectWillChange.send()
            }
        }

        DispatchQueue.main.async {
            item.status = .downloading(progress: 0, speed: "—", eta: "—")
        }

        do {
            configureEnvironment(for: process)
            try process.run()
            processes[item.id] = process
            logger.info("yt-dlp process started with PID: \(process.processIdentifier)")
        } catch {
            logger.error("Failed to start yt-dlp: \(error.localizedDescription)")
            DispatchQueue.main.async {
                item.status = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: - Parse progress

    private func parseProgress(line: String, item: DownloadItem) {
        if line.contains("[download]") && line.contains("%") {
            let parts = line.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            var pct: Double = item.progress
            var speed = "—"
            var eta   = "—"

            for (i, part) in parts.enumerated() {
                if part.hasSuffix("%"), let val = Double(part.dropLast()) {
                    pct = val / 100.0
                }
                if part == "at",  i + 1 < parts.count { speed = parts[i + 1] }
                if part == "ETA", i + 1 < parts.count { eta   = parts[i + 1] }
            }

            DispatchQueue.main.async {
                item.status   = .downloading(progress: pct, speed: speed, eta: eta)
                item.progress = pct
                self.objectWillChange.send()
            }
        } else if line.contains("[Merger]") || line.contains("Merging") || line.contains("ffmpeg") {
            DispatchQueue.main.async {
                item.status   = .converting
                item.progress = 0.95
                self.objectWillChange.send()
            }
        }
    }

    // MARK: - Actions

    func openFolder(_ path: String) {
        let expanded = (path as NSString).expandingTildeInPath
        NSWorkspace.shared.open(URL(fileURLWithPath: expanded))
    }

    func removeItem(_ item: DownloadItem) {
        processes[item.id]?.terminate()
        processes.removeValue(forKey: item.id)
        outputBuffers.removeValue(forKey: item.id)
        DispatchQueue.main.async {
            self.items.removeAll { $0.id == item.id }
        }
    }

    func clearHistory() {
        for (_, proc) in processes { proc.terminate() }
        processes.removeAll()
        outputBuffers.removeAll()
        DispatchQueue.main.async { self.items.removeAll() }
    }
}
