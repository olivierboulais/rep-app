import AVFoundation
import Observation
import Photos

/// Renders a project to a 1080x1920, 30 fps, H.264 MP4 on the device (PRD §22).
@MainActor
@Observable
final class ExportService {
    enum State: Equatable {
        case idle
        case exporting(progress: Double)
        case finished(URL)
        case failed(String)
    }

    private(set) var state: State = .idle
    private var session: AVAssetExportSession?

    func cancel() {
        session?.cancelExport()
        state = .idle
    }

    func export(_ project: Project, media: MediaLibrary) async {
        guard let asset = project.media else {
            state = .failed("Add a clip first.")
            return
        }
        state = .exporting(progress: 0)
        do {
            let url = try await render(project, sourceURL: media.url(for: asset.fileName), includeAudio: asset.audioEnabled)
            state = .finished(url)
        } catch is CancellationError {
            state = .idle
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    /// Renders without touching `state`. Internal so tests can export directly.
    func render(_ project: Project, sourceURL: URL, includeAudio: Bool) async throws -> URL {
        let source = AVURLAsset(url: sourceURL)
        let duration = try await source.load(.duration)
        guard let videoTrack = try await source.loadTracks(withMediaType: .video).first else {
            throw ExportError.noVideoTrack
        }
        let transform = try await videoTrack.load(.preferredTransform)
        // Free videos keep only part of the clip; the graphic still runs on clip time.
        let start = max(0, min(project.exportSettings.clipStart ?? 0, duration.seconds))
        let length = min(project.exportSettings.clipLength ?? duration.seconds, duration.seconds - start)
        let sourceRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                      duration: CMTime(seconds: length, preferredTimescale: 600))
        let range = CMTimeRange(start: .zero, duration: sourceRange.duration)

        // Build a composition so audio can be kept or dropped.
        let composition = AVMutableComposition()
        guard let compVideo = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw ExportError.compositionFailed
        }
        try compVideo.insertTimeRange(sourceRange, of: videoTrack, at: .zero)
        if includeAudio, let audioTrack = try await source.loadTracks(withMediaType: .audio).first,
           let compAudio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try compAudio.insertTimeRange(sourceRange, of: audioTrack, at: .zero)
        }

        let renderSize = project.aspect.renderSize
        let scene = OverlayScene(project: project, watermark: project.exportSettings.includeWatermark)
        let videoComposition = AVMutableVideoComposition()
        videoComposition.customVideoCompositorClass = OverlayCompositor.self
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: project.exportSettings.fps)
        videoComposition.instructions = [OverlayInstruction(timeRange: range, sourceTrackID: compVideo.trackID,
                                                            sourceTransform: transform, scene: scene, timeOffset: start)]

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw ExportError.compositionFailed
        }
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("REP-\(project.id.uuidString.prefix(8))-\(Int(Date().timeIntervalSince1970)).mp4")
        try? FileManager.default.removeItem(at: output)
        session.outputURL = output
        session.outputFileType = .mp4
        session.videoComposition = videoComposition
        session.shouldOptimizeForNetworkUse = true
        self.session = session

        // Poll progress while exporting.
        let progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                await MainActor.run {
                    guard let self, case .exporting = self.state else { return }
                    self.state = .exporting(progress: Double(session.progress))
                }
            }
        }
        defer { progressTask.cancel() }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { continuation.resume() }
        }

        switch session.status {
        case .completed: return output
        case .cancelled: throw CancellationError()
        default: throw session.error ?? ExportError.compositionFailed
        }
    }

    enum ExportError: LocalizedError {
        case noVideoTrack, compositionFailed
        var errorDescription: String? {
            switch self {
            case .noVideoTrack: return "This clip has no video track."
            case .compositionFailed: return "Couldn't prepare the export."
            }
        }
    }

    /// Saves an exported file to Photos (add-only permission).
    static func saveToPhotos(_ url: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw PhotosError.denied }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }
    }

    enum PhotosError: LocalizedError {
        case denied
        var errorDescription: String? { "REP needs permission to add videos to Photos. You can turn it on in Settings." }
    }
}
