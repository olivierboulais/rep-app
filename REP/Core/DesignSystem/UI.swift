import SwiftUI
import AVFoundation
import UIKit

// MARK: - Buttons

/// The one main action on a screen: cream pill, full width.
struct CreamButton: View {
    let title: String
    var systemImage: String? = nil
    var height: CGFloat = 56
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 17, weight: .regular)) }
                Text(title).font(AppFont.ui(18))
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(Theme.cream, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Secondary action: outlined pill.
struct OutlineButton: View {
    let title: String
    var systemImage: String? = nil
    var height: CGFloat = 56
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 17, weight: .light)) }
                Text(title).font(AppFont.ui(18))
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: height)
            .overlay(Capsule().stroke(Theme.text, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Thin left arrow used on every pushed screen.
struct BackArrow: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.left")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Theme.text)
                .frame(width: 44, height: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
    }
}

/// Back arrow, centred title, optional text action on the right.
struct TopBar: View {
    var title: String? = nil
    var trailing: String? = nil
    var trailingAction: (() -> Void)? = nil
    var showsBack = true
    let back: () -> Void

    var body: some View {
        ZStack {
            if let title { Text(title).font(AppFont.ui(15)).foregroundStyle(Theme.text) }
            HStack {
                if showsBack { BackArrow(action: back) } else { Spacer().frame(width: 44) }
                Spacer()
                if let trailing, let trailingAction {
                    Button(trailing, action: trailingAction)
                        .font(AppFont.ui(16))
                        .foregroundStyle(Theme.text)
                        .buttonStyle(.plain)
                        .frame(minHeight: 44)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
    }
}

/// Uppercase section label with an optional action on the right.
struct SectionLabel: View {
    let title: String
    var action: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(title.uppercased()).font(AppFont.ui(14)).foregroundStyle(Theme.text)
            Spacer()
            if let action, let onAction {
                Button(action.uppercased() + " →", action: onAction)
                    .font(AppFont.ui(14)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
            }
        }
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Theme.rule).frame(height: 1) }
}

/// Selectable pill.
struct Chip: View {
    let title: String
    let selected: Bool
    var small = false
    /// Shows a small lock: a Pro option on a free account.
    var locked = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(title)
                if locked { Image(systemName: "lock.fill").font(.system(size: 10)).accessibilityLabel("Pro") }
            }
                .font(AppFont.ui(small ? 14 : 15))
                .foregroundStyle(selected ? Theme.ink : Theme.text)
                .padding(.horizontal, small ? 12 : 16)
                .frame(height: small ? 30 : 34)
                .background(selected ? Theme.cream : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(selected ? Theme.cream : Theme.outline, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// Text tabs (All · Strength · …).
struct TextTabs: View {
    let items: [String]
    @Binding var selection: String
    var size: CGFloat = 24

    var body: some View {
        HStack(alignment: .bottom, spacing: 18) {
            ForEach(items, id: \.self) { item in
                let on = item == selection
                Button { selection = item } label: {
                    Text(item)
                        .font(AppFont.ui(size))
                        .foregroundStyle(on ? Theme.text : Color(hex: 0x5E5E5E))
                        .padding(.bottom, on ? 6 : 8)
                        .overlay(alignment: .bottom) { if on { Rectangle().fill(Theme.text).frame(height: 2) } }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Media

enum BundleMedia {
    static func url(_ name: String, _ ext: String) -> URL? { Bundle.main.url(forResource: name, withExtension: ext) }
    static func image(_ name: String, _ ext: String = "jpg") -> UIImage? {
        guard let path = Bundle.main.path(forResource: name, ofType: ext) else { return nil }
        return UIImage(contentsOfFile: path)
    }
}

/// A bundled or local image, aspect-filled.
struct FillImage: View {
    let image: UIImage?
    var body: some View {
        GeometryReader { geo in
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(width: geo.size.width, height: geo.size.height).clipped()
                    // A filled image is bigger than its frame; don't let the
                    // hidden overflow catch taps meant for nearby buttons.
                    .allowsHitTesting(false)
            } else {
                Color(hex: 0x1A1A1A)
            }
        }
        .contentShape(Rectangle())
    }
}

/// A muted video that loops forever, aspect-filled.
struct LoopingVideo: UIViewRepresentable {
    let url: URL?
    var gravity: AVLayerVideoGravity = .resizeAspectFill
    var muted = true

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var looper: AVPlayerLooper?
        var queue: AVQueuePlayer?
        var current: URL?
    }

    func makeUIView(context: Context) -> PlayerView {
        let v = PlayerView()
        v.backgroundColor = .black
        v.playerLayer.videoGravity = gravity
        load(v)
        return v
    }

    func updateUIView(_ v: PlayerView, context: Context) {
        if v.current != url { load(v) }
    }

    private func load(_ v: PlayerView) {
        v.current = url
        guard let url else { v.queue?.pause(); return }
        let item = AVPlayerItem(url: url)
        let q = AVQueuePlayer()
        q.isMuted = muted
        v.looper = AVPlayerLooper(player: q, templateItem: item)
        v.queue = q
        v.playerLayer.player = q
        q.play()
    }

    static func dismantleUIView(_ v: PlayerView, coordinator: ()) {
        v.queue?.pause()
        v.looper = nil
    }
}

// MARK: - Graphic preview

/// Draws the graphic with the same renderer as the export.
struct LookOverlay: View {
    let look: RepLook
    let result: RepResult
    let time: Double

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                LookRenderer(canvasSize: size).draw(look, result, at: time, in: cg)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Wordmark

struct WordmarkShape: Shape {
    func path(in rect: CGRect) -> Path { Path(Wordmark.cgPath(in: rect)) }
}

struct REPWordmark: View {
    var width: CGFloat = 64
    var color: Color = Theme.bone
    var body: some View {
        WordmarkShape().fill(color)
            .frame(width: width, height: width * 6 / 16)
            .accessibilityLabel("REP")
    }
}

// MARK: - Sheet chrome

/// Bottom sheet look: dark, rounded, grabber.
struct SheetChrome<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule().fill(Color(hex: 0x3A3A3A)).frame(width: 36, height: 4).frame(maxWidth: .infinity).padding(.top, 10).padding(.bottom, 18)
            content
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sheet)
        .presentationBackground(Theme.sheet)
        .presentationCornerRadius(22)
    }
}

// MARK: - Category

enum TrainingCategory: String, CaseIterable {
    case strength = "Strength", cardio = "Cardio", mobility = "Holds"
    var color: Color {
        switch self {
        case .strength: return Theme.strength
        case .cardio: return Theme.cardio
        case .mobility: return Theme.mobility
        }
    }
    static func of(_ exercise: String) -> TrainingCategory {
        let e = exercise.lowercased()
        if e.contains("rope") || e.contains("sled") || e.contains("run") || e.contains("row") { return .cardio }
        if e.contains("plank") || e.contains("stretch") || e.contains("yoga") { return .mobility }
        return .strength
    }
}

struct CategoryLabel: View {
    let category: TrainingCategory
    var body: some View {
        Text(category.rawValue.uppercased()).font(AppFont.ui(11)).foregroundStyle(category.color)
    }
}

// MARK: - Helpers

extension View {
    /// Hides the system navigation bar; every screen draws its own top bar.
    func bareScreen() -> some View {
        self.toolbar(.hidden, for: .navigationBar)
            .background(Theme.background.ignoresSafeArea())
    }
}

func mmss(_ t: Double) -> String {
    let s = max(0, Int(t))
    return "\(s / 60):" + String(format: "%02d", s % 60)
}
