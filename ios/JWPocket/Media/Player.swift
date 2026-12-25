import AVFoundation
import AVKit
import MediaPlayer
import Observation
import UIKit

/// What the app asks the player to play: which video, in which language, quality and subtitles.
struct PlayRequest: Hashable {
    var video: Video
    /// Library language the video was fetched in.
    var language: String
    /// nil = Auto.
    var quality: String?
    /// See Settings.subtitleLanguage.
    var subtitleChoice: String?
    /// Only the sound is heard: stream the smallest quality (saves data).
    var listening = false
    /// Another language picked in the player for this video only; nil = [language].
    var spoken: String?
}

/// The one view that shows the picture. It moves between the full player and the mini player,
/// so only one place shows the video at a time (as on Android), and picture-in-picture uses it.
final class PlayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// The player: AVPlayer with the app's own queue, so Up next, series order, autoplay, language
/// switches and quality changes behave exactly like the Android app's player service.
@MainActor
@Observable
final class PlayerEngine: NSObject {
    // MARK: State screens read

    private(set) var video: Video?
    private(set) var isPlaying = false
    private(set) var playWhenReady = false
    private(set) var buffering = false
    private(set) var ended = false
    private(set) var positionMs: Int64 = 0
    private(set) var durationMs: Int64 = 0
    private(set) var queue: [PlayRequest] = []
    private(set) var queueIndex = 0
    /// Quality actually playing ("720p").
    private(set) var quality: String?
    /// Language of the subtitles shown, or nil when off.
    private(set) var subtitleLanguage: String?
    private(set) var subtitleMissing = false
    private(set) var fromDownload = false
    private(set) var speed: Float = 1
    /// Sleep timer end (epoch ms), -1 for "end of this video", or nil.
    private(set) var sleepAt: Int64?
    private(set) var error: String?
    /// Brought back after a restart and not played yet.
    private(set) var idle = false
    private(set) var listenByHand = false
    private(set) var spokenLanguage: String?
    private(set) var spokenTitle: String?
    private(set) var spokenMissing: String?
    /// The subtitle line on screen now.
    private(set) var cue: String?
    private(set) var pipActive = false

    var active: Bool { video != nil }
    var progress: Double { durationMs > 0 ? min(max(Double(positionMs) / Double(durationMs), 0), 1) : 0 }
    var title: String? { spokenTitle ?? video?.title }
    var hasNext: Bool { queueIndex + 1 < queue.count }
    var hasPrevious: Bool { queueIndex > 0 || positionMs > 5_000 }
    var queueVideos: [Video] { queue.map(\.video) }
    var currentRequest: PlayRequest? { queue.indices.contains(queueIndex) ? queue[queueIndex] : nil }
    var subtitleChoice: String? { currentRequest?.subtitleChoice }
    var listening: Bool { (currentRequest?.listening ?? false) && !fromDownload }

    // MARK: Inner workings

    let player = AVPlayer()
    let playerView = PlayerUIView()
    @ObservationIgnored private var pip: AVPictureInPictureController?
    @ObservationIgnored private var cues: [Cue] = []
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []
    @ObservationIgnored private var itemObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var lastSaved: Int64 = 0
    @ObservationIgnored private var loadToken = 0
    @ObservationIgnored private var inBackground = false
    @ObservationIgnored private var restoringFromPip = false
    /// The item this engine loaded for [video]; ticks from an item still playing while the next
    /// one loads are ignored, so a position is never saved against the wrong video.
    @ObservationIgnored private var loadedItem: AVPlayerItem?
    /// Listen changed while paused: the next play loads the right quality first.
    @ObservationIgnored private var needsReload = false
    /// Whether it was playing when a call or another app interrupted the sound.
    @ObservationIgnored private var resumeAfterInterruption = false
    /// A book introduction playing before a chapter: (intro id, chapter id, where the chapter was).
    @ObservationIgnored private var resumeAfterIntro: (String, String, Int64)?
    @ObservationIgnored private var artworkFor: String?
    @ObservationIgnored weak var app: AppModel?

    private static let queueAhead = 10
    private static let audioQueueAhead = 60
    private static let closedKey = "jw_pocket_player.closed"
    static let endOfVideo: Int64 = -1

    override init() {
        super.init()
        player.automaticallyWaitsToMinimizeStalling = true
        player.allowsExternalPlayback = true
        playerView.backgroundColor = .black
        playerView.playerLayer.videoGravity = .resizeAspect
        playerView.playerLayer.player = player
        if AVPictureInPictureController.isPictureInPictureSupported() {
            pip = AVPictureInPictureController(playerLayer: playerView.playerLayer)
            pip?.delegate = self
        }
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        observations.append(player.observe(\.timeControlStatus, options: [.new]) { @Sendable [weak self] p, _ in
            let status = p.timeControlStatus
            Task { @MainActor in self?.statusChanged(status) }
        })
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted(_:)), name: AVAudioSession.interruptionNotification, object: nil)
        setupRemoteCommands()
    }

    // MARK: Commands

    /// Plays [video]; with autoplay on, the next parts of its series follow it, then the next
    /// videos of [row]. Starts where the person left off unless [fromStart], or at [startAt] when given
    /// (History: where it stopped that day).
    func play(_ video: Video, row: [Video] = [], fromStart: Bool = false, quality: String? = nil, startAt: Int64? = nil) {
        guard let app else { return }
        // What was asked for last plays: a chapter still waiting for its Bible doesn't replace it.
        pendingChapter?.cancel()
        pendingChapter = nil
        // The outgoing video's position first (also right when the same video starts again).
        saveProgress(force: true)
        UserDefaults.standard.set(false, forKey: Self.closedKey)
        let s = app.settings.current
        let list = s.autoplayNext ? upNext(video, row: row, pool: row) : [video]
        queue = list.map { request($0, quality: $0.id == video.id ? quality : nil) }
        let position = startAt ?? (fromStart ? 0 : app.progress.resumePositionMs(video.id))
        load(0, at: position, play: true)
        if s.autoplayNext { Task { await addSeriesParts(video, row: row, queued: list) } }
    }

    /// A Bible chapter from [startAt], with the chapters after it (in the chapter's own language) to
    /// follow. The Bible is loaded first, so it plays even when the screen that asked is gone by then.
    func playChapter(_ video: Video, startAt: Int64) {
        guard let app else { return }
        pendingChapter?.cancel()
        let language = ChapterRef.of(video)?.language
        pendingChapter = Task { [weak self] in
            var row = [video]
            if let language, let books = await app.bible.load(language) { row = books.flatMap { $0.chapters.map(\.video) } }
            guard !Task.isCancelled, let self else { return }
            // The chapter as the Bible has it now (its links can move), else as History kept it.
            self.play(row.first { $0.id == video.id } ?? video, row: row, startAt: startAt)
        }
    }

    @ObservationIgnored private var pendingChapter: Task<Void, Never>?

    /// After the app was closed: the last thing played waits in the mini player, paused where it
    /// was left (a finished Bible chapter gives the next one). Not after the person closed it.
    func restoreLastSession() async {
        guard let app, !UserDefaults.standard.bool(forKey: Self.closedKey), video == nil else { return }
        guard let last = app.progress.ordered.first else { return }
        var target: Video, position: Int64, row: [Video]
        if last.video.isBible {
            let language = app.settings.current.bibleLanguageCode
            guard await app.bible.load(language) != nil else { return }
            let all = app.bible.allChapters(language)
            guard let found = BibleProgress.next(app.progress.states, all, app.runs.state.currentHeard) else { return }
            target = found.0.video; position = found.1; row = all.map(\.video)
        } else {
            if last.finished { return }
            target = last.video; position = last.positionMs; row = [last.video]
        }
        guard video == nil else { return }
        let list = app.settings.current.autoplayNext ? upNext(target, row: row, pool: row) : [target]
        queue = list.map { request($0, quality: nil) }
        queueIndex = 0
        video = target
        positionMs = position
        durationMs = target.durationMs
        idle = true
        updateNowPlaying()
    }

    func togglePlay() {
        if idle { load(queueIndex, at: positionMs, play: true); return }
        if isPlaying || (playWhenReady && buffering) { pause() }
        else {
            if ended { seek(to: 0); ended = false }
            resume()
        }
    }

    func pause() {
        playWhenReady = false
        player.pause()
        saveProgress(force: true)
        updateNowPlaying()
    }

    func resume() {
        if idle || needsReload { load(queueIndex, at: positionMs, play: true); return }
        activateAudioSession()
        playWhenReady = true
        player.playImmediately(atRate: speed)
        updateNowPlaying()
    }

    func seek(to ms: Int64) {
        positionMs = max(0, ms)
        if idle { return }
        player.seek(to: CMTime(value: positionMs, timescale: 1000), toleranceBefore: .zero, toleranceAfter: CMTime(value: 1, timescale: 4))
        updateCue()
        updateNowPlaying()
    }

    func seekBy(_ delta: Int64) {
        let upper = durationMs > 0 ? durationMs : Int64.max
        seek(to: min(max(positionMs + delta, 0), upper))
    }

    func next() { if hasNext { load(queueIndex + 1, at: 0, play: true) } }

    func previous() {
        if positionMs > 5_000 || queueIndex == 0 { seek(to: 0) } else { load(queueIndex - 1, at: 0, play: true) }
    }

    func playQueueItem(_ index: Int) { if queue.indices.contains(index) { load(index, at: 0, play: true) } }

    func setSpeed(_ value: Float) {
        speed = value
        player.defaultRate = value
        if isPlaying { player.rate = value }
        updateNowPlaying()
    }

    /// Stops playback, clears the lock-screen controls and forgets the queue.
    func stop() {
        UserDefaults.standard.set(true, forKey: Self.closedKey)
        saveProgress(force: true)
        sleepTask?.cancel()
        loadToken += 1
        player.pause()
        player.replaceCurrentItem(with: nil)
        loadedItem = nil; needsReload = false
        queue = []; queueIndex = 0; video = nil; isPlaying = false; playWhenReady = false
        positionMs = 0; durationMs = 0; cue = nil; cues = []; sleepAt = nil; error = nil; idle = false
        spokenLanguage = nil; spokenTitle = nil; spokenMissing = nil; ended = false
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Subtitles for what's playing only: nil = its own language, "off", or a language code.
    func setSubtitles(_ choice: String?) {
        guard let app, let current = currentRequest else { return }
        if let choice {
            if choice != Settings.subtitlesOff { app.settings.recordLanguageUse(choice) }
            app.tips.record(.subtitles, choice, videoId: current.video.id)
        }
        queue[queueIndex].subtitleChoice = choice
        Task { await loadSubtitles(for: queue[queueIndex], token: loadToken) }
    }

    /// Plays the current video in another of its languages from the same moment (only this video).
    func setSpokenLanguage(_ language: String?) {
        guard let app, let current = currentRequest else { return }
        // Back to the library language over a download saved in another one: ask for it by name.
        let savedIn = app.downloads.get(current.video.id).flatMap { $0.isDone ? $0.spoken : nil }
        let wanted = (language == current.language ? nil : language)
            ?? (savedIn != nil && savedIn != current.language ? current.language : nil)
        // The same pick again only does something when another language is heard (it failed,
        // or a download in another language played offline).
        if wanted == current.spoken && (wanted ?? current.language) == (spokenLanguage ?? current.language) { return }
        if let wanted, wanted != current.language {
            app.settings.recordLanguageUse(wanted)
            app.tips.record(.videoLanguage, wanted, videoId: current.video.id)
        }
        queue[queueIndex].spoken = wanted
        reloadCurrent()
    }

    /// Plays a Bible book's introduction before the chapter now playing; then the chapter goes on.
    func playIntroduction(_ intro: Video, language: String) {
        guard let app, let chapter = currentRequest else { return }
        resumeAfterIntro = (intro.id, chapter.video.id, positionMs)
        var req = request(intro, quality: nil)
        req.spoken = language == app.settings.current.languageCode ? nil : language
        queue.insert(req, at: queueIndex)
        load(queueIndex, at: 0, play: true)
    }

    /// Switches quality of the current video, keeping the position; picking one ends Listen.
    func setQuality(_ q: String?) {
        listenByHand = false
        guard currentRequest != nil else { return }
        queue[queueIndex].quality = q
        let listening = isListening()
        for i in queue.indices { queue[i].listening = listening && !queue[i].video.isAudio }
        reloadCurrent()
    }

    /// The Listen button: smallest quality whatever the setting says.
    func setListen(_ on: Bool) {
        listenByHand = on
        applyListening()
    }

    /// The app went out of sight (true) or came back (false).
    func setInBackground(_ background: Bool) {
        inBackground = background
        guard let app else { return }
        if background {
            if !app.settings.current.backgroundPlayback && !pipActive { pause() }
            // Keeps the sound going in the background: a video layer on screen would pause it.
            if !pipActive { playerView.playerLayer.player = nil }
        } else {
            playerView.playerLayer.player = player
        }
        applyListening()
    }

    /// Pauses after [minutes]; 0 = at the end of this video; nil = off.
    func setSleepTimer(_ minutes: Int?) {
        sleepTask?.cancel()
        sleepAt = nil
        guard let minutes else { return }
        if minutes == 0 { sleepAt = Self.endOfVideo; return }
        sleepAt = nowMs() + Int64(minutes) * 60_000
        sleepTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
            guard !Task.isCancelled else { return }
            self?.pause()
            self?.sleepAt = nil
        }
    }

    func startPictureInPicture() {
        guard let pip, pip.isPictureInPicturePossible else { return }
        pip.startPictureInPicture()
    }

    var pictureInPictureSupported: Bool { pip != nil }

    /// Follows Settings: automatic picture-in-picture when leaving the app during a video.
    func updateAutoPip() {
        guard let app else { return }
        pip?.canStartPictureInPictureAutomaticallyFromInline = app.settings.current.autoPictureInPicture && video?.isAudio == false
    }

    // MARK: Queue

    private func request(_ video: Video, quality: String?) -> PlayRequest {
        let s = app?.settings.current ?? Settings()
        return PlayRequest(video: video, language: video.isBible ? s.bibleLanguageCode : s.languageCode,
                           quality: quality ?? s.streamQuality, subtitleChoice: s.subtitleLanguage,
                           listening: isListening() && !video.isAudio)
    }

    /// Listen by hand, or the listen saver while the app is out of sight; never while the
    /// picture floats in picture-in-picture (Android skips it in PiP too).
    private func isListening() -> Bool {
        guard let app else { return listenByHand }
        return listenByHand || (inBackground && !pipActive && app.settings.current.listenSaver.applies(metered: app.network.metered))
    }

    /// Follows the Listen rule. Only what's playing reloads now; paused or not started yet,
    /// the queue just remembers it and the next play uses the right quality. Downloads play
    /// the saved file either way.
    private func applyListening() {
        guard let current = currentRequest, !current.video.isAudio else { return }
        let listening = isListening()
        if current.listening == listening { return }
        for i in queue.indices { queue[i].listening = listening && !queue[i].video.isAudio }
        if idle || fromDownload { return }
        if playWhenReady || isPlaying { reloadCurrent() } else { needsReload = true }
    }

    /// [video], the later parts of its series found in [pool], then what follows it in [row].
    private func upNext(_ video: Video, row: [Video], pool: [Video]) -> [Video] {
        let start = row.firstIndex { $0.id == video.id }
        let rest = start.map { Array(row.dropFirst($0 + 1)) } ?? []
        let ahead = video.isAudio ? Self.audioQueueAhead : Self.queueAhead
        var seen = Set<String>()
        return ([video] + SeriesOrder.nextParts(video, pool: pool) + rest).filter { seen.insert($0.id).inserted }.prefix(1 + ahead).map { $0 }
    }

    /// The row a video came from rarely holds its whole series: look in its own category.
    private func addSeriesParts(_ video: Video, row: [Video], queued: [Video]) async {
        guard let app, let category = video.primaryCategory, !video.isAudio, SeriesOrder.mayBePart(video) else { return }
        guard let own = await app.library.row(app.settings.current.languageCode, category) else { return }
        let better = upNext(video, row: row, pool: row + own)
        guard better.map(\.id) != queued.map(\.id), currentRequest?.video.id == video.id, queueIndex == 0 else { return }
        queue = [queue[0]] + better.dropFirst().map { request($0, quality: nil) }
    }

    // MARK: Loading

    private func reloadCurrent() {
        guard currentRequest != nil else { return }
        load(queueIndex, at: positionMs, play: playWhenReady || isPlaying)
    }

    private struct Resolved {
        var url: URL?
        var quality: String?
        var fromDownload = false
        var playVideo: Video
        var heardLanguage: String
        var spokenLanguage: String?
        var spokenTitle: String?
        var spokenMissing: String?
    }

    private func load(_ index: Int, at position: Int64, play: Bool) {
        guard let app, queue.indices.contains(index) else { return }
        if index != queueIndex || idle == false { saveProgress(force: true) }
        needsReload = false
        loadedItem = nil
        loadToken += 1
        let token = loadToken
        queueIndex = index
        let req = queue[index]
        let switching = video?.id != req.video.id
        // Speed belongs to what's playing, like the other buttons under the video: another video
        // starts at normal speed. The Bible going on chapter after chapter keeps it.
        if switching && speed != 1 && !(video?.isBible == true && req.video.isBible) {
            speed = 1
            player.defaultRate = 1
        }
        video = req.video
        positionMs = position
        if switching { durationMs = req.video.durationMs; cue = nil; cues = [] }
        ended = false; error = nil; idle = false
        buffering = true
        playWhenReady = play
        lastSaved = nowMs()
        updateAutoPip()
        if play { activateAudioSession() }
        Task {
            let r = await resolve(req, app: app)
            guard token == loadToken else { return }
            quality = r.quality
            fromDownload = r.fromDownload
            spokenLanguage = r.spokenLanguage
            spokenTitle = r.spokenTitle
            spokenMissing = r.spokenMissing
            guard let url = r.url else {
                buffering = false
                error = app.network.online ? tx("player_error_generic", "Can't play this video right now.")
                    : tx("player_error_offline", "You're offline. Download videos to watch them without internet.")
                return
            }
            let item = AVPlayerItem(url: url)
            item.preferredForwardBufferDuration = req.listening ? 30 : 0
            observe(item, listening: req.listening && !r.fromDownload)
            player.replaceCurrentItem(with: item)
            if position > 0 {
                await player.seek(to: CMTime(value: position, timescale: 1000), toleranceBefore: .zero, toleranceAfter: CMTime(value: 1, timescale: 2))
            }
            guard token == loadToken else { return }
            // From here its time is this video's position (not 0 while it seeks).
            loadedItem = item
            player.defaultRate = speed
            if play { player.playImmediately(atRate: speed) } else { player.pause() }
            updateNowPlaying()
            await loadSubtitles(for: queue.indices.contains(index) ? queue[index] : req, token: token, resolved: r)
        }
    }

    /// Download if there is one, else the stream. Another language picked for this video plays that
    /// version's stream, unless the download is in that language. A download saved while another
    /// language was picked plays in that language; offline, a download plays whatever its language.
    private func resolve(_ req: PlayRequest, app: AppModel) async -> Resolved {
        // A copy loaded in this session may carry fields an older saved copy lacks.
        let fresh = await app.library.findLoaded(req.video.id) ?? req.video
        var r = Resolved(playVideo: fresh, heardLanguage: req.language)
        let stored = app.downloads.get(fresh.id).flatMap { $0.isDone ? $0 : nil }
        let storedLanguage = stored?.spoken ?? req.language
        var streaming = false
        if let asked = req.spoken, stored == nil || asked != storedLanguage {
            if asked == req.language {
                streaming = app.network.online // back to the library version
            } else if let version = await app.subtitles.version(fresh, asked) {
                r.playVideo = version; r.heardLanguage = asked; r.spokenLanguage = asked; r.spokenTitle = version.title
                streaming = true
            } else {
                r.spokenMissing = asked
            }
        }
        if !streaming, let stored, let local = app.downloads.localURL(fresh.id) {
            r.url = local
            r.fromDownload = true
            r.quality = stored.quality
            if storedLanguage != req.language {
                r.playVideo = stored.video; r.heardLanguage = storedLanguage
                r.spokenLanguage = storedLanguage; r.spokenTitle = stored.video.title
            }
            return r
        }
        let file = req.listening && !fresh.isAudio ? r.playVideo.smallestFile() : r.playVideo.file(req.quality)
        r.url = file?.progressiveDownloadURL.flatMap(URL.init(string:))
        r.quality = fresh.isAudio ? nil : file?.label
        return r
    }

    private func loadSubtitles(for req: PlayRequest, token: Int, resolved: Resolved? = nil) async {
        guard let app else { return }
        if req.video.isAudio { subtitleLanguage = nil; cues = []; cue = nil; return }
        let heard = resolved?.heardLanguage ?? spokenLanguage ?? req.language
        var base = resolved?.playVideo ?? req.video
        if resolved == nil, let spoken = spokenLanguage, let v = await app.subtitles.version(req.video, spoken) { base = v }
        let choice = req.subtitleChoice == heard ? nil : req.subtitleChoice
        // Offline copies first: subtitles are saved with downloads.
        let wanted = choice == Settings.subtitlesOff ? nil : (choice ?? heard)
        var text: String? = nil
        var language: String? = nil
        var missing = false
        if let wanted, let saved = app.downloads.savedSubtitle(req.video.id, language: wanted) {
            text = try? String(contentsOf: saved, encoding: .utf8); language = wanted
        } else if choice != Settings.subtitlesOff {
            let r = await app.subtitles.resolve(base, videoLanguage: heard, choice: choice)
            missing = r.missing
            if let url = r.url {
                text = await app.api.getText(url); language = r.language
                if app.downloads.isDownloaded(req.video.id), let lang = r.language { await app.downloads.saveSubtitle(req.video, language: lang, url: url) }
            }
        }
        guard token == loadToken else { return }
        subtitleMissing = missing
        cues = text.map(WebVtt.parse) ?? []
        subtitleLanguage = cues.isEmpty ? nil : language
        updateCue()
    }

    private func observe(_ item: AVPlayerItem, listening: Bool) {
        itemObservation = item.observe(\.status, options: [.new]) { @Sendable [weak self] item, _ in
            let status = item.status
            let duration = item.duration
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                if status == .failed {
                    self.buffering = false
                    self.error = self.app?.network.online == false
                        ? tx("player_error_offline", "You're offline. Download videos to watch them without internet.")
                        : tx("player_error_generic", "Can't play this video right now.")
                } else if status == .readyToPlay {
                    if duration.isNumeric, duration.seconds > 0 { self.durationMs = Int64(duration.seconds * 1000) }
                    // Listen mode: the picture isn't decoded meanwhile, which saves battery.
                    for track in item.tracks where track.assetTrack?.mediaType == .video { track.isEnabled = !listening }
                    self.updateNowPlaying()
                }
            }
        }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.itemEnded() }
        }
    }

    private func itemEnded() {
        guard let app, let current = currentRequest, let finishedVideo = video else { return }
        app.progress.save(finishedVideo, positionMs: durationMs, durationMs: durationMs)
        if sleepAt == Self.endOfVideo {
            sleepAt = nil
            ended = true; playWhenReady = false
            return
        }
        if let intro = resumeAfterIntro, current.video.id == intro.0 {
            let (_, chapterId, position) = intro
            resumeAfterIntro = nil
            queue.remove(at: queueIndex)
            if let i = queue.firstIndex(where: { $0.video.id == chapterId }) { load(i, at: position, play: true); return }
        }
        if hasNext { load(queueIndex + 1, at: 0, play: true) }
        else { ended = true; playWhenReady = false; isPlaying = false; updateNowPlaying() }
    }

    private func tick(_ time: CMTime) {
        guard !idle, video != nil, let item = player.currentItem, item === loadedItem, time.isNumeric else { return }
        positionMs = max(0, Int64(time.seconds * 1000))
        updateCue()
        if isPlaying, nowMs() - lastSaved > 5_000 { saveProgress(force: false) }
    }

    private func updateCue() {
        let next = cues.isEmpty ? nil : WebVtt.cue(at: positionMs, in: cues)
        if next != cue { cue = next }
    }

    private func statusChanged(_ status: AVPlayer.TimeControlStatus) {
        isPlaying = status == .playing
        buffering = status == .waitingToPlayAtSpecifiedRate
        if status == .playing { playWhenReady = true }
        if status == .paused { saveProgress(force: true) }
        updateNowPlaying()
    }

    /// Saves where [video] (the one loaded, whose position and length these are) got to. Every
    /// path that changes the queue goes through load() or saves first, so this is never the next item.
    private func saveProgress(force: Bool) {
        guard let app, let v = video, !idle, durationMs > 0 else { return }
        lastSaved = nowMs()
        app.progress.save(v, positionMs: positionMs, durationMs: durationMs, urgent: force)
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: video?.isAudio == true ? .spokenAudio : .moviePlayback, policy: .longFormVideo, options: [])
        try? session.setActive(true)
    }

    /// Voice search borrowed the microphone: back to the playback setup, and when nothing
    /// plays here, the session is let go so other apps' sound comes back.
    func restoreAudioSession() {
        if playWhenReady || isPlaying { activateAudioSession(); return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: video?.isAudio == true ? .spokenAudio : .moviePlayback, policy: .longFormVideo, options: [])
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    @objc nonisolated private func interrupted(_ note: Notification) {
        guard let info = note.userInfo, let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        let options = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        Task { @MainActor in
            if type == .began {
                // Resumes afterwards only if it was playing, not when it was paused already.
                self.resumeAfterInterruption = self.playWhenReady
                self.playWhenReady = false
                self.saveProgress(force: true)
            } else {
                let again = self.resumeAfterInterruption && AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
                self.resumeAfterInterruption = false
                if again { self.resume() }
            }
        }
    }

    // MARK: Lock screen, Control Center, headphones and Bluetooth

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.togglePlay() }; return .success }
        c.nextTrackCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.next() }; return .success }
        c.previousTrackCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.previous() }; return .success }
        c.skipForwardCommand.preferredIntervals = [10]
        c.skipBackwardCommand.preferredIntervals = [10]
        c.skipForwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.seekBy(10_000) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.seekBy(-10_000) }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { self?.seek(to: Int64(e.positionTime * 1000)) }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let video else { MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; return }
        let c = MPRemoteCommandCenter.shared()
        c.nextTrackCommand.isEnabled = hasNext
        c.previousTrackCommand.isEnabled = true
        var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
        if artworkFor != video.id { info[MPMediaItemPropertyArtwork] = nil }
        info[MPMediaItemPropertyTitle] = title ?? video.title
        info[MPMediaItemPropertyArtist] = video.isBible ? t("bible_translation") : "JW Pocket"
        info[MPMediaItemPropertyPlaybackDuration] = Double(durationMs) / 1000
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = Double(positionMs) / 1000
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(speed) : 0
        info[MPNowPlayingInfoPropertyDefaultPlaybackRate] = Double(speed)
        info[MPNowPlayingInfoPropertyMediaType] = video.isAudio ? MPNowPlayingInfoMediaType.audio.rawValue : MPNowPlayingInfoMediaType.video.rawValue
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        if artworkFor != video.id, let urlString = video.posterUrl ?? video.thumbnailUrl, let url = URL(string: urlString) {
            artworkFor = video.id
            let id = video.id
            Task {
                guard let image = await ImageCache.shared.image(url) else { return }
                guard self.video?.id == id else { return }
                var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
                info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
                MPNowPlayingInfoCenter.default().nowPlayingInfo = info
            }
        }
    }
}

extension PlayerEngine: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            pipActive = true; restoringFromPip = false
            // The picture floats: no sound-only switch now (see isListening).
            applyListening()
        }
    }

    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated {
            restoringFromPip = true
            app?.ui.expanded = true
        }
        completionHandler(true)
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            pipActive = false
            let restoring = restoringFromPip
            // Closing the floating window (×) pauses; expanding it returns to where you were.
            if !restoring { pause() }
            restoringFromPip = false
            if inBackground { playerView.playerLayer.player = nil }
            // Expanding brings the app back, which applies Listen itself.
            if !restoring { applyListening() }
        }
    }
}
