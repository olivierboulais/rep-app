import SwiftUI

/// Why the paywall opened: sets its headline.
enum PaywallReason: String, Identifiable {
    case onboarding, firstVideo, watermark, styles, templates, membership, limit
    var id: String { rawValue }

    var headline: String {
        switch self {
        case .onboarding, .membership: return "Make every set look pro"
        case .firstVideo: return "Your first video is out"
        case .watermark: return "Publish without the REP mark"
        case .styles: return "Unlock every style"
        case .templates: return "Keep your look"
        case .limit: return "That's your \(FreeQuota.allowance) free videos"
        }
    }

    var subline: String {
        switch self {
        case .onboarding, .membership: return "REP Pro gives you unlimited videos, every style, clean videos and templates."
        case .firstVideo: return "That one had everything in Pro. Keep it: unlimited videos, no REP mark, every style."
        case .watermark: return "Pro videos go out clean, ready for your feed."
        case .styles: return "Bold, Bar and Tally, plus everything in Pro."
        case .templates: return "Save a look once and reuse it on every video."
        case .limit: return "Go Pro to keep publishing. Answering a friend's challenge stays free."
        }
    }
}

/// REP Pro, with a free week on the yearly plan.
struct PaywallScreen: View {
    let reason: PaywallReason
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var selected: Pro.Plan?
    @State private var working = false
    @State private var error: String?
    @State private var legal: String?
    private var pro: Pro { .shared }

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()
            FillImage(image: BundleMedia.image("cover-texture-ember"))
                .frame(height: 340).clipped()
                .overlay(LinearGradient(colors: [.clear, Theme.background], startPoint: .center, endPoint: .bottom))
                .ignoresSafeArea(edges: .top)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Spacer().frame(height: 150)
                    Text("REP PRO").font(AppFont.ui(12)).foregroundStyle(Theme.guide)
                    Text(reason.headline).font(AppFont.ui(36, .light)).fixedSize(horizontal: false, vertical: true)
                    Text(reason.subline).font(AppFont.ui(16)).foregroundStyle(Theme.soft).fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Pro.perks, id: \.text) { perk in
                            HStack(spacing: 14) {
                                Image(systemName: perk.icon).font(.system(size: 16, weight: .light)).frame(width: 22)
                                Text(perk.text).font(AppFont.ui(16))
                            }
                        }
                    }
                    .padding(.vertical, 8)

                    if pro.plans.isEmpty {
                        HStack(spacing: 10) {
                            if pro.isAvailable { ProgressView().tint(Theme.text) }
                            Text(pro.isAvailable ? "Loading prices…" : "Pro isn't on sale in this test build yet.")
                                .font(AppFont.ui(15)).foregroundStyle(Theme.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 80)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(pro.plans) { plan in planCard(plan) }
                        }
                    }

                    if let error {
                        Text(error).font(AppFont.ui(14)).foregroundStyle(Theme.record)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }

            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .light)).foregroundStyle(Theme.text)
                        .frame(width: 36, height: 36).background(.black.opacity(0.4), in: Circle())
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Not now")
            }
            .padding(.horizontal, 12)
        }
        .safeAreaInset(edge: .bottom) { footer }
        .task {
            if pro.plans.isEmpty { await pro.loadPlans() }
            selected = selected ?? pro.plans.first
        }
        .onChange(of: pro.plans) { _, plans in if selected == nil { selected = plans.first } }
        .onChange(of: pro.isPro) { _, on in if on { app.say("Welcome to REP Pro"); dismiss() } }
        .sheet(item: Binding(get: { legal.map { LegalText(text: $0) } }, set: { legal = $0?.text })) { doc in
            ScrollView { Text(doc.text).font(AppFont.ui(15)).foregroundStyle(Theme.soft).padding(20) }
                .background(Theme.sheet.ignoresSafeArea())
                .presentationDragIndicator(.visible)
        }
    }

    private struct LegalText: Identifiable { let text: String; var id: Int { text.hashValue } }

    private func planCard(_ plan: Pro.Plan) -> some View {
        let on = selected == plan
        return Button { selected = plan } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: on ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 20, weight: .light))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(plan.title).font(AppFont.ui(17))
                        if let trial = plan.trial {
                            Text(trial.uppercased()).font(AppFont.ui(10)).foregroundStyle(Theme.ink)
                                .padding(.horizontal, 7).padding(.vertical, 3).background(Theme.guide, in: Capsule())
                        }
                    }
                    Text(plan.detail).font(AppFont.ui(13)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Text(plan.price).font(AppFont.mono(15))
            }
            .foregroundStyle(Theme.text)
            .padding(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Theme.text : Theme.rule, lineWidth: on ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var footer: some View {
        VStack(spacing: 10) {
            CreamButton(title: working ? "One moment…" : ctaTitle) { Task { await buy() } }
                .disabled(selected == nil || working)
                .opacity(selected == nil ? 0.4 : 1)
            Text(fineprint).font(AppFont.ui(11)).foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 18) {
                Button("Restore") { Task { await restore() } }
                Button("Terms") { legal = Legal.terms }
                Button("Privacy") { legal = Legal.privacy }
                Button("Not now") { dismiss() }
            }
            .font(AppFont.ui(13)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
        }
        .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 6)
        .background(Theme.background)
    }

    private var ctaTitle: String {
        guard let plan = selected else { return "Continue" }
        return plan.trial != nil ? "Start your free \(plan.trial!.replacingOccurrences(of: " free", with: ""))" : "Continue"
    }

    /// What Apple requires next to the button: price, length, renewal, how to cancel.
    private var fineprint: String {
        guard let plan = selected else { return "Cancel anytime in Settings." }
        let start = plan.trial.map { "\($0.capitalized), then " } ?? ""
        return "\(start)\(plan.price), renews automatically until you cancel. Cancel anytime in Settings › Apple ID › Subscriptions, at least 24 hours before the renewal date."
    }

    private func buy() async {
        guard let plan = selected else { return }
        working = true
        error = nil
        defer { working = false }
        do {
            if try await pro.buy(plan) == .bought { dismiss() }
        } catch {
            self.error = "The purchase didn't go through. \(error.localizedDescription)"
        }
    }

    private func restore() async {
        working = true
        defer { working = false }
        if (try? await pro.restore()) == true { dismiss() } else { error = "No REP Pro subscription found for this Apple ID." }
    }
}
