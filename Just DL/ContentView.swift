import SwiftUI

struct ContentView: View {
    @StateObject private var manager = DownloadManager.shared

    @State private var urlText        = ""
    @State private var outputPath     = "~/Téléchargements/"
    @State private var selectedFormat: MediaFormat  = .mp4
    @State private var selectedVideoQ: VideoQuality = .best
    @State private var selectedAudioQ: AudioQuality = .q320
    @State private var urlError       = false
    @State private var showClearConfirm = false

    var body: some View {
        ZStack(alignment: .top) {
            Color(hex: "#161618").ignoresSafeArea()

            VStack(spacing: 0) {
                TitleBarView()
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        mainForm
                            .padding(.horizontal, 22)
                            .padding(.top, 22)

                        if !manager.items.isEmpty {
                            historySection
                                .padding(.horizontal, 22)
                                .padding(.top, 8)
                        }

                        Spacer(minLength: 30)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Form

    var mainForm: some View {
        VStack(alignment: .leading, spacing: 0) {

            if !manager.ytdlpFound {
                DepsWarningView()
                    .padding(.bottom, 16)
            }

            UpdateYtdlpView(manager: manager)
                .padding(.bottom, 16)

            // URL
            SectionLabel("Lien")
            TextField("", text: $urlText)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .foregroundColor(Color(hex: "#D0D0D8"))
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(Color(hex: "#26262C"))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(urlError ? Color(hex: "#E85050") : Color(hex: "#3A3A44"), lineWidth: 0.5)
                )
                .cornerRadius(8)
                .padding(.bottom, 18)
                .onChange(of: urlText) { _ in urlError = false }
                .onSubmit { startDownload() }   // ← Entrée pour télécharger

            // Format
            SectionLabel("Format")
            LazyVGrid(columns: Array(repeating: .init(.flexible()), count: 4), spacing: 7) {
                ForEach(MediaFormat.allCases) { fmt in
                    FormatCard(format: fmt, isSelected: selectedFormat == fmt)
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.15)) { selectedFormat = fmt }
                        }
                }
            }
            .padding(.bottom, 12)

            // Quality
            if selectedFormat.isAudio {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(AudioQuality.allCases) { q in
                            QualityPill(label: q.rawValue, isSelected: selectedAudioQ == q)
                                .onTapGesture { selectedAudioQ = q }
                        }
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(VideoQuality.allCases) { q in
                            QualityPill(label: q.rawValue, isSelected: selectedVideoQ == q)
                                .onTapGesture { selectedVideoQ = q }
                        }
                    }
                }
            }

            // Destination
            SectionLabel("Destination")
                .padding(.top, 18)

            HStack(spacing: 8) {
                TextField("~/Téléchargements/", text: $outputPath)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(Color(hex: "#6E6E78"))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(Color(hex: "#1C1C1F"))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2E"), lineWidth: 0.5))
                    .cornerRadius(8)

                Button(action: browsePath) {
                    Image(systemName: "folder")
                        .font(.system(size: 14))
                        .foregroundColor(Color(hex: "#6E6E78"))
                        .frame(width: 40, height: 40)
                        .background(Color(hex: "#1C1C1F"))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2E"), lineWidth: 0.5))
                        .cornerRadius(8)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 22)

            // Download button
            Button(action: startDownload) {
                HStack {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 14))
                    Text("Télécharger")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundColor(Color(hex: "#E8E8FF"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Color(hex: "#3A3AE8"))
                .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .padding(.bottom, 22)

            Divider().background(Color(hex: "#2A2A2E"))
        }
    }

    // MARK: - History

    var historySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                SectionLabel("Historique")
                Spacer()
                Button(action: { showClearConfirm = true }) {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                        Text("Effacer")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundColor(Color(hex: "#6E6E78"))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color(hex: "#1C1C1F"))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#2A2A2E"), lineWidth: 0.5))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .padding(.bottom, 8)
            }
            .padding(.top, 16)

            ForEach(manager.items) { item in
                HistoryItemView(item: item)
                    .padding(.bottom, 6)
            }
        }
        .confirmationDialog("Effacer l'historique ?", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("Effacer tout", role: .destructive) {
                withAnimation { manager.clearHistory() }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Cette action est irréversible.")
        }
    }

    // MARK: - Actions

    func startDownload() {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, URL(string: trimmed) != nil else {
            withAnimation { urlError = true }
            return
        }
        manager.startDownload(
            url: trimmed,
            format: selectedFormat,
            videoQuality: selectedVideoQ,
            audioQuality: selectedAudioQ,
            outputPath: outputPath
        )
        urlText = ""
    }

    func browsePath() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choisir"
        if panel.runModal() == .OK, let url = panel.url {
            outputPath = url.path
        }
    }
}

// MARK: - TitleBar

struct TitleBarView: View {
    var body: some View {
        HStack {
            Spacer()
            Text("Just DL")
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Color(hex: "#98989F"))
            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Color(hex: "#1C1C1F"))
        .overlay(
            Rectangle()
                .fill(Color(hex: "#2A2A2E"))
                .frame(height: 0.5),
            alignment: .bottom
        )
    }
}

// MARK: - Format Card

struct FormatCard: View {
    let format: MediaFormat
    let isSelected: Bool

    var accentColor: Color {
        switch format {
        case .mp4:  return Color(hex: "#4A8AE8")
        case .mp3:  return Color(hex: "#E8784A")
        case .wav:  return Color(hex: "#4AE8B4")
        case .webm: return Color(hex: "#B44AE8")
        }
    }
    var accentBg: Color {
        switch format {
        case .mp4:  return Color(hex: "#121C2A")
        case .mp3:  return Color(hex: "#2A1C12")
        case .wav:  return Color(hex: "#122A22")
        case .webm: return Color(hex: "#1E122A")
        }
    }
    var accentBorder: Color {
        switch format {
        case .mp4:  return Color(hex: "#1E3A5A")
        case .mp3:  return Color(hex: "#5A2E1E")
        case .wav:  return Color(hex: "#1E5A44")
        case .webm: return Color(hex: "#3A1E5A")
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: format.icon)
                .font(.system(size: 14))
                .foregroundColor(isSelected ? accentColor : Color(hex: "#4A4A52"))
            Text(format.rawValue)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(isSelected ? accentColor : Color(hex: "#4A4A52"))
            Text(format.subtitle)
                .font(.system(size: 10))
                .foregroundColor(isSelected ? accentColor.opacity(0.7) : Color(hex: "#3A3A40"))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(isSelected ? accentBg : Color(hex: "#1C1C1F"))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? accentBorder : Color(hex: "#2A2A2E"), lineWidth: 0.5)
        )
        .cornerRadius(8)
        .contentShape(Rectangle())
    }
}

// MARK: - Quality Pill

struct QualityPill: View {
    let label: String
    let isSelected: Bool

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(isSelected ? Color(hex: "#98D4A8") : Color(hex: "#4A4A52"))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(isSelected ? Color(hex: "#1A2820") : Color(hex: "#1C1C1F"))
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color(hex: "#2A4838") : Color(hex: "#2A2A2E"), lineWidth: 0.5)
            )
            .clipShape(Capsule())
            .contentShape(Capsule())
    }
}

// MARK: - Section Label

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(Color(hex: "#4A4A52"))
            .kerning(1.2)
            .padding(.bottom, 8)
    }
}

// MARK: - History Item

struct HistoryItemView: View {
    @ObservedObject var item: DownloadItem
    @StateObject private var manager = DownloadManager.shared

    var body: some View {
        HStack(spacing: 10) {
            statusIcon

            VStack(alignment: .leading, spacing: 2) {
                Button(action: { openURL(item.url) }) {
                    Text(item.shortURL)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(Color(hex: "#6E8AAA"))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .underline(true, color: Color(hex: "#6E8AAA").opacity(0.4))
                }
                .buttonStyle(.plain)

                Text(item.status.label)
                    .font(.system(size: 10))
                    .foregroundColor(statusColor)

                if case .downloading(let p, _, _) = item.status {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(hex: "#2A2A2E"))
                                .frame(height: 3)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(hex: "#4A4AE8"))
                                .frame(width: geo.size.width * p, height: 3)
                        }
                    }
                    .frame(height: 3)
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(item.format.rawValue)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(formatColor(item.format))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(formatBg(item.format))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(formatBorder(item.format), lineWidth: 0.5))
                .cornerRadius(4)

            Button(action: { manager.openFolder(item.outputPath) }) {
                Image(systemName: "folder")
                    .font(.system(size: 12))
                    .foregroundColor(item.status.isDone ? Color(hex: "#C4A052") : Color(hex: "#3A3A40"))
                    .frame(width: 28, height: 28)
                    .background(Color(hex: "#1C1C1F"))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#2A2A2E"), lineWidth: 0.5))
                    .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .disabled(!item.status.isDone)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(hex: "#1C1C1F"))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2E"), lineWidth: 0.5))
        .cornerRadius(8)
        .contextMenu {
            Button("Ouvrir le lien") { openURL(item.url) }
            Button("Ouvrir le dossier") { manager.openFolder(item.outputPath) }
            Divider()
            Button("Supprimer", role: .destructive) { manager.removeItem(item) }
        }
    }

    func openURL(_ urlStr: String) {
        if let url = URL(string: urlStr) { NSWorkspace.shared.open(url) }
    }

    func formatColor(_ fmt: MediaFormat) -> Color {
        switch fmt {
        case .mp4:  return Color(hex: "#4A8AE8")
        case .mp3:  return Color(hex: "#E8784A")
        case .wav:  return Color(hex: "#4AE8B4")
        case .webm: return Color(hex: "#B44AE8")
        }
    }
    func formatBg(_ fmt: MediaFormat) -> Color {
        switch fmt {
        case .mp4:  return Color(hex: "#121C2A")
        case .mp3:  return Color(hex: "#2A1C12")
        case .wav:  return Color(hex: "#122A22")
        case .webm: return Color(hex: "#1E122A")
        }
    }
    func formatBorder(_ fmt: MediaFormat) -> Color {
        switch fmt {
        case .mp4:  return Color(hex: "#1E3A5A")
        case .mp3:  return Color(hex: "#5A2E1E")
        case .wav:  return Color(hex: "#1E5A44")
        case .webm: return Color(hex: "#3A1E5A")
        }
    }

    var statusIcon: some View {
        ZStack {
            Circle().fill(iconBg).frame(width: 20, height: 20)
                .overlay(Circle().stroke(iconBorder, lineWidth: 0.5))
            Image(systemName: iconName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(iconColor)
        }
    }

    var iconName: String {
        switch item.status {
        case .done:       return "checkmark"
        case .failed:     return "xmark"
        case .converting: return "arrow.triangle.2.circlepath"
        default:          return "arrow.down"
        }
    }
    var iconBg: Color {
        switch item.status {
        case .done:   return Color(hex: "#1A2820")
        case .failed: return Color(hex: "#281A1A")
        default:      return Color(hex: "#1C1C2A")
        }
    }
    var iconBorder: Color {
        switch item.status {
        case .done:   return Color(hex: "#2A4838")
        case .failed: return Color(hex: "#4A2828")
        default:      return Color(hex: "#2A2A4A")
        }
    }
    var iconColor: Color {
        switch item.status {
        case .done:   return Color(hex: "#98D4A8")
        case .failed: return Color(hex: "#E85050")
        default:      return Color(hex: "#7878F0")
        }
    }
    var statusColor: Color {
        switch item.status {
        case .done:   return Color(hex: "#98D4A8")
        case .failed: return Color(hex: "#E85050")
        default:      return Color(hex: "#6E6E78")
        }
    }
}

// MARK: - Deps Warning

struct DepsWarningView: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundColor(Color(hex: "#E8A030"))
            VStack(alignment: .leading, spacing: 2) {
                Text("yt-dlp introuvable")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color(hex: "#E8A030"))
                Text("Installez-le via : brew install yt-dlp ffmpeg")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Color(hex: "#8A7040"))
            }
            Spacer()
        }
        .padding(12)
        .background(Color(hex: "#201A0A"))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#4A380A"), lineWidth: 0.5))
        .cornerRadius(8)
    }
}

// MARK: - Update yt-dlp

struct UpdateYtdlpView: View {
    @ObservedObject var manager: DownloadManager

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "arrow.triangle.2.circlepath.circle")
                .font(.system(size: 13))
                .foregroundColor(Color(hex: "#6E8AAA"))

            VStack(alignment: .leading, spacing: 2) {
                Text("yt-dlp \(manager.ytdlpVersion)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color(hex: "#D0D0D8"))
                if let msg = manager.updateMessage {
                    Text(msg)
                        .font(.system(size: 10))
                        .foregroundColor(Color(hex: "#6E6E78"))
                        .lineLimit(2)
                }
            }

            Spacer()

            Button(action: {
                manager.updateYtDlp { _, _ in }
            }) {
                HStack(spacing: 5) {
                    if manager.isUpdatingYtdlp {
                        ProgressView()
                            .scaleEffect(0.55)
                            .frame(width: 10, height: 10)
                    } else {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 11))
                    }
                    Text(manager.isUpdatingYtdlp ? "Mise à jour…" : "Mettre à jour")
                        .font(.system(size: 11, weight: .medium))
                }
                .foregroundColor(Color(hex: "#98989F"))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(hex: "#1C1C1F"))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#2A2A2E"), lineWidth: 0.5))
                .cornerRadius(6)
            }
            .buttonStyle(.plain)
            .disabled(manager.isUpdatingYtdlp)
        }
        .padding(12)
        .background(Color(hex: "#1C1C1F"))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2E"), lineWidth: 0.5))
        .cornerRadius(8)
    }
}

// MARK: - Color Extension

extension Color {
    init(hex: String) {
        let h = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: h).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8)  & 0xFF) / 255
        let b = Double(int         & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}
