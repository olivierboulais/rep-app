import SwiftUI
import AVFoundation

/// Full-width pill button. Lime for the single primary action on a screen.
struct PillButton: View {
    enum Kind { case primary, secondary }
    let title: String
    var systemImage: String? = nil
    var kind: Kind = .primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).font(.system(size: 16, weight: .semibold)) }
                Text(title).font(AppFont.label(16))
            }
            .frame(maxWidth: .infinity)
            .frame(height: kind == .primary ? 56 : 48)
            .foregroundStyle(kind == .primary ? Theme.ink : Color.white)
            .background(kind == .primary ? Theme.lime : Theme.card, in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

/// 44pt round icon button.
struct IconCircleButton: View {
    let systemImage: String
    let accessibilityLabel: String
    var size: CGFloat = 44
    var fill: Color = Theme.card
    var tint: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(fill, in: Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Lime/charcoal capsule chip.
struct Chip: View {
    let title: String
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(AppFont.label(14))
                .padding(.horizontal, 16)
                .frame(height: 40)
                .foregroundStyle(isSelected ? Theme.ink : .white)
                .background(isSelected ? Theme.lime : Theme.card, in: Capsule())
        }
        .buttonStyle(PressStyle())
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Placeholder frame used where a clip has no thumbnail yet.
struct FootageFrame: View {
    var label: String? = nil
    var body: some View {
        Theme.frame
            .overlay {
                if let photo = Placeholder.photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .overlay(LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.65)],
                                                startPoint: .top, endPoint: .bottom))
                } else if let label {
                    Text(label.uppercased()).font(AppFont.caption(10)).foregroundStyle(Color(hex: 0x7A7B82))
                }
            }
            .clipped()
    }
}

/// Design-preview photo shown in empty footage frames.
/// Stock image used for layout only; set `enabled` to false (or remove the
/// file) before release unless it is licensed.
enum Placeholder {
    static let enabled = true
    static let photo: UIImage? = enabled ? UIImage(named: "placeholder-athlete.jpg") : nil
}

/// Renders the graphics for a scene at a time, using the same renderer as export.
struct OverlayCanvas: View {
    let scene: OverlayScene
    let time: Double

    var body: some View {
        Canvas { context, size in
            context.withCGContext { cg in
                OverlayRenderer(canvasSize: size).draw(scene, at: time, in: cg)
            }
        }
        .allowsHitTesting(false)
    }
}

/// A static 9:16 preview of graphics on a plain frame (library, templates, thumbnails).
struct GraphicPreview: View {
    let scene: OverlayScene
    var time: Double = 0
    var body: some View {
        ZStack {
            Theme.frame
            OverlayCanvas(scene: scene, time: time)
        }
        .aspectRatio(9.0 / 16.0, contentMode: .fit)
    }
}

/// Generates and caches a thumbnail for a clip.
struct ClipThumbnail: View {
    let url: URL?
    @State private var image: UIImage?

    var body: some View {
        Theme.frame
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .clipped()
        .task(id: url) {
            guard let url else { return }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 400, height: 400)
            if let cg = try? await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image {
                image = UIImage(cgImage: cg)
            }
        }
    }
}

