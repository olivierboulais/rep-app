import Foundation
import CoreGraphics

/// Export canvas. Only 9:16 ships in the first build (PRD §21).
enum AspectRatio: String, Codable, CaseIterable {
    case portrait916

    /// Render size in pixels.
    var renderSize: CGSize {
        switch self {
        case .portrait916: return CGSize(width: 1080, height: 1920)
        }
    }

    var ratio: CGFloat { renderSize.width / renderSize.height }
}

struct MediaAsset: Codable, Hashable {
    /// File name inside the app's Media folder. Stored as a name, not a path,
    /// because the app container path changes between installs.
    var fileName: String
    var duration: Double
    var audioEnabled: Bool = true
}

struct ExportSettings: Codable, Hashable {
    var fps: Int32 = 30
    var includeWatermark: Bool = true
    /// Free videos keep a 20-second part of the clip. nil = the whole clip.
    var clipStart: Double? = nil
    var clipLength: Double? = nil
}

/// Present when a project answers or creates a challenge.
struct ChallengeContext: Codable, Hashable {
    var challenge: Challenge
    var senderName: String?
    var senderResult: Double?
    var myResult: Double?
    var isResponse: Bool
}

struct Project: Codable, Identifiable, Hashable {
    static let currentSchemaVersion = 1

    var schemaVersion = Project.currentSchemaVersion
    var id = UUID()
    var name: String
    var createdAt = Date()
    var updatedAt = Date()
    var media: MediaAsset?
    var aspect: AspectRatio = .portrait916
    var collection: GraphicsCollection = .editorial
    var accent: RGBAColor = .lime
    var layers: [WidgetLayer] = []
    var challenge: ChallengeContext?
    var exportSettings = ExportSettings()
    /// Set for drafts made in the first-video flow. Optional, so older
    /// project files load unchanged.
    var quick: QuickDraftInfo? = nil
    /// v5 graphic and result. Optional so older files still load.
    var look: RepLook? = nil
    var result: RepResult? = nil
    /// Set when the video has been made (exported) at least once.
    var publishedAt: Date? = nil

    /// Layers in paint order.
    var sortedLayers: [WidgetLayer] { layers.sorted { $0.zIndex < $1.zIndex } }

    var nextZIndex: Int { (layers.map(\.zIndex).max() ?? -1) + 1 }

    func collection(for layer: WidgetLayer) -> GraphicsCollection { layer.collection ?? collection }
    func color(for layer: WidgetLayer) -> RGBAColor { layer.color ?? accent }
}

/// A saved composition that can be applied to new footage (PRD §20).
struct Template: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var collection: GraphicsCollection
    var accent: RGBAColor
    var layers: [WidgetLayer]
    var createdAt = Date()
}
