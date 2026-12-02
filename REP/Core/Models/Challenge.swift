import Foundation

enum ChallengeMetric: String, Codable, CaseIterable {
    case reps, duration, weight

    var unitLabel: String {
        switch self {
        case .reps: return "reps"
        case .duration: return "s"
        case .weight: return "kg"
        }
    }
}

enum ChallengeCategory: String, Codable, CaseIterable {
    case strength, calisthenics, endurance, mobility

    var title: String { rawValue.capitalized }
}

struct Challenge: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var exercise: String
    var category: ChallengeCategory
    var metric: ChallengeMetric
    var rules: [String]
    var suggestedTarget: Double
    var schemaVersion = 1

    /// Label shown in graphics, e.g. "PUSH-UPS".
    var graphicLabel: String { exercise.uppercased() }
}

/// One person's attempt. Results are self-reported (PRD §13).
struct ChallengeAttempt: Codable, Hashable, Identifiable {
    var id = UUID()
    var challengeID: String
    var projectID: UUID?
    var result: Double
    var completedAt = Date()
    var isPersonalRecord = false
    var resultSource = "self-reported"
}

extension Challenge {
    static let library: [Challenge] = [
        Challenge(id: "push-ups", title: "Push-ups", exercise: "Push-ups", category: .calisthenics, metric: .reps,
                  rules: ["One continuous set", "Chest to fist depth, arms locked at the top", "Film from the side so reps are clear"],
                  suggestedTarget: 20),
        Challenge(id: "dead-hang", title: "Dead hang", exercise: "Dead hang", category: .calisthenics, metric: .duration,
                  rules: ["Hang from a bar, arms straight", "Let go when your grip says so"],
                  suggestedTarget: 60),
        Challenge(id: "plank", title: "Plank", exercise: "Plank", category: .mobility, metric: .duration,
                  rules: ["Forearms down, body in one line", "Stop when your hips drop"],
                  suggestedTarget: 60),
        Challenge(id: "pull-ups", title: "Pull-ups", exercise: "Pull-ups", category: .calisthenics, metric: .reps,
                  rules: ["Dead hang start", "Chin over the bar"],
                  suggestedTarget: 8),
        Challenge(id: "squats", title: "Squats", exercise: "Squats", category: .strength, metric: .reps,
                  rules: ["Hips below knees", "Controlled pace"],
                  suggestedTarget: 30),
    ]

    static let featured = library[1]
}
