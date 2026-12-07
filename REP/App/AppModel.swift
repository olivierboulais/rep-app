import SwiftUI
import Observation
import AVFoundation
import UIKit

/// Who's using the app. Kept on the phone until account sync exists.
@MainActor
@Observable
final class Session {
    private let defaults = UserDefaults.standard

    var account: String? { didSet { defaults.set(account, forKey: "rep.account") } }
    var email: String? { didSet { defaults.set(email, forKey: "rep.email") } }
    var name: String { didSet { defaults.set(name, forKey: "rep.name") } }
    var onboarded: Bool { didSet { defaults.set(onboarded, forKey: "rep.onboarded") } }

    init() {
        account = defaults.string(forKey: "rep.account")
        email = defaults.string(forKey: "rep.email")
        name = defaults.string(forKey: "rep.name") ?? ""
        onboarded = defaults.bool(forKey: "rep.onboarded")
    }

    var signedIn: Bool { account != nil }

    var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let part = hour < 12 ? "Good morning" : (hour < 18 ? "Good afternoon" : "Good evening")
        return name.isEmpty ? part : "\(part), \(name)"
    }

    func signOut() {
        account = nil
        email = nil
        onboarded = false
    }
}

/// Screens pushed on top of a tab.
enum Route: Hashable {
    case studio(UUID)
    case preview(UUID)
    case making(UUID)
    case ready(UUID)
    case watch(UUID)
    case drafts
    case templates
    case search
    case challenge(String)
    case received
    case attempt(UUID)
}

/// Navigation and short-lived UI state.
@MainActor
@Observable
final class AppModel {
    enum Phase { case splash, intro, main }
    enum Tab { case home, challenges }

    var phase: Phase = .splash
    var tab: Tab = .home
    var path: [Route] = []
    var toast: String?
    /// Opens the Photos picker.
    var picking = false
    /// What a picked clip is for: a plain video, a template, or a challenge attempt.
    var pickPurpose: PickPurpose = .plain
    /// Opens the camera for a challenge attempt.
    var camera = false
    /// Projects that should run detection when Studio opens.
    var detectOnOpen: Set<UUID> = []

    enum PickPurpose: Equatable {
        case plain
        case template(UUID)
        case attempt(UUID)
    }

    func push(_ r: Route) { path.append(r) }
    func pop() { if !path.isEmpty { path.removeLast() } }
    func popToRoot() { path.removeAll() }

    /// Replaces the top screen.
    func replaceTop(with r: Route) {
        if !path.isEmpty { path.removeLast() }
        path.append(r)
    }

    private var toastTask: Task<Void, Never>?
    func say(_ message: String) {
        toast = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    /// Shows the Record / Choose from library sheet.
    var choosingSource = false

    /// Asks where the clip comes from, then opens the camera or the library.
    func startNewVideo(purpose: PickPurpose = .plain) {
        pickPurpose = purpose
        choosingSource = true
    }

    func openCamera(purpose: PickPurpose) {
        pickPurpose = purpose
        camera = true
    }

    func openLibrary(purpose: PickPurpose) {
        pickPurpose = purpose
        picking = true
    }

    /// Closes the source sheet first; iOS won't present over a sheet that's still closing.
    func chooseSource(camera useCamera: Bool) {
        choosingSource = false
        let purpose = pickPurpose
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            if useCamera { self?.openCamera(purpose: purpose) } else { self?.openLibrary(purpose: purpose) }
        }
    }
}

// MARK: - Challenge catalogue

/// The challenges shown in the app, with their texture covers.
struct ChallengeItem: Identifiable, Hashable {
    let id: String
    let name: String
    let category: TrainingCategory
    let unit: LookUnit
    let target: Double
    let focus: String
    let took: String
    let cover: String
    let rules: String

    var meta: String { "\(LookEvaluator.format(target, unit: unit)) \(unit.short) · \(focus) · \(took) took it" }
    var metaShort: String { "\(LookEvaluator.format(target, unit: unit)) \(unit.short) · \(took) took it" }
    var coverImage: UIImage? { BundleMedia.image("cover-" + cover) }

    /// The older codec model, for challenge links.
    var linkChallenge: Challenge {
        Challenge(id: id, title: name, exercise: name,
                  category: category == .cardio ? .endurance : (category == .mobility ? .mobility : .strength),
                  metric: unit == .reps ? .reps : (unit == .sec ? .duration : .weight),
                  rules: [rules], suggestedTarget: target)
    }

    static let all: [ChallengeItem] = [
        ChallengeItem(id: "dead-hang", name: "Dead hang", category: .strength, unit: .sec, target: 60, focus: "Grip", took: "2.1k", cover: "deadhang",
                      rules: "Hang from a bar, arms straight. Film from the side. Let go when your grip says so. Results are self-reported."),
        ChallengeItem(id: "battle-ropes", name: "Battle ropes", category: .cardio, unit: .sec, target: 30, focus: "Conditioning", took: "1.2k", cover: "ropes",
                      rules: "Alternate waves, knees soft, keep the ropes moving. Film from the front. Results are self-reported."),
        ChallengeItem(id: "push-ups", name: "Push-ups", category: .strength, unit: .reps, target: 20, focus: "Chest", took: "860", cover: "pushups",
                      rules: "Chest to a fist above the floor, arms locked at the top. Count only clean reps. Film from the side."),
        ChallengeItem(id: "plank", name: "Plank", category: .mobility, unit: .sec, target: 60, focus: "Core", took: "3.0k", cover: "plank",
                      rules: "Forearms down, body in one line. Stop when your hips sag. Film from the side."),
        ChallengeItem(id: "kettlebell-swings", name: "Kettlebell swings", category: .strength, unit: .reps, target: 30, focus: "Hips", took: "540", cover: "swings",
                      rules: "Hinge, snap the hips, bell to chest height. Pick a weight you can swing with a flat back."),
        ChallengeItem(id: "pull-ups", name: "Pull-ups", category: .strength, unit: .reps, target: 8, focus: "Back", took: "1.4k", cover: "pullups",
                      rules: "Start from a dead hang, chin over the bar. Bands are fine; say so in the title."),
        ChallengeItem(id: "sled-push", name: "Sled push", category: .cardio, unit: .sec, target: 20, focus: "Legs", took: "380", cover: "sled",
                      rules: "Low hips, arms long, drive through the floor. Time one push down the turf."),
    ]

    static func find(_ id: String) -> ChallengeItem? { all.first { $0.id == id } }
    static func forExercise(_ name: String) -> ChallengeItem? { all.first { $0.name.lowercased() == name.lowercased() } }

    static let exercises = ["Battle ropes", "Push-ups", "Pull-ups", "Dead hang", "Plank", "Kettlebell swings", "Sled push"]
    static func defaultUnit(for exercise: String) -> LookUnit { forExercise(exercise)?.unit ?? .reps }
}

// MARK: - Store additions

extension ProjectStore {
    /// Published videos, newest first.
    var published: [Project] {
        projects.filter { $0.publishedAt != nil }.sorted { ($0.publishedAt ?? .distantPast) > ($1.publishedAt ?? .distantPast) }
    }
    /// Unfinished videos, newest first.
    var unpublished: [Project] {
        projects.filter { $0.publishedAt == nil && $0.result != nil }.sorted { $0.updatedAt > $1.updatedAt }
    }
    /// Every v5 video, newest first.
    var allVideos: [Project] {
        projects.filter { $0.result != nil }.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// A new v5 project on an adopted clip.
    func newVideo(asset: MediaAsset, look: RepLook = RepLook(), result: RepResult) -> Project {
        var p = Project(name: result.exercise)
        p.media = asset
        p.look = look
        p.result = result
        save(p)
        return p
    }

    func update(_ id: UUID, _ change: (inout Project) -> Void) {
        guard var p = project(id: id) else { return }
        change(&p)
        if let r = p.result { p.name = r.exercise }
        save(p)
    }

    func copyBundledClip(_ name: String) async throws -> MediaAsset {
        guard let url = BundleMedia.url(name, "mp4") else { throw CocoaError(.fileNoSuchFile) }
        return try await media.adopt(url)
    }

    func url(for project: Project) -> URL? {
        project.media.map { media.url(for: $0.fileName) }
    }
}

/// Saved looks, kept next to the store file.
@MainActor
@Observable
final class TemplateShelf {
    private(set) var items: [LookTemplate] = []
    private let fileURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        fileURL = support.appendingPathComponent("rep-templates.json")
        if let data = try? Data(contentsOf: fileURL), let list = try? JSONDecoder().decode([LookTemplate].self, from: data) { items = list }
    }

    func save(name: String, look: RepLook) {
        items.removeAll { $0.name == name }
        items.insert(LookTemplate(name: name, look: look), at: 0)
        persist()
    }

    func delete(_ t: LookTemplate) {
        items.removeAll { $0.id == t.id }
        persist()
    }

    func find(_ id: UUID) -> LookTemplate? { items.first { $0.id == id } }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: fileURL, options: .atomic) }
    }
}

/// Small poster frames for lists, made on demand and cached.
@MainActor
final class Thumbnails {
    static let shared = Thumbnails()
    private var cache: [String: UIImage] = [:]

    func image(for url: URL) async -> UIImage? {
        if let hit = cache[url.lastPathComponent] { return hit }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 400, height: 400)
        guard let cg = try? await gen.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image else { return nil }
        let img = UIImage(cgImage: cg)
        cache[url.lastPathComponent] = img
        return img
    }
}

/// A project's poster frame.
struct ProjectThumb: View {
    let url: URL?
    @State private var image: UIImage?
    var body: some View {
        FillImage(image: image)
            .task(id: url) { if let url { image = await Thumbnails.shared.image(for: url) } }
    }
}

extension ChallengePayload {
    /// Used by CI screenshots and the codec tests.
    static var demo: ChallengePayload {
        let item = ChallengeItem.find("push-ups")!
        return ChallengePayload(challenge: item.linkChallenge, senderName: "Maya", senderResult: 32,
                                collection: .broadcast, accent: RepLook.palette[0].color,
                                layers: [WidgetLayer(kind: .repCounter)], createdAt: Date())
    }
}
