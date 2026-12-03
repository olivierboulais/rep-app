import Foundation
import Observation
import CoreTransferable
import UniformTypeIdentifiers
import AVFoundation

/// Owns the app's media folder. Videos stay on the phone (PRD §28).
final class MediaLibrary {
    let folder: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        folder = docs.appendingPathComponent("Media", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func url(for fileName: String) -> URL { folder.appendingPathComponent(fileName) }

    /// Moves an imported file into the media folder and reads its duration.
    func adopt(_ sourceURL: URL) async throws -> MediaAsset {
        let name = UUID().uuidString + "." + (sourceURL.pathExtension.isEmpty ? "mov" : sourceURL.pathExtension)
        let destination = url(for: name)
        try FileManager.default.copyItem(at: sourceURL, to: destination)
        let duration = try await AVURLAsset(url: destination).load(.duration).seconds
        return MediaAsset(fileName: name, duration: duration.isFinite ? duration : 0)
    }

    func delete(_ fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
    }
}

/// A movie picked from Photos, copied to a temporary file first.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// Local, versioned JSON storage for projects, templates, attempts and records.
/// No account needed (PRD §28).
@MainActor
@Observable
final class ProjectStore {
    private(set) var projects: [Project] = []
    private(set) var templates: [Template] = []
    private(set) var attempts: [ChallengeAttempt] = []
    /// A challenge opened from a link, waiting to be shown.
    var incomingChallenge: ChallengePayload?
    /// A challenge someone sent, shown on Home until answered.
    private(set) var waitingChallenge: ChallengePayload?

    let media = MediaLibrary()
    private let fileURL: URL

    private struct Snapshot: Codable {
        var schemaVersion = 1
        var projects: [Project]
        var templates: [Template]
        var attempts: [ChallengeAttempt]
        var waitingChallenge: ChallengePayload?
    }

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        fileURL = support.appendingPathComponent("rep-store.json")
        load()
    }

    var recentProjects: [Project] { projects.sorted { $0.updatedAt > $1.updatedAt } }

    func project(id: UUID) -> Project? { projects.first { $0.id == id } }

    func save(_ project: Project) {
        var updated = project
        updated.updatedAt = Date()
        if let i = projects.firstIndex(where: { $0.id == project.id }) {
            projects[i] = updated
        } else {
            projects.append(updated)
        }
        persist()
    }

    func delete(_ project: Project) {
        projects.removeAll { $0.id == project.id }
        if let file = project.media?.fileName { media.delete(file) }
        persist()
    }

    func saveTemplate(from project: Project, name: String) {
        templates.append(Template(name: name, collection: project.collection, accent: project.accent, layers: project.layers))
        persist()
    }

    /// Records a self-reported result. Returns true if it beats every earlier
    /// result for the same challenge (only compatible metrics are compared).
    @discardableResult
    func recordAttempt(challenge: Challenge, result: Double, projectID: UUID?) -> Bool {
        let previousBest = attempts.filter { $0.challengeID == challenge.id }.map(\.result).max()
        let isRecord = previousBest.map { result > $0 } ?? true
        attempts.append(ChallengeAttempt(challengeID: challenge.id, projectID: projectID, result: result, isPersonalRecord: isRecord))
        persist()
        return isRecord
    }

    func bestResult(for challengeID: String) -> Double? {
        attempts.filter { $0.challengeID == challengeID }.map(\.result).max()
    }

    /// Latest personal record and the improvement over the best before it.
    var latestRecord: (challenge: Challenge, result: Double, gain: Double?)? {
        guard let last = attempts.filter(\.isPersonalRecord).max(by: { $0.completedAt < $1.completedAt }),
              let challenge = Challenge.library.first(where: { $0.id == last.challengeID }) else { return nil }
        let before = attempts.filter { $0.challengeID == last.challengeID && $0.completedAt < last.completedAt }.map(\.result).max()
        return (challenge, last.result, before.map { last.result - $0 })
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        guard let snapshot = try? decoder.decode(Snapshot.self, from: data) else { return }
        projects = snapshot.projects
        templates = snapshot.templates
        attempts = snapshot.attempts
        waitingChallenge = snapshot.waitingChallenge
    }

    private func persist() {
        let snapshot = Snapshot(projects: projects, templates: templates, attempts: attempts, waitingChallenge: waitingChallenge)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: Demo content

extension ProjectStore {
    /// Adds sample projects, a personal record and a waiting challenge,
    /// once, on first launch. Nothing here is presented as a real result.
    func seedDemoContentIfNeeded() async {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: DemoContent.seededKey), projects.isEmpty else { return }
        defaults.set(true, forKey: DemoContent.seededKey)
        await loadDemoContent()
    }

    /// Replaces everything with the demo content.
    func loadDemoContent() async {
        clearAll()
        var media: [SampleClip: MediaAsset] = [:]
        for clip in SampleClip.allCases {
            if let asset = try? await importSample(clip) { media[clip] = asset }
        }
        projects = DemoContent.projects(with: media)
        attempts = DemoContent.attempts(projects: projects)
        waitingChallenge = ChallengePayload.demo
        persist()
    }

    /// Deletes every project, clip, template, result and challenge.
    func clearAll() {
        for project in projects { if let file = project.media?.fileName { media.delete(file) } }
        projects = []
        templates = []
        attempts = []
        waitingChallenge = nil
        persist()
    }

    /// Copies a bundled sample clip into the media folder.
    func importSample(_ clip: SampleClip) async throws -> MediaAsset {
        guard let url = clip.bundleURL else { throw CocoaError(.fileNoSuchFile) }
        return try await media.adopt(url)
    }

    /// A first-video draft on the bundled push-ups sample.
    func createSampleDraft(_ clip: SampleClip = .pushups) async throws -> Project {
        let asset = try await importSample(clip)
        let project = QuickDraft.newProject(asset: asset, sample: clip)
        save(project)
        return project
    }

    func dismissWaitingChallenge() {
        waitingChallenge = nil
        persist()
    }
}
