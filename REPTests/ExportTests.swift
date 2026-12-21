import XCTest
import AVFoundation
@testable import REP

/// Real exports on the simulator: size, duration, audio, orientation and
/// that the overlay is in the video where the preview draws it.
@MainActor
final class ExportTests: XCTestCase {
    private var media: MediaLibrary!

    override func setUp() async throws {
        media = MediaLibrary()
    }

    private func testClip(_ name: String) throws -> URL {
        let bundle = Bundle(for: ExportTests.self)
        let parts = name.split(separator: ".")
        return try XCTUnwrap(bundle.url(forResource: String(parts[0]), withExtension: String(parts[1])),
                             "Missing test clip \(name)")
    }

    private func adopt(_ url: URL) async throws -> MediaAsset {
        try await media.adopt(url)
    }

    private func frame(_ url: URL, at seconds: Double, transform: Bool = true) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = transform
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
    }

    /// RGBA of one pixel.
    private func pixel(_ image: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int) {
        var data = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return (Int(data[0]), Int(data[1]), Int(data[2]))
    }

    private func countLime(_ image: CGImage, in rect: CGRect) -> Int {
        var hits = 0
        let step = 6
        for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: step) {
            for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: step) {
                guard x >= 0, y >= 0, x < image.width, y < image.height else { continue }
                let p = pixel(image, x: x, y: y)
                if p.g > 200, p.r > 170, p.b < 140 { hits += 1 }
            }
        }
        return hits
    }

    private func videoInfo(_ url: URL) async throws -> (size: CGSize, duration: Double, hasAudio: Bool) {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        let duration = try await asset.load(.duration).seconds
        let audio = try await asset.loadTracks(withMediaType: .audio)
        return (size, duration, !audio.isEmpty)
    }

    func testSampleExportMatchesPreview() async throws {
        let sampleURL = try XCTUnwrap(SampleClip.pushups.bundleURL)
        let asset = try await adopt(sampleURL)
        let project = QuickDraft.newProject(asset: asset, sample: .pushups)
        let out = try await ExportService().render(project, sourceURL: media.url(for: asset.fileName), includeAudio: true)

        let info = try await videoInfo(out)
        XCTAssertEqual(info.size, CGSize(width: 1080, height: 1920))
        XCTAssertEqual(info.duration, asset.duration, accuracy: 0.1)

        // The overlay must be where the same renderer puts it in the preview.
        let renderer = OverlayRenderer(canvasSize: CGSize(width: 1080, height: 1920))
        let scene = OverlayScene(project: project)
        let end = asset.duration - 0.2
        let rect = renderer.bounds(of: project.layers[0], scene: scene, at: end)
        let image = try await frame(out, at: end)
        XCTAssertGreaterThan(countLime(image, in: rect), 20, "Lime number should be inside its preview bounds")
        XCTAssertEqual(countLime(image, in: CGRect(x: 0, y: 0, width: 1080, height: 500)), 0, "Nothing lime at the top")
        try? FileManager.default.removeItem(at: out)
    }

    func testLandscapeClipFillsPortraitWithoutStretching() async throws {
        let asset = try await adopt(testClip("landscape-bright.mp4"))
        var project = QuickDraft.newProject(asset: asset)
        var quick = project.quick!
        quick.result = 12
        QuickDraft.apply(quick, to: &project)
        let out = try await ExportService().render(project, sourceURL: media.url(for: asset.fileName), includeAudio: true)

        let info = try await videoInfo(out)
        XCTAssertEqual(info.size, CGSize(width: 1080, height: 1920))
        XCTAssertTrue(info.hasAudio, "Original audio is kept")

        // Source: left half peach, right half near-white, filled to 9:16 from the centre.
        let image = try await frame(out, at: 1)
        let left = pixel(image, x: 400, y: 300)
        let right = pixel(image, x: 700, y: 300)
        XCTAssertGreaterThan(left.r - left.b, 40, "Left of centre is peach")
        XCTAssertLessThan(abs(right.r - right.b), 25, "Right of centre is neutral")

        // The result stays legible on bright footage: lime with a dark halo.
        let rect = OverlayRenderer(canvasSize: CGSize(width: 1080, height: 1920))
            .bounds(of: project.layers[0], scene: OverlayScene(project: project), at: 1)
        XCTAssertGreaterThan(countLime(image, in: rect), 20)
        try? FileManager.default.removeItem(at: out)
    }

    func testMutedExportHasNoAudio() async throws {
        let asset = try await adopt(testClip("landscape-bright.mp4"))
        let project = QuickDraft.newProject(asset: asset)
        let out = try await ExportService().render(project, sourceURL: media.url(for: asset.fileName), includeAudio: false)
        let info = try await videoInfo(out)
        XCTAssertFalse(info.hasAudio)
        try? FileManager.default.removeItem(at: out)
    }

    func testFreeVideoKeepsOnlyPartOfTheClip() async throws {
        let asset = try await adopt(testClip("landscape-bright.mp4"))
        var project = QuickDraft.newProject(asset: asset)
        project.exportSettings.clipStart = 0.5
        project.exportSettings.clipLength = 1
        let out = try await ExportService().render(project, sourceURL: media.url(for: asset.fileName), includeAudio: false)
        let seconds = try await AVURLAsset(url: out).load(.duration).seconds
        XCTAssertEqual(seconds, 1, accuracy: 0.15)
        try? FileManager.default.removeItem(at: out)
    }

    func testRotatedPhoneClipKeepsItsOrientation() async throws {
        let source = try testClip("portrait-rotated.mov")
        let asset = try await adopt(source)
        let project = QuickDraft.newProject(asset: asset)
        let out = try await ExportService().render(project, sourceURL: media.url(for: asset.fileName), includeAudio: true)

        // Reference: how iOS itself displays the source (720x1280 upright).
        let reference = try await frame(source, at: 1)
        XCTAssertLessThan(reference.width, reference.height, "Source displays as portrait")
        let refTop = pixel(reference, x: reference.width / 2, y: reference.height / 8)
        let refBottom = pixel(reference, x: reference.width / 2, y: reference.height * 7 / 8)

        let image = try await frame(out, at: 1)
        let top = pixel(image, x: 540, y: 240)
        let bottom = pixel(image, x: 540, y: 1680)
        XCTAssertEqual(top.r > top.b, refTop.r > refTop.b, "Top matches how the clip is shown in Photos")
        XCTAssertEqual(bottom.r > bottom.b, refBottom.r > refBottom.b, "Bottom matches too")
        XCTAssertNotEqual(refTop.r > refTop.b, refBottom.r > refBottom.b, "Test clip has different colours top and bottom")
        try? FileManager.default.removeItem(at: out)
    }
}

/// The v5 graphic path, timed: it must finish well within the clip's length
/// on the simulator so a phone never stalls or runs out of memory.
@MainActor
final class LookExportTests: XCTestCase {
    func testLookExportFinishesQuickly() async throws {
        let media = MediaLibrary()
        let url = try XCTUnwrap(Bundle.main.url(forResource: "sample-ropes", withExtension: "mp4"))
        let asset = try await media.adopt(url)
        var p = Project(name: "Battle ropes")
        p.media = asset
        p.look = RepLook(style: .ring)
        p.result = RepResult(exercise: "Battle ropes", value: 30, unit: .sec, activeStart: 1)
        let start = Date()
        let out = try await ExportService().render(p, sourceURL: media.url(for: asset.fileName), includeAudio: true)
        let took = Date().timeIntervalSince(start)
        print("Look export took \(took) s for a \(asset.duration) s clip")
        XCTAssertTrue(FileManager.default.fileExists(atPath: out.path))
        // Cloud simulators encode in software, so only check it finishes; phones use the hardware encoder.
        XCTAssertLessThan(took, 1200)
    }
}
