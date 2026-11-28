import AVFoundation
import Foundation
import Observation
import UIKit

/// A cut-out part of a video, saved on the phone.
struct Clip: Codable, Hashable, Identifiable {
    let id: String
    let videoId: String
    let title: String
    /// jw.org link to the whole video, offered when sharing.
    let videoUrl: String?
    let startMs: Int64
    let endMs: Int64
    let createdAt: Int64
    var durationMs: Int64 { endMs - startMs }
}

/// Clips live in the app's own storage (clips/): <id>.mp4, <id>.jpg and <id>.json.
@MainActor
@Observable
final class ClipStore {
    private(set) var clips: [Clip] = []
    let dir: URL

    init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("clips")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        clips = load()
    }

    nonisolated func videoURL(_ clip: Clip) -> URL { dir.appendingPathComponent("\(clip.id).mp4") }
    nonisolated func thumbnailURL(_ clip: Clip) -> URL { dir.appendingPathComponent("\(clip.id).jpg") }

    func add(_ clip: Clip) {
        if let data = try? JSONEncoder().encode(clip) { try? data.write(to: dir.appendingPathComponent("\(clip.id).json")) }
        clips.insert(clip, at: 0)
    }

    func delete(_ clip: Clip) {
        clips.removeAll { $0.id == clip.id }
        for ext in ["mp4", "jpg", "json"] { try? FileManager.default.removeItem(at: dir.appendingPathComponent("\(clip.id).\(ext)")) }
    }

    /// A copy named after the video and the moment ("Title – 3.50.mp4") for the share sheet.
    func shareFile(_ clip: Clip) -> URL? {
        let shared = FileManager.default.temporaryDirectory.appendingPathComponent("shared", isDirectory: true)
        try? FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
        let unsafe = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
        let name = String(clip.title.components(separatedBy: unsafe).joined(separator: " ").prefix(80)).trimmingCharacters(in: .whitespaces)
            + " – " + formatClock(clip.startMs).replacingOccurrences(of: ":", with: ".") + ".mp4"
        let target = shared.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: target)
        guard (try? FileManager.default.copyItem(at: videoURL(clip), to: target)) != nil else { return nil }
        return target
    }

    private func load() -> [Clip] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        // A clip still being made when the app was closed never finished.
        for f in files where f.lastPathComponent.hasSuffix(".part.mp4") { try? FileManager.default.removeItem(at: f) }
        return files.filter { $0.pathExtension == "json" }.compactMap { f -> Clip? in
            guard let data = try? Data(contentsOf: f), let clip = try? JSONDecoder().decode(Clip.self, from: data),
                  FileManager.default.fileExists(atPath: videoURL(clip).path) else { return nil }
            return clip
        }.sorted { $0.createdAt > $1.createdAt }
    }
}

/// Makes a short MP4 of a stretch of a video (stream or download), optionally with the
/// subtitles drawn in, and a frame for the list.
enum ClipMaker {
    enum Failure: Error { case noSource, exportFailed }

    static func make(source: URL, video: Video, startMs: Int64, endMs: Int64, cues: [Cue], withSubtitles: Bool,
                     store: ClipStore, shareUrl: String?, progress: @escaping @Sendable (Double) -> Void) async throws -> Clip {
        let id = "clip_\(nowMs())"
        let asset = AVURLAsset(url: source)
        let range = CMTimeRange(start: CMTime(value: startMs, timescale: 1000), end: CMTime(value: endMs, timescale: 1000))
        let composition = AVMutableComposition()
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard let sourceVideo = videoTracks.first else { throw Failure.noSource }
        let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        try compVideo?.insertTimeRange(range, of: sourceVideo, at: .zero)
        compVideo?.preferredTransform = try await sourceVideo.load(.preferredTransform)
        if let a = audioTracks.first {
            let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            try compAudio?.insertTimeRange(range, of: a, at: .zero)
        }

        guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else { throw Failure.exportFailed }
        let part = store.dir.appendingPathComponent("\(id).part.mp4")
        try? FileManager.default.removeItem(at: part)
        export.outputURL = part
        export.outputFileType = .mp4
        export.shouldOptimizeForNetworkUse = true

        if withSubtitles {
            let naturalSize = try await sourceVideo.load(.naturalSize)
            let videoComposition = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: composition)
            let size = naturalSize
            let parent = CALayer(); parent.frame = CGRect(origin: .zero, size: size)
            let videoLayer = CALayer(); videoLayer.frame = parent.frame
            parent.addSublayer(videoLayer)
            for c in cues where c.endMs > startMs && c.startMs < endMs {
                let layer = CATextLayer()
                layer.string = c.text
                layer.fontSize = size.height * 0.05
                layer.alignmentMode = .center
                layer.isWrapped = true
                layer.foregroundColor = UIColor.white.cgColor
                layer.backgroundColor = UIColor.black.withAlphaComponent(0.55).cgColor
                layer.cornerRadius = 6
                layer.contentsScale = 2
                let height = size.height * 0.16
                layer.frame = CGRect(x: size.width * 0.08, y: size.height * 0.05, width: size.width * 0.84, height: height)
                layer.opacity = 0
                let show = CABasicAnimation(keyPath: "opacity")
                show.fromValue = 1; show.toValue = 1
                show.beginTime = AVCoreAnimationBeginTimeAtZero + Double(max(c.startMs - startMs, 0)) / 1000
                show.duration = Double(min(c.endMs, endMs) - max(c.startMs, startMs)) / 1000
                show.isRemovedOnCompletion = true
                layer.add(show, forKey: "show")
                parent.addSublayer(layer)
            }
            videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)
            export.videoComposition = videoComposition
        }

        let poll = Task {
            while !Task.isCancelled {
                progress(Double(export.progress))
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            export.exportAsynchronously { c.resume() }
        }
        poll.cancel()
        guard export.status == .completed else { try? FileManager.default.removeItem(at: part); throw Failure.exportFailed }

        let clip = Clip(id: id, videoId: video.id, title: video.title, videoUrl: shareUrl, startMs: startMs, endMs: endMs, createdAt: nowMs())
        try FileManager.default.moveItem(at: part, to: store.videoURL(clip))
        // A frame from the middle of the clip, small, for the list.
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: store.videoURL(clip)))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 270)
        if let cg = try? await generator.image(at: CMTime(value: (endMs - startMs) / 2, timescale: 1000)).image,
           let jpg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.8) {
            try? jpg.write(to: store.thumbnailURL(clip))
        }
        await MainActor.run { store.add(clip) }
        return clip
    }
}
