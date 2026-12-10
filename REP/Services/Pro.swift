import Foundation
import RevenueCat

/// REP Pro: the subscription, through RevenueCat (prices and paywall tests can
/// change without a new build). The key comes from the build (Info.plist ←
/// REVENUECAT_API_KEY); without it, nothing is for sale and nobody is Pro.
@MainActor
@Observable
final class Pro {
    static let shared = Pro()
    static let entitlement = "pro"

    /// What a free account gets, and what Pro adds. Shown on the paywall.
    static let perks: [(icon: String, text: String)] = [
        ("infinity", "Unlimited videos (free is 2 to try it)"),
        ("drop", "No REP mark on your videos"),
        ("square.stack.3d.up", "Every graphic style: Bold, Bar and Tally"),
        ("bookmark", "Save your looks as templates"),
    ]

    struct Plan: Identifiable, Equatable {
        let id: String
        let title: String
        let price: String
        let detail: String
        let trial: String?
        let isAnnual: Bool
        fileprivate let package: Package?
        static func == (a: Plan, b: Plan) -> Bool { a.id == b.id }
    }

    private(set) var isPro = false
    private(set) var plans: [Plan] = []
    private(set) var configured = false

    nonisolated static var apiKey: String? {
        guard let k = Bundle.main.object(forInfoDictionaryKey: "RevenueCatAPIKey") as? String,
              k.hasPrefix("appl_") else { return nil }
        return k
    }
    var isAvailable: Bool { Self.apiKey != nil }
    /// Pro features open: you're Pro, Pro isn't for sale in this build (testing),
    /// or you're making your first video, which gets everything in Pro.
    var unlocked: Bool { isPro || !isAvailable || FreeQuota.isFirstVideo(nil) }

    func start() {
        guard !configured, let key = Self.apiKey else { return }
        Purchases.logLevel = .warn
        Purchases.configure(withAPIKey: key)
        configured = true
        Task {
            for await info in Purchases.shared.customerInfoStream { apply(info) }
        }
        Task { await loadPlans() }
    }

    /// Ties purchases to your REP account, so Pro follows you to a new phone.
    func identify(_ userID: String?) async {
        guard configured, let userID else { return }
        if let result = try? await Purchases.shared.logIn(userID) { apply(result.customerInfo) }
    }

    func loadPlans() async {
        guard configured, let offering = try? await Purchases.shared.offerings().current else { return }
        plans = offering.availablePackages.compactMap { p in
            let product = p.storeProduct
            let annual = p.packageType == .annual
            guard annual || p.packageType == .monthly else { return nil }
            var trial: String?
            if let intro = product.introductoryDiscount, intro.paymentMode == .freeTrial {
                trial = Self.describe(intro.subscriptionPeriod) + " free"
            }
            let perMonth = annual ? (product.localizedPricePerMonth.map { "\($0)/month, billed yearly" } ?? "Billed yearly") : "Billed monthly"
            return Plan(id: p.identifier, title: annual ? "Yearly" : "Monthly",
                        price: product.localizedPriceString + (annual ? "/year" : "/month"),
                        detail: perMonth, trial: trial, isAnnual: annual, package: p)
        }
        .sorted { $0.isAnnual && !$1.isAnnual }
    }

    enum Outcome { case bought, cancelled }

    func buy(_ plan: Plan) async throws -> Outcome {
        guard let package = plan.package else { return .cancelled }
        let result = try await Purchases.shared.purchase(package: package)
        apply(result.customerInfo)
        return result.userCancelled ? .cancelled : .bought
    }

    /// Restores a subscription bought earlier (new phone, reinstall).
    func restore() async throws -> Bool {
        guard configured else { return false }
        let info = try await Purchases.shared.restorePurchases()
        apply(info)
        return isPro
    }

    private func apply(_ info: CustomerInfo) {
        isPro = info.entitlements[Self.entitlement]?.isActive == true
    }

    private static func describe(_ period: SubscriptionPeriod) -> String {
        switch period.unit {
        case .day: return period.value == 7 ? "1 week" : "\(period.value) days"
        case .week: return period.value == 1 ? "1 week" : "\(period.value) weeks"
        case .month: return period.value == 1 ? "1 month" : "\(period.value) months"
        case .year: return "1 year"
        @unknown default: return "Trial"
        }
    }
}
