import SwiftUI

struct HomeScreen: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppModel.self) private var app
    @Environment(Session.self) private var session
    @State private var startingSample = false

    var body: some View {
        Group {
            if store.allVideos.isEmpty { firstTime } else { regular }
        }
        .bareScreen()
    }

    // MARK: First time

    private var firstTime: some View {
        ZStack {
            FillImage(image: BundleMedia.image("home-backdrop")).ignoresSafeArea().opacity(0.55)
            LinearGradient(colors: [.black.opacity(0.2), .black.opacity(0.95)], startPoint: .top, endPoint: .center).ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    Text("Make your first video").font(AppFont.ui(36, .light)).padding(.top, 36)
                    Text("Pick a clip of a set. We'll count it and put your number on it.")
                        .font(AppFont.ui(17)).foregroundStyle(Theme.soft).padding(.top, 10)
                    LoopingVideo(url: BundleMedia.url("howto", "mp4"))
                        .aspectRatio(9 / 16, contentMode: .fit)
                        .frame(maxHeight: 340)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 26)
                    CreamButton(title: "Start a video", systemImage: "plus") { app.startNewVideo() }
                        .padding(.top, 26)
                    Button(startingSample ? "Opening…" : "No clip? Try this one") { Task { await trySample() } }
                        .font(AppFont.ui(16)).foregroundStyle(Theme.soft).buttonStyle(.plain)
                        .frame(maxWidth: .infinity).padding(.top, 16)
                    challengesRow.padding(.top, 40)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 120)
            }
        }
    }

    private func trySample() async {
        guard !startingSample else { return }
        startingSample = true
        defer { startingSample = false }
        guard let asset = try? await store.copyBundledClip("sample-ropes") else { app.say("Couldn't open the sample"); return }
        let p = store.newVideo(asset: asset, result: RepResult(exercise: "Battle ropes", value: 30, unit: .sec))
        app.detectOnOpen.insert(p.id)
        app.push(.studio(p.id))
    }

    // MARK: Regular

    private var regular: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.horizontal, 18)
                if let hero = store.published.first ?? store.allVideos.first {
                    Button { open(hero) } label: {
                        ZStack(alignment: .bottomLeading) {
                            LoopingVideo(url: store.url(for: hero))
                            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(hero.publishedAt == nil ? "LATEST DRAFT" : "LATEST VIDEO").font(AppFont.ui(12)).foregroundStyle(Theme.soft)
                                Text(hero.result.map { "\($0.exercise) · \($0.summary)" } ?? hero.name).font(AppFont.ui(22, .light))
                            }
                            .padding(18)
                        }
                        .frame(height: 440)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12).padding(.top, 16)
                }

                CreamButton(title: "Create video", systemImage: "plus") { app.startNewVideo() }
                    .padding(.horizontal, 12).padding(.top, 12)

                HStack(spacing: 10) {
                    tile("Drafts", count: store.unpublished.count, icon: "square.stack") { app.push(.drafts) }
                    tile("Templates", count: nil, icon: "square.on.square.dashed") { app.push(.templates) }
                }
                .padding(.horizontal, 12).padding(.top, 12)

                if !store.published.isEmpty {
                    SectionLabel(title: "Your videos", action: "All") { app.push(.drafts) }
                        .padding(.horizontal, 18).padding(.top, 34)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(store.published) { p in
                                Button { app.push(.watch(p.id)) } label: { VideoCard(project: p, width: 120) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                    .padding(.top, 14)
                }

                challengesRow.padding(.horizontal, 18).padding(.top, 44)
            }
            .padding(.bottom, 120)
        }
    }

    private func open(_ p: Project) {
        app.push(p.publishedAt == nil ? .studio(p.id) : .watch(p.id))
    }

    // MARK: Pieces

    private var header: some View {
        HStack {
            Text(session.greeting).font(AppFont.ui(17)).foregroundStyle(Theme.text)
            Spacer()
            Button { app.push(.search) } label: {
                Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .light)).foregroundStyle(Theme.text).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Search")
            Button { app.push(.profile) } label: { Avatar(size: 32) }
                .buttonStyle(.plain)
                .accessibilityLabel("Account")
        }
        .frame(height: 48)
    }

    private var challengesRow: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel(title: "Challenges", action: "All") { app.tab = .challenges }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(ChallengeItem.all.prefix(5)) { c in
                        Button { app.push(.challenge(c.id)) } label: { ChallengeCard(item: c, width: 150, height: 200) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func tile(_ title: String, count: Int?, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon).font(.system(size: 18, weight: .light))
                Text(title).font(AppFont.ui(16))
                Spacer()
                if let count, count > 0 { Text("\(count)").font(AppFont.mono(14)).foregroundStyle(Theme.secondary) }
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .frame(height: 58)
            .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Cards

struct VideoCard: View {
    let project: Project
    var width: CGFloat = 120
    @Environment(ProjectStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProjectThumb(url: store.url(for: project))
                .frame(width: width, height: width * 16 / 9)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(alignment: .topLeading) {
                    if project.publishedAt == nil {
                        Text("DRAFT").font(AppFont.ui(10)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(Theme.cream, in: Capsule()).padding(8)
                    }
                }
            Text(project.result?.exercise ?? project.name).font(AppFont.ui(14)).lineLimit(1)
            Text(project.result?.summary ?? "").font(AppFont.mono(12)).foregroundStyle(Theme.secondary)
        }
        .frame(width: width, alignment: .leading)
    }
}

struct ChallengeCard: View {
    let item: ChallengeItem
    var width: CGFloat? = 150
    var height: CGFloat = 200

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            FillImage(image: item.coverImage)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 4) {
                CategoryLabel(category: item.category)
                Text(item.name).font(AppFont.ui(19)).foregroundStyle(Theme.text)
                Text(item.metaShort).font(AppFont.ui(12)).foregroundStyle(Theme.soft)
            }
            .padding(12)
        }
        .frame(width: width, height: height)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Drafts

struct DraftsScreen: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppModel.self) private var app
    @State private var filter = "All"
    @State private var selecting = false
    @State private var selected: Set<UUID> = []
    @State private var confirmDelete = false

    private var items: [Project] {
        switch filter {
        case "Drafts": return store.unpublished
        case "Shared": return store.published
        default: return store.allVideos
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TopBar(title: selecting ? (selected.isEmpty ? "Select videos" : "\(selected.count) selected") : "Your videos",
                   trailing: items.isEmpty ? nil : (selecting ? "Cancel" : "Select"),
                   trailingAction: { selecting.toggle(); selected = [] }) { app.pop() }
            TextTabs(items: ["All", "Drafts", "Shared"], selection: $filter, size: 22)
                .padding(.horizontal, 18).padding(.top, 6)
                .onChange(of: filter) { _, _ in selected = [] }
            if items.isEmpty {
                Spacer()
                Text(filter == "Drafts" ? "No drafts. Everything's made." : "Nothing here yet.")
                    .font(AppFont.ui(16)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 18) {
                        ForEach(items) { p in
                            Button { tap(p) } label: {
                                GeometryReader { g in
                                    VideoCard(project: p, width: g.size.width)
                                        .overlay(alignment: .topTrailing) {
                                            if selecting {
                                                Image(systemName: selected.contains(p.id) ? "checkmark.circle.fill" : "circle")
                                                    .font(.system(size: 22))
                                                    .foregroundStyle(selected.contains(p.id) ? Theme.cream : .white.opacity(0.8))
                                                    .shadow(color: .black.opacity(0.5), radius: 3)
                                                    .padding(8)
                                            }
                                        }
                                        .opacity(selecting && !selected.contains(p.id) ? 0.6 : 1)
                                }
                                .aspectRatio(9 / 20, contentMode: .fit)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected.contains(p.id) ? .isSelected : [])
                            .contextMenu {
                                Button("Edit", systemImage: "slider.horizontal.3") { app.push(.studio(p.id)) }
                                Button("Select", systemImage: "checkmark.circle") { selecting = true; selected.insert(p.id) }
                                Button("Delete", systemImage: "trash", role: .destructive) { selected = [p.id]; confirmDelete = true }
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 110)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting {
                HStack(spacing: 10) {
                    OutlineButton(title: selected.count == items.count ? "Deselect all" : "Select all", height: 52) {
                        selected = selected.count == items.count ? [] : Set(items.map(\.id))
                    }
                    Button { confirmDelete = true } label: {
                        Label("Delete\(selected.isEmpty ? "" : " \(selected.count)")", systemImage: "trash")
                            .font(AppFont.ui(17)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Theme.record.opacity(selected.isEmpty ? 0.35 : 1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(selected.isEmpty)
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(Theme.background)
            }
        }
        .bareScreen()
        .confirmationDialog(selected.count == 1 ? "Delete this video?" : "Delete \(selected.count) videos?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                for p in store.projects where selected.contains(p.id) {
                    store.media.delete("made-\(p.id.uuidString).mp4")
                    store.delete(p)
                }
                app.say(selected.count == 1 ? "Video deleted" : "\(selected.count) videos deleted")
                selected = []
                selecting = false
            }
        } message: {
            Text("They're removed from REP. Copies saved to Photos stay there.")
        }
    }

    private func tap(_ p: Project) {
        if selecting {
            if selected.contains(p.id) { selected.remove(p.id) } else { selected.insert(p.id) }
        } else {
            app.push(p.publishedAt == nil ? .studio(p.id) : .watch(p.id))
        }
    }
}

// MARK: - Templates

struct TemplatesScreen: View {
    @Environment(TemplateShelf.self) private var shelf
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TopBar(title: "Templates") { app.pop() }
            if shelf.items.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Text("No templates yet").font(AppFont.ui(20, .light))
                    Text("When a video is ready, tap Save as template to reuse its look.")
                        .font(AppFont.ui(15)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 40).frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(shelf.items) { t in
                            Button { app.startNewVideo(purpose: .template(t.id)) } label: {
                                HStack(spacing: 14) {
                                    ZStack {
                                        Color(hex: 0x1C1C1C)
                                        LookOverlay(look: RepLook(style: t.look.style, color: t.look.color, x: 0.12, y: 0.3, scale: 1.6, labelMode: .none),
                                                    result: RepResult(exercise: "", value: 18, unit: .reps), time: 0)
                                    }
                                    .frame(width: 56, height: 100)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(t.name).font(AppFont.ui(17))
                                        Text("\(t.look.style.title) · \(t.look.colorName)").font(AppFont.ui(13)).foregroundStyle(Theme.secondary)
                                    }
                                    Spacer()
                                    Text("Use →").font(AppFont.ui(15)).foregroundStyle(Theme.soft)
                                }
                                .padding(12)
                                .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Delete", systemImage: "trash", role: .destructive) { shelf.delete(t) }
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
        .bareScreen()
    }
}

// MARK: - Search

struct SearchScreen: View {
    @Environment(ProjectStore.self) private var store
    @Environment(AppModel.self) private var app
    @State private var query = ""
    @FocusState private var focused: Bool

    private var q: String { query.trimmingCharacters(in: .whitespaces).lowercased() }
    private func match(_ s: String) -> Bool { q.isEmpty || s.lowercased().contains(q) }

    var body: some View {
        let drafts = store.unpublished.filter { match($0.result?.exercise ?? $0.name) }
        let videos = store.published.filter { match($0.result?.exercise ?? $0.name) }
        let challenges = ChallengeItem.all.filter { match($0.name) || match($0.category.rawValue) || match($0.focus) }

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary)
                    TextField("", text: $query, prompt: Text("Drafts, videos, challenges").foregroundStyle(Theme.secondary))
                        .font(AppFont.ui(17)).focused($focused).submitLabel(.search)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary) }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14).frame(height: 44)
                .background(Theme.sheet, in: Capsule())
                Button("Cancel") { app.pop() }.font(AppFont.ui(16)).foregroundStyle(Theme.text).buttonStyle(.plain)
            }
            .padding(.horizontal, 16).padding(.top, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if !videos.isEmpty { section("Videos", videos) }
                    if !drafts.isEmpty { section("Drafts", drafts) }
                    if !challenges.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionLabel(title: "Challenges")
                            ForEach(challenges) { c in
                                Button { app.push(.challenge(c.id)) } label: {
                                    HStack(spacing: 12) {
                                        FillImage(image: c.coverImage).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 10))
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(c.name).font(AppFont.ui(16))
                                            Text(c.meta).font(AppFont.ui(13)).foregroundStyle(Theme.secondary)
                                        }
                                        Spacer()
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if videos.isEmpty && drafts.isEmpty && challenges.isEmpty {
                        Text("Nothing matches “\(query)”.").font(AppFont.ui(16)).foregroundStyle(Theme.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 60)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 22).padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .bareScreen()
        .onAppear { focused = true }
    }

    private func section(_ title: String, _ items: [Project]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: title)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(items) { p in
                        Button { app.push(p.publishedAt == nil ? .studio(p.id) : .watch(p.id)) } label: { VideoCard(project: p, width: 104) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: - Watch

struct WatchScreen: View {
    let projectID: UUID
    @Environment(ProjectStore.self) private var store
    @Environment(AppModel.self) private var app

    var body: some View {
        let made = store.media.hasMade(projectID) ? store.media.madeURL(projectID) : nil
        let project = store.project(id: projectID)
        ZStack {
            Color.black.ignoresSafeArea()
            LoopingVideo(url: made ?? project.flatMap { store.url(for: $0) }, gravity: .resizeAspect, muted: false)
                .ignoresSafeArea()
            VStack {
                HStack {
                    BackArrow { app.pop() }
                    Spacer()
                }
                .padding(.horizontal, 14)
                Spacer()
                HStack(spacing: 0) {
                    if let made {
                        ShareLink(item: made) { action("square.and.arrow.up", "Share") }
                        Button { Task { await save(made) } } label: { action("arrow.down.to.line", "Save") }
                    }
                    Button { app.push(.ready(projectID)) } label: { action("flag", "Challenge") }
                    Button { app.push(.studio(projectID)) } label: { action("slider.horizontal.3", "Edit") }
                }
                .buttonStyle(.plain)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.horizontal, 24)
                .padding(.bottom, 10)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func action(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 20, weight: .light))
            Text(title).font(AppFont.ui(11))
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity)
    }

    private func save(_ url: URL) async {
        do {
            try await ExportService.saveToPhotos(url)
            app.say("Saved to Photos")
        } catch {
            app.say(error.localizedDescription)
        }
    }
}
