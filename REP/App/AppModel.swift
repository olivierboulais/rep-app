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
    case profile
    case settings(SettingsPage)
    case newChallenge
}

/// Navigation and short-lived UI state.
@MainActor
@Observable
final class AppModel {
    enum Phase { case splash, intro, main }
    enum Tab { case home, challenges }

    var phase: Phase = .splash
    var tab: Tab = .home
    /// REP Pro's paywall, when open.
    var paywall: PaywallReason?

    /// Opens the paywall, unless you're already Pro or it isn't on sale in this build.
    func offerPro(_ reason: PaywallReason) {
        guard Pro.shared.isAvailable, !Pro.shared.isPro else { return }
        paywall = reason
    }
    var path: [Route] = []
    var toast: String?
    /// Opens the Photos picker.
    var picking = false
    /// What a picked clip is for: a plain video, a template, or a challenge attempt.
    var pickPurpose: PickPurpose = .plain
    /// Opens the camera for a challenge attempt.
    var camera = false
    /// Projects that should run detection when Studio opens.
    /// Screenshots only: open Studio on this step.
    var studioStartStep: Int?
    var detectOnOpen: Set<UUID> = []

    enum PickPurpose: Equatable {
        case plain
        case template(UUID)
        case attempt(UUID)
        /// A friend's video for their row on a challenge's scoreboard.
        case friendVideo(UUID)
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

/// A challenge: a library one, or one the person made.
struct ChallengeItem: Identifiable, Hashable {
    let id: String
    let name: String
    let category: TrainingCategory
    let unit: LookUnit
    /// Easy, medium and hard targets.
    let levels: [Double]
    let focus: String
    let cover: String
    let rules: String
    var isCustom = false

    var target: Double { levels.count > 1 ? levels[1] : (levels.first ?? 0) }
    static let levelNames = ["Easy", "Medium", "Hard"]

    func text(_ v: Double) -> String { "\(LookEvaluator.format(v, unit: unit)) \(unit.short)" }
    var meta: String { "\(text(target)) · \(focus)" }
    var metaShort: String { isCustom ? "Yours · \(text(target))" : text(target) }
    var coverImage: UIImage? { BundleMedia.image("cover-" + cover) ?? BundleMedia.image("cover-custom") }

    /// The codec model, for challenge links.
    func linkChallenge(target t: Double? = nil) -> Challenge {
        Challenge(id: id, title: name, exercise: name,
                  category: category == .cardio ? .endurance : (category == .mobility ? .mobility : .strength),
                  metric: unit == .reps ? .reps : (unit == .sec ? .duration : .weight),
                  rules: [String(rules.prefix(140))], suggestedTarget: t ?? target)
    }
    var linkChallenge: Challenge { linkChallenge() }

    private static func c(_ id: String, _ name: String, _ cat: TrainingCategory, _ unit: LookUnit, _ levels: [Double],
                          _ focus: String, _ cover: String, _ rules: String) -> ChallengeItem {
        ChallengeItem(id: id, name: name, category: cat, unit: unit, levels: levels, focus: focus, cover: cover, rules: rules)
    }

    static let library: [ChallengeItem] = [
        // Strength
        c("push-ups", "Push-ups", .strength, .reps, [10, 20, 40], "Chest", "pushups", "Chest to a fist above the floor, arms locked at the top. Film from the side."),
        c("pull-ups", "Pull-ups", .strength, .reps, [3, 8, 15], "Back", "pullups", "Start from a dead hang, chin over the bar. Bands are fine; say so."),
        c("squats", "Air squats", .strength, .reps, [25, 50, 100], "Legs", "squats", "Hips below the knees, stand all the way up. Film from the side."),
        c("dips", "Dips", .strength, .reps, [8, 15, 25], "Triceps", "dips", "Shoulders below the elbows, lock out at the top."),
        c("chin-ups", "Chin-ups", .strength, .reps, [4, 10, 18], "Biceps", "chinups", "Palms facing you, chin over the bar, full hang between reps."),
        c("diamond-push-ups", "Diamond push-ups", .strength, .reps, [8, 15, 30], "Triceps", "diamond", "Hands together under the chest, elbows close."),
        c("pistol-squats", "Pistol squats", .strength, .reps, [3, 8, 15], "Balance", "pistol", "One leg, other leg forward, hip to heel and back up. Count each side."),
        c("kettlebell-swings", "Kettlebell swings", .strength, .reps, [20, 30, 50], "Hips", "swings", "Hinge, snap the hips, bell to chest height. Pick a weight you can swing with a flat back."),
        c("deadlift", "Deadlift", .strength, .reps, [3, 5, 8], "Posterior chain", "deadlift", "Pick a weight you can move with a flat back. Add it as your weight."),
        c("bench-press", "Bench press", .strength, .reps, [3, 5, 8], "Chest", "bench", "Bar to the chest, press to lockout. Use a spotter for heavy sets."),
        c("back-squat", "Back squat", .strength, .reps, [3, 5, 8], "Legs", "backsquat", "Hips below the knees with the bar on your back. Use safeties."),
        c("muscle-ups", "Muscle-ups", .strength, .reps, [1, 3, 6], "Skill", "muscleup", "From a hang to straight arms above the bar, no kipping bands."),
        c("toes-to-bar", "Toes to bar", .strength, .reps, [5, 12, 20], "Core", "toes", "Feet touch the bar between your hands, full hang each rep."),
        c("hspu", "Handstand push-ups", .strength, .reps, [2, 5, 10], "Shoulders", "hspu", "Against a wall, head to the floor and press back up. Build up to it."),
        c("lunges", "Lunges", .strength, .reps, [10, 20, 40], "Legs", "lunges", "Back knee kisses the floor, front shin upright. Count both legs."),
        c("dumbbell-rows", "Dumbbell rows", .strength, .reps, [8, 12, 20], "Back", "dbrow", "Flat back, pull the bell to your hip. Count one side, then the other."),
        c("inverted-rows", "Inverted rows", .strength, .reps, [5, 12, 20], "Back", "invrow", "Body straight under a low bar, chest to the bar each rep."),
        c("renegade-rows", "Renegade rows", .strength, .reps, [6, 12, 20], "Core", "renegade", "Plank on two dumbbells, row one side then the other without twisting."),
        c("glute-bridges", "Glute bridges", .strength, .reps, [15, 25, 40], "Hips", "bridge", "Drive through the heels, hips all the way up, squeeze at the top."),
        c("step-ups", "Step-ups", .strength, .reps, [10, 20, 30], "Legs", "stepups", "Whole foot on the box, stand tall at the top. Count both legs."),
        c("turkish-get-ups", "Turkish get-ups", .strength, .reps, [1, 3, 5], "Full body", "getup", "Floor to standing with the bell locked overhead, and back down. Go slow."),
        // Cardio
        c("burpees", "Burpees", .cardio, .reps, [10, 20, 40], "Full body", "burpees", "Chest to the floor, jump and clap overhead."),
        c("battle-ropes", "Battle ropes", .cardio, .sec, [20, 30, 60], "Conditioning", "ropes", "Alternate waves, knees soft, keep the ropes moving."),
        c("sled-push", "Sled push", .cardio, .sec, [15, 20, 30], "Legs", "sled", "Low hips, arms long, drive through the floor. Time one push."),
        c("jump-rope", "Jump rope", .cardio, .sec, [30, 60, 120], "Rhythm", "jumprope", "Keep the rope turning. Trips are fine; keep going."),
        c("mountain-climbers", "Mountain climbers", .cardio, .sec, [20, 40, 60], "Core", "climbers", "Hands under shoulders, knees to chest, fast."),
        c("box-jumps", "Box jumps", .cardio, .reps, [10, 20, 30], "Power", "boxjumps", "Land soft with full hips at the top. Step down."),
        c("wall-balls", "Wall balls", .cardio, .reps, [15, 30, 50], "Full body", "wallballs", "Squat below parallel, ball hits the target."),
        c("thrusters", "Thrusters", .cardio, .reps, [10, 21, 30], "Full body", "thrusters", "Front squat into a press in one move."),
        c("rowing", "Rowing", .cardio, .sec, [60, 120, 300], "Engine", "rowing", "Any rower, steady strokes. Time from the first pull; film from the side or the front."),
        c("farmers-carry", "Farmer's carry", .cardio, .sec, [30, 60, 120], "Grip", "carry", "Heavy in each hand, tall chest, walk until your grip gives."),
        c("bike-sprint", "Bike sprint", .cardio, .sec, [15, 30, 60], "Engine", "bike", "All out on any bike. Time from the first pedal."),
        // Holds
        c("plank", "Plank", .mobility, .sec, [30, 60, 120], "Core", "plank", "Forearms down, body in one line. Stop when your hips sag."),
        c("dead-hang", "Dead hang", .mobility, .sec, [30, 60, 120], "Grip", "deadhang", "Hang from a bar, arms straight. Let go when your grip says so."),
        c("wall-sit", "Wall sit", .mobility, .sec, [30, 60, 120], "Legs", "wallsit", "Back flat on the wall, thighs level with the floor."),
        c("handstand", "Handstand hold", .mobility, .sec, [10, 30, 60], "Balance", "handstand", "Freestanding or against a wall. Say which."),
        c("l-sit", "L-sit", .mobility, .sec, [5, 15, 30], "Core", "lsit", "On parallettes or the floor, legs straight and level."),
        c("hollow-hold", "Hollow hold", .mobility, .sec, [20, 45, 90], "Core", "hollow", "Lower back down, arms and legs off the floor."),
        c("side-plank", "Side plank", .mobility, .sec, [20, 45, 90], "Obliques", "sideplank", "Hips high, one straight line. Count each side."),
        c("deep-squat", "Deep squat hold", .mobility, .sec, [30, 60, 120], "Hips", "deepsquat", "Heels down, chest up, sit as low as you can."),
    ]

    static var all: [ChallengeItem] { CustomChallenges.shared.items.map(\.item) + library }
    static func find(_ id: String) -> ChallengeItem? { all.first { $0.id == id } }
    static func forExercise(_ name: String) -> ChallengeItem? { all.first { $0.name.lowercased() == name.lowercased() } }
    /// A library challenge for this exercise name, loosely matched ("push ups" → Push-ups), for its photo.
    static func forExerciseInLibrary(_ name: String) -> ChallengeItem? {
        func key(_ t: String) -> String { t.lowercased().filter(\.isLetter) }
        let k = key(name)
        guard !k.isEmpty else { return nil }
        return library.first { key($0.name) == k || key($0.name) == k + "s" || key($0.name) + "s" == k }
    }

    /// Featured this week: changes every Monday.
    static var featured: ChallengeItem {
        let week = Calendar.current.component(.weekOfYear, from: Date())
        return library[week % library.count]
    }

    /// Quick picks in Studio's first step.
    static let exercises = ["Push-ups", "Pull-ups", "Muscle-ups", "Air squats", "Burpees", "Kettlebell swings", "Deadlift", "Bench press",
                            "Back squat", "Lunges", "Dips", "Dumbbell rows", "Step-ups", "Rowing", "Battle ropes", "Jump rope",
                            "Plank", "Dead hang", "Wall sit"]
    static func defaultUnit(for exercise: String) -> LookUnit { forExercise(exercise)?.unit ?? .reps }
}

/// Friends' results on your challenges, and the sender's result on
/// challenges you received. Kept on the phone; results are self-reported.
@Observable
final class ChallengeBoard {
    static let shared = ChallengeBoard()

    struct Entry: Codable, Identifiable, Hashable {
        var id = UUID()
        var challengeID: String
        var name: String
        var result: Double
        var date = Date()
        /// Their video, once you've added it: a file in the app's media folder.
        var videoFile: String? = nil
        /// From the server: their result's id, their account and their video.
        var remoteID: String? = nil
        var userID: String? = nil
        var videoPath: String? = nil

        var hasVideo: Bool { videoFile != nil || videoPath != nil }
    }

    private(set) var entries: [Entry] = []
    /// Shared challenges on the server, by the challenge page they belong to here.
    private(set) var links: [String: String] = [:]
    /// The shared challenge made for each published video, so sharing twice reuses it.
    private(set) var shares: [String: String] = [:]
    private let key = "rep.challengeBoard"

    init() {
        if let data = UserDefaults.standard.data(forKey: key), let list = try? JSONDecoder().decode([Entry].self, from: data) { entries = list }
        links = UserDefaults.standard.dictionary(forKey: key + ".links") as? [String: String] ?? [:]
        shares = UserDefaults.standard.dictionary(forKey: key + ".shares") as? [String: String] ?? [:]
    }

    func entries(for challengeID: String) -> [Entry] { entries.filter { $0.challengeID == challengeID } }

    /// Server challenges that show on this challenge's page (its own id when it came from a friend).
    func serverIDs(for localID: String) -> [String] {
        var out = links.filter { $0.value == localID }.map(\.key)
        if localID.hasPrefix("c_") && !out.contains(localID) { out.append(localID) }
        return out
    }

    func link(server: String, to localID: String) {
        links[server] = localID
        UserDefaults.standard.set(links, forKey: key + ".links")
    }

    func share(for projectID: UUID) -> String? { shares[projectID.uuidString] }
    func setShare(_ server: String, for projectID: UUID) {
        shares[projectID.uuidString] = server
        UserDefaults.standard.set(shares, forKey: key + ".shares")
    }

    /// Takes in the server's results for a challenge page: adds new ones, updates
    /// known ones, and drops the copies that came from links once the real one is here.
    func merge(_ remote: [Backend.Entry], into localID: String, me: String?) {
        for r in remote where r.user_id != me {
            if let i = entries.firstIndex(where: { $0.remoteID == r.id }) {
                entries[i].result = r.result
                entries[i].videoPath = r.video_path
                entries[i].name = r.name
            } else {
                entries.removeAll { $0.challengeID == localID && $0.remoteID == nil && $0.name == r.name && $0.videoFile == nil }
                entries.append(Entry(challengeID: localID, name: r.name, result: r.result, remoteID: r.id, userID: r.user_id, videoPath: r.video_path))
            }
        }
        persist()
    }

    /// Hides everything from someone you blocked.
    func removeAll(fromUser userID: String) {
        entries.removeAll { $0.userID == userID }
        persist()
    }

    /// Adds a friend's result. Opening the same link twice doesn't add it twice.
    @discardableResult
    func record(challengeID: String, name: String, result: Double) -> Entry {
        if let same = entries.first(where: { $0.challengeID == challengeID && $0.name == name && $0.result == result }) { return same }
        let e = Entry(challengeID: challengeID, name: String(name.prefix(40)), result: result)
        entries.append(e)
        persist()
        return e
    }

    func attachVideo(_ entryID: UUID, file: String) {
        guard let i = entries.firstIndex(where: { $0.id == entryID }) else { return }
        entries[i].videoFile = file
        persist()
    }

    func remove(_ entryID: UUID) {
        entries.removeAll { $0.id == entryID }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) }
    }
}

/// Challenges the person made. Kept on the phone.
@Observable
final class CustomChallenges {
    static let shared = CustomChallenges()

    struct Saved: Codable, Identifiable, Hashable {
        var id: String
        var name: String
        var unit: LookUnit
        var target: Double
        var category: String
        var rules: String
        var createdAt = Date()
        /// Who sent it, for challenges received from a friend. Nil for your own.
        var from: String? = nil
        /// Photo name from the sender, when it's one of the library's.
        var cover: String? = nil

        var item: ChallengeItem {
            let cat = TrainingCategory(rawValue: category) ?? .strength
            return ChallengeItem(id: id, name: name, category: cat, unit: unit,
                                 levels: [max(1, (target * 0.5).rounded()), target, (target * 1.5).rounded()],
                                 focus: from.map { "From \($0)" } ?? "Your challenge",
                                 cover: cover ?? "custom", rules: rules, isCustom: true)
        }
    }

    private(set) var items: [Saved] = []
    private let key = "rep.customChallenges"

    /// Satin textures for challenges you make: each one gets a different colour.
    static let textures = ["ember", "violet", "steel", "teal", "moss", "amber", "rose", "sand", "cobalt", "bone"].map { "texture-" + $0 }

    init() {
        if let data = UserDefaults.standard.data(forKey: key), let list = try? JSONDecoder().decode([Saved].self, from: data) { items = list }
        // Older challenges had one shared picture: give each its own texture.
        var changed = false
        for i in items.indices.reversed() where items[i].cover == nil {
            items[i].cover = nextTexture()
            changed = true
        }
        if changed { persist() }
    }

    /// The texture used least so far, starting from a different colour each time.
    private func nextTexture() -> String {
        let used = items.compactMap(\.cover)
        let start = items.count % Self.textures.count
        let order = Self.textures[start...] + Self.textures[..<start]
        return order.min { a, b in used.filter { $0 == a }.count < used.filter { $0 == b }.count } ?? Self.textures[0]
    }

    @discardableResult
    func add(name: String, unit: LookUnit, target: Double, category: TrainingCategory, rules: String) -> ChallengeItem {
        let saved = Saved(id: "my-" + UUID().uuidString.prefix(8).lowercased(), name: name, unit: unit, target: target,
                          category: category.rawValue, rules: rules.isEmpty ? "Your rules. Results are self-reported." : rules,
                          cover: nextTexture())
        items.insert(saved, at: 0)
        persist()
        return saved.item
    }

    /// Keeps a challenge a friend sent, under the same id, so replies and
    /// scores line up on both phones. Library challenges are already here.
    func keepReceived(_ c: Challenge, from: String?, cover: String? = nil) {
        guard ChallengeItem.find(c.id) == nil else { return }
        let unit: LookUnit = c.metric == .reps ? .reps : (c.metric == .duration ? .sec : .kg)
        let cat: TrainingCategory = c.category == .endurance ? .cardio : (c.category == .mobility ? .mobility : .strength)
        items.insert(Saved(id: c.id, name: String(c.title.prefix(40)), unit: unit, target: c.suggestedTarget,
                           category: cat.rawValue, rules: c.rules.first ?? "Results are self-reported.", from: from, cover: cover ?? nextTexture()), at: 0)
        persist()
    }

    func delete(_ id: String) {
        items.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: key) }
    }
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
