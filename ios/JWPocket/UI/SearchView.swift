import AVFoundation
import Speech
import SwiftUI

/// Searches the whole library by title and description; voice search with the mic button.
struct SearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.pocket) private var c
    @State var query = ""
    @State var results: Load<[SearchHit]>? = nil
    @State var categories: Load<[Category]> = .loading
    @State var voice = VoiceSearch()
    @FocusState var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t("nav_search")).font(.pHeadline).foregroundStyle(c.textPrimary).padding(.leading, 20).padding(.top, 16).padding(.bottom, 12)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(c.textSecondary)
                TextField(t("search_placeholder"), text: $query)
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { focused = false }
                    .autocorrectionDisabled()
                    .foregroundStyle(c.textPrimary)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(c.textSecondary) }
                        .accessibilityLabel(t("common_clear_text"))
                } else if VoiceSearch.available {
                    Button { voice.start(language: AppLanguage.effective(app.settings.current.appLanguage), player: app.player) { query = $0 } } label: {
                        Image(systemName: voice.listening ? "waveform" : "mic.fill").foregroundStyle(voice.listening ? c.accent : c.textSecondary)
                            .symbolEffect(.variableColor.iterative, isActive: voice.listening)
                    }
                    .accessibilityLabel(t("voice_search"))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 14)
            .background(c.surfaceHigh, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.horizontal, 16)
            if voice.listening {
                Text(t("voice_search_prompt")).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.horizontal, 20).padding(.top, 8)
            }
            content
            Spacer(minLength: 0)
        }
        .toolbar(.hidden, for: .navigationBar)
        .background(c.background.ignoresSafeArea())
        .task(id: app.settings.current.languageCode) {
            for await s in app.library.rootCategories(app.settings.current.languageCode) { categories = s }
        }
        .task(id: query) {
            // A pause in typing before searching, like the Android app.
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count >= 2 else { results = nil; return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            results = .loading
            let hits = await app.library.search(app.settings.current.languageCode, q)
            guard !Task.isCancelled else { return }
            results = .ready(hits)
        }
    }

    @ViewBuilder private var content: some View {
        switch results {
        case nil:
            VStack(alignment: .leading, spacing: 8) {
                Text(t("search_browse_categories")).font(.pTitleMedium).foregroundStyle(c.textPrimary).padding(.vertical, 8)
                FlowLayout(spacing: 8) {
                    ForEach(categories.data ?? []) { cat in
                        Button { app.ui.paths[.search, default: []].append(.category(cat.key)) } label: {
                            Text(cat.name).font(.pLabelLarge).foregroundStyle(c.textPrimary)
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(c.outline, lineWidth: 1))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
            .padding(16)
        case .loading?:
            VStack(spacing: 12) {
                ProgressView().tint(c.accent)
                Text(t("search_searching")).foregroundStyle(c.textSecondary)
            }
            .frame(maxWidth: .infinity).padding(32)
        case .ready(let hits, _, _)?:
            if hits.isEmpty {
                EmptyState(icon: "magnifyingglass", title: t("search_no_results"), message: t("search_no_results_hint"))
            } else {
                let row = hits.map(\.video)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        Text(tp("search_result_count", hits.count)).font(.pBodySmall).foregroundStyle(c.textSecondary).padding(.horizontal, 16).padding(.vertical, 4)
                        ForEach(hits, id: \.video.id) { hit in
                            VideoListItem(video: hit.video, row: row,
                                          detail: [formatDuration(hit.video.duration), hit.section].filter { !$0.isEmpty }.joined(separator: " · "))
                        }
                    }
                    .padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.immediately)
            }
        case .failed(let message)?:
            EmptyState(icon: "magnifyingglass", title: t("search_failed"), message: message)
        }
    }
}

/// Lays chips out in lines, wrapping like text.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { y += line + spacing; x = 0; line = 0 }
            x += s.width + spacing
            line = max(line, s.height)
            widest = max(widest, x)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { y += line + spacing; x = bounds.minX; line = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            line = max(line, s.height)
        }
    }
}

/// Voice search with the iPhone's speech recognizer, in the app language. It listens until
/// a pause and hands over what it heard.
@MainActor
@Observable
final class VoiceSearch {
    private(set) var listening = false
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var silence: Task<Void, Never>?
    /// The player, to hand the sound setup back to when listening ends.
    @ObservationIgnored private weak var player: PlayerEngine?
    /// The microphone setup is on (only then is the playback setup brought back).
    @ObservationIgnored private var tookSession = false

    static var available: Bool { SFSpeechRecognizer() != nil }

    func start(language: String, player: PlayerEngine, onText: @escaping (String) -> Void) {
        if listening { stop(); return }
        self.player = player
        SFSpeechRecognizer.requestAuthorization { @Sendable status in
            guard status == .authorized else { return }
            AVAudioApplication.requestRecordPermission { @Sendable granted in
                guard granted else { return }
                Task { @MainActor in self.begin(language: language, onText: onText) }
            }
        }
    }

    private func begin(language: String, onText: @escaping (String) -> Void) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)) ?? SFSpeechRecognizer(), recognizer.isAvailable else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try? session.setActive(true)
        tookSession = true
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { @Sendable buffer, _ in request.append(buffer) }
        engine.prepare()
        guard (try? engine.start()) != nil else { input.removeTap(onBus: 0); stop(); return }
        self.engine = engine
        self.request = request
        listening = true
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true || error != nil
            Task { @MainActor in
                guard let self else { return }
                if let text, !text.isEmpty { onText(text); self.armSilence() }
                if final { self.stop() }
            }
        }
        armSilence()
    }

    /// Stops after 1.5 s without new words.
    private func armSilence() {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        silence?.cancel()
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        engine = nil; request = nil; task = nil
        listening = false
        // Back to playback without stopping what plays; the session is let go only when nothing does.
        if tookSession { tookSession = false; player?.restoreAudioSession() }
    }
}
