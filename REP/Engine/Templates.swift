import Foundation

/// Ready-made layouts for Quick Create. Graphics place themselves; the user
/// only types their numbers (design feedback V3 §03).
enum QuickTemplate: String, Codable, CaseIterable, Identifiable {
    case editorial, broadcast, performance, minimal, challenge

    var id: String { rawValue }
    var collection: GraphicsCollection { GraphicsCollection(rawValue: rawValue) ?? .editorial }
    var title: String { collection.title }

    /// Builds the layers for a result. `label` is the exercise, e.g. "PUSH-UPS".
    func layers(result: Double, target: Int?, label: String, isChallenge: Bool) -> [WidgetLayer] {
        var counter = WidgetLayer(kind: .repCounter)
        counter.data.label = label
        counter.data.manualValue = result
        counter.data.target = target

        switch self {
        case .editorial:
            counter.transform.center = NormPoint(x: 0.34, y: 0.70)
            var headline = WidgetLayer(kind: .text)
            headline.data.text = isChallenge ? "YOUR TURN." : label
            headline.transform.center = NormPoint(x: 0.30, y: 0.80)
            headline.zIndex = 1
            return [counter, headline]
        case .broadcast:
            counter.transform.center = NormPoint(x: 0.36, y: 0.12)
            var bar = WidgetLayer(kind: .progressBar)
            bar.transform.center = NormPoint(x: 0.5, y: 0.86)
            bar.zIndex = 1
            return [counter, bar]
        case .performance:
            counter.transform.center = NormPoint(x: 0.5, y: 0.5)
            return [counter]
        case .minimal:
            counter.transform.center = NormPoint(x: 0.22, y: 0.82)
            return [counter]
        case .challenge:
            var card = WidgetLayer(kind: .challengeCard)
            card.data = counter.data
            card.data.headline = "YOUR TURN."
            card.transform.center = NormPoint(x: 0.5, y: 0.80)
            return [card]
        }
    }
}
