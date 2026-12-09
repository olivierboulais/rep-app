import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch app.phase {
            case .splash: SplashView()
            case .intro: IntroFlow()
            case .main: MainShell()
            }
            if let toast = app.toast {
                VStack {
                    Text(toast)
                        .font(AppFont.ui(14))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Theme.cream.opacity(0.96), in: Capsule())
                        .shadow(color: .black.opacity(0.5), radius: 12, y: 6)
                        .padding(.top, 8)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
                .accessibilityAddTraits(.isStaticText)
            }
        }
        .animation(.easeOut(duration: 0.2), value: app.toast)
    }
}

/// Tabs, pushed screens, the clip picker and the camera.
struct MainShell: View {
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store
    @Environment(TemplateShelf.self) private var shelf
    @State private var pickerItem: PhotosPickerItem?
    @State private var importing = false

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $app.path) {
            Group {
                switch app.tab {
                case .home: HomeScreen()
                case .challenges: ChallengesScreen()
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .studio(let id): StudioScreen(projectID: id)
                case .preview(let id): PreviewScreen(projectID: id)
                case .making(let id): MakingScreen(projectID: id)
                case .ready(let id): ReadyScreen(projectID: id)
                case .watch(let id): WatchScreen(projectID: id)
                case .drafts: DraftsScreen()
                case .templates: TemplatesScreen()
                case .search: SearchScreen()
                case .challenge(let id): ChallengeDetailScreen(challengeID: id)
                case .received: ReceivedScreen()
                case .attempt(let id): AttemptScreen(projectID: id)
                case .profile: ProfileScreen()
                case .settings(let page): SettingsScreen(page: page)
                case .newChallenge: NewChallengeScreen()
                }
            }
        }
        .overlay(alignment: .bottom) {
            if app.path.isEmpty { GlassTabBar().padding(.bottom, 8) }
        }
        .fullScreenCover(item: $app.paywall) { PaywallScreen(reason: $0) }
        .overlay {
            if importing {
                ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView().tint(Theme.cream)
                        Text("Adding your clip…").font(AppFont.ui(15))
                    }
                    .padding(28)
                    .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 20))
                }
            }
        }
        .photosPicker(isPresented: $app.picking, selection: $pickerItem, matching: .videos, preferredItemEncoding: .current)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil
            Task { await importPicked(item) }
        }
        .sheet(isPresented: $app.choosingSource) {
            SourceSheet()
                .presentationDetents([.height(268)])
        }
        .fullScreenCover(isPresented: $app.camera) {
            CameraCapture { url in
                app.camera = false
                guard let url else { app.pickPurpose = .plain; return }
                Task { await adopt(url: url) }
            }
            .ignoresSafeArea()
        }
    }

    private func importPicked(_ item: PhotosPickerItem) async {
        importing = true
        defer { importing = false }
        do {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else {
                app.say("That item isn't a video")
                return
            }
            await adopt(url: movie.url)
            try? FileManager.default.removeItem(at: movie.url)
        } catch {
            app.say("Couldn't add that clip")
        }
    }

    /// Copies a clip in and opens Studio, which counts reps first.
    private func adopt(url: URL) async {
        importing = true
        defer { importing = false }
        guard let asset = try? await store.media.adopt(url) else { app.say("Couldn't add that clip"); return }
        switch app.pickPurpose {
        case .attempt(let id):
            store.update(id) { $0.media = asset }
            app.detectOnOpen.insert(id)
            app.replaceTop(with: .studio(id))
        case .friendVideo(let entryID):
            ChallengeBoard.shared.attachVideo(entryID, file: asset.fileName)
            app.say("Video added")
        case .template(let tid):
            let last = UserDefaults.standard.string(forKey: "rep.lastExercise") ?? "Push-ups"
            let unit = ChallengeItem.defaultUnit(for: last)
            let p = store.newVideo(asset: asset, look: shelf.find(tid)?.look ?? RepLook(),
                                   result: RepResult(exercise: last, value: ChallengeItem.forExercise(last)?.target ?? 10, unit: unit))
            app.detectOnOpen.insert(p.id)
            app.push(.studio(p.id))
        case .plain:
            let last = UserDefaults.standard.string(forKey: "rep.lastExercise") ?? "Push-ups"
            let unit = ChallengeItem.defaultUnit(for: last)
            let p = store.newVideo(asset: asset, look: RepLook(style: UserDefaults.standard.string(forKey: "rep.pref.style") == "ring" ? .ring : .quiet),
                                   result: RepResult(exercise: last, value: ChallengeItem.forExercise(last)?.target ?? 10, unit: unit))
            app.detectOnOpen.insert(p.id)
            app.push(.studio(p.id))
        }
        app.pickPurpose = .plain
    }
}

/// Where the clip comes from: film it now or pick one.
struct SourceSheet: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        SheetChrome {
            Text("New video").font(AppFont.ui(22, .light)).padding(.bottom, 4)
            Text("Film your set or use a clip you already have.")
                .font(AppFont.ui(15)).foregroundStyle(Theme.secondary).padding(.bottom, 20)
            VStack(spacing: 10) {
                CreamButton(title: "Record", systemImage: "record.circle") { app.chooseSource(camera: true) }
                OutlineButton(title: "Choose from library", systemImage: "photo.on.rectangle") { app.chooseSource(camera: false) }
            }
        }
    }
}

/// Floating glass bar: Home · Create · Challenges.
struct GlassTabBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 6) {
            tab(.home, label: "Home") { TabGlyph.home }
            Button { app.startNewVideo() } label: {
                TabGlyph.create
                    .stroke(Theme.text, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    .frame(width: 24, height: 24)
                    .frame(width: 76, height: 50)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Make a video")
            tab(.challenges, label: "Challenges") { TabGlyph.flag }
        }
        .padding(.horizontal, 8)
        .frame(height: 62)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color(hex: 0x161616).opacity(0.62), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 16, y: 12)
    }

    /// Thin line icon; the current tab is bright with a dot under it.
    private func tab(_ t: AppModel.Tab, label: String, glyph: () -> TabGlyph) -> some View {
        let on = app.tab == t
        return Button { app.tab = t } label: {
            VStack(spacing: 6) {
                glyph()
                    .stroke(Theme.text.opacity(on ? 1 : 0.45), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    .frame(width: 22, height: 22)
                Circle().fill(Theme.text).frame(width: 4, height: 4).opacity(on ? 1 : 0)
            }
            .padding(.top, 8)
            .frame(width: 76, height: 50)
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The tab bar's own minimal line icons, drawn on a 24-point grid.
struct TabGlyph: Shape {
    let draw: (inout Path) -> Void

    func path(in rect: CGRect) -> Path {
        var p = Path()
        draw(&p)
        let s = min(rect.width, rect.height) / 24
        return p.applying(CGAffineTransform(scaleX: s, y: s)).offsetBy(dx: rect.minX, dy: rect.minY)
    }

    /// A roof and walls, open at the bottom centre for a doorway.
    static let home = TabGlyph { p in
        p.move(to: CGPoint(x: 9.5, y: 21))
        p.addLine(to: CGPoint(x: 4, y: 21))
        p.addLine(to: CGPoint(x: 4, y: 10.5))
        p.addLine(to: CGPoint(x: 12, y: 3.5))
        p.addLine(to: CGPoint(x: 20, y: 10.5))
        p.addLine(to: CGPoint(x: 20, y: 21))
        p.addLine(to: CGPoint(x: 14.5, y: 21))
        p.move(to: CGPoint(x: 9.5, y: 21))
        p.addLine(to: CGPoint(x: 9.5, y: 15.5))
        p.addLine(to: CGPoint(x: 14.5, y: 15.5))
        p.addLine(to: CGPoint(x: 14.5, y: 21))
    }

    /// A rounded square with a plus.
    static let create = TabGlyph { p in
        p.addRoundedRect(in: CGRect(x: 3, y: 3, width: 18, height: 18), cornerSize: CGSize(width: 6, height: 6))
        p.move(to: CGPoint(x: 12, y: 8)); p.addLine(to: CGPoint(x: 12, y: 16))
        p.move(to: CGPoint(x: 8, y: 12)); p.addLine(to: CGPoint(x: 16, y: 12))
    }

    /// A pole and a pennant.
    static let flag = TabGlyph { p in
        p.move(to: CGPoint(x: 6, y: 21.5)); p.addLine(to: CGPoint(x: 6, y: 3))
        p.move(to: CGPoint(x: 6, y: 4))
        p.addLine(to: CGPoint(x: 19, y: 8.5))
        p.addLine(to: CGPoint(x: 6, y: 13))
    }
}

/// Records a clip with the system camera.
struct CameraCapture: UIViewControllerRepresentable {
    let done: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
            // Media types must allow video before switching the camera to video,
            // or UIKit throws and the app closes.
            picker.mediaTypes = [UTType.movie.identifier]
            picker.cameraCaptureMode = .video
            picker.cameraDevice = .rear
        } else {
            picker.sourceType = .photoLibrary
            picker.mediaTypes = [UTType.movie.identifier]
        }
        picker.videoQuality = .typeHigh
        picker.videoMaximumDuration = 600
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (URL?) -> Void
        init(done: @escaping (URL?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.mediaURL] as? URL)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
