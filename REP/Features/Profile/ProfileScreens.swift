import SwiftUI
import PhotosUI
import UserNotifications
import MessageUI

/// Settings pages under Profile.
enum SettingsPage: String, Hashable {
    case account, membership, preferences, notifications, help, bug, terms, privacy
}

/// Where support email goes. Change here when there's a support inbox.
enum Support {
    static let email = "ob@olivierboulais.ca"
}

// MARK: - Profile photo

extension Session {
    static var photoURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("profile-photo.jpg")
    }
    var photo: UIImage? { UIImage(contentsOfFile: Self.photoURL.path) }

    var memberSince: Date {
        if let d = UserDefaults.standard.object(forKey: "rep.memberSince") as? Date { return d }
        let now = Date()
        UserDefaults.standard.set(now, forKey: "rep.memberSince")
        return now
    }

    var signInMethod: String {
        switch account {
        case "apple": return "Apple"
        case "google": return "Google"
        default: return "Email code"
        }
    }
}

/// Round profile picture, falling back to initials.
struct Avatar: View {
    @Environment(Session.self) private var session
    var size: CGFloat = 32
    var version = 0

    var body: some View {
        Group {
            if let img = session.photo {
                Image(uiImage: img).resizable().scaledToFill()
            } else if !session.name.isEmpty {
                ZStack {
                    Circle().fill(Theme.strength)
                    Text(String(session.name.prefix(1)).uppercased()).font(AppFont.ui(size * 0.45)).foregroundStyle(Theme.ink)
                }
            } else {
                Image(uiImage: BundleMedia.image("avatar-orb1", "png") ?? UIImage()).resizable().scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .contentShape(Circle())
        .id(version)
    }
}

// MARK: - Profile

struct ProfileScreen: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store
    @State private var photoItem: PhotosPickerItem?
    @State private var photoVersion = 0
    @State private var editingName = false
    @State private var newName = ""
    @State private var confirmLogout = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TopBar(title: "Profile") { app.pop() }.padding(.horizontal, -14)

                HStack(spacing: 16) {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Avatar(size: 72, version: photoVersion)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill").font(.system(size: 11))
                                    .foregroundStyle(Theme.ink).padding(6).background(Theme.cream, in: Circle())
                            }
                    }
                    .accessibilityLabel("Change profile photo")
                    VStack(alignment: .leading, spacing: 4) {
                        Button { newName = session.name; editingName = true } label: {
                            HStack(spacing: 6) {
                                Text(session.name.isEmpty ? "Add your name" : session.name).font(AppFont.ui(24, .light))
                                Image(systemName: "pencil").font(.system(size: 14)).foregroundStyle(Theme.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        Text(session.email ?? "Signed in with \(session.signInMethod)").font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                    }
                    Spacer()
                }
                .padding(.top, 8)

                HStack(spacing: 10) {
                    stat("\(store.published.count)", "Videos")
                    stat("\(store.attempts.count)", "Challenges")
                    stat("Free", "Plan")
                }
                .padding(.top, 24)

                group("Account") {
                    row("person.crop.circle", "Account info") { app.push(.settings(.account)) }
                    row("star", "Membership", detail: Pro.shared.isPro ? "Pro" : "Free") { app.push(.settings(.membership)) }
                }
                group("App") {
                    row("slider.horizontal.3", "Preferences") { app.push(.settings(.preferences)) }
                    row("bell", "Notifications") { app.push(.settings(.notifications)) }
                }
                group("Support") {
                    row("questionmark.circle", "Help & support") { app.push(.settings(.help)) }
                    row("ladybug", "Report a bug") { app.push(.settings(.bug)) }
                    row("doc.text", "Terms & conditions") { app.push(.settings(.terms)) }
                    row("hand.raised", "Privacy policy") { app.push(.settings(.privacy)) }
                }

                Button { confirmLogout = true } label: {
                    Text("Log out").font(AppFont.ui(17)).foregroundStyle(Theme.record)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .overlay(Capsule().stroke(Theme.rule))
                }
                .buttonStyle(.plain)
                .padding(.top, 28)

                Text("REP \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
                    .font(AppFont.ui(12)).foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity).padding(.top, 16)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .bareScreen()
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data),
                   let jpg = img.preparingThumbnail(of: CGSize(width: 400, height: 400))?.jpegData(compressionQuality: 0.85) {
                    try? jpg.write(to: Session.photoURL, options: .atomic)
                    photoVersion += 1
                    app.say("Photo updated")
                }
                photoItem = nil
            }
        }
        .alert("Your name", isPresented: $editingName) {
            TextField("First name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { session.name = String(n.prefix(24)) }
            }
        } message: { Text("Shown on challenges you send.") }
        .confirmationDialog("Log out of REP?", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("Log out", role: .destructive) {
                Task { await Backend.shared.signOut() }
                session.signOut()
                app.popToRoot()
                app.phase = .intro
            }
        } message: { Text("Your videos stay on this phone. Challenges you shared stay on the scoreboard.") }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(AppFont.mono(22, light: true))
            Text(label.uppercased()).font(AppFont.ui(11)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 14))
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.uppercased()).font(AppFont.ui(12)).foregroundStyle(Theme.secondary).padding(.bottom, 8)
            VStack(spacing: 0) { content() }
                .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 16))
        }
        .padding(.top, 28)
    }
}

/// One tappable settings row.
func row(_ icon: String, _ title: String, detail: String? = nil, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 17, weight: .light)).frame(width: 24)
            Text(title).font(AppFont.ui(16))
            Spacer()
            if let detail { Text(detail).font(AppFont.ui(15)).foregroundStyle(Theme.secondary) }
            Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.secondary)
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 16)
        .frame(height: 54)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
}

// MARK: - Settings pages

struct SettingsScreen: View {
    let page: SettingsPage
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 0) {
            TopBar(title: title) { app.pop() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch page {
                    case .account: AccountPage()
                    case .membership: MembershipPage()
                    case .preferences: PreferencesPage()
                    case .notifications: NotificationsPage()
                    case .help: HelpPage()
                    case .bug: BugPage()
                    case .terms: LegalPage(text: Legal.terms)
                    case .privacy: LegalPage(text: Legal.privacy)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .bareScreen()
    }

    private var title: String {
        switch page {
        case .account: return "Account info"
        case .membership: return "Membership"
        case .preferences: return "Preferences"
        case .notifications: return "Notifications"
        case .help: return "Help & support"
        case .bug: return "Report a bug"
        case .terms: return "Terms & conditions"
        case .privacy: return "Privacy policy"
        }
    }
}

private func card<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 0) { content() }
        .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 16))
}

private func infoRow(_ label: String, _ value: String) -> some View {
    HStack {
        Text(label).font(AppFont.ui(16)).foregroundStyle(Theme.secondary)
        Spacer()
        Text(value).font(AppFont.ui(16)).foregroundStyle(Theme.text).multilineTextAlignment(.trailing)
    }
    .padding(.horizontal, 16).frame(minHeight: 52)
}

private func note(_ text: String) -> some View {
    Text(text).font(AppFont.ui(14)).foregroundStyle(Theme.secondary).padding(.horizontal, 4).padding(.top, 10)
        .fixedSize(horizontal: false, vertical: true)
}

struct AccountPage: View {
    @Environment(Session.self) private var session
    @Environment(AppModel.self) private var app
    @Environment(ProjectStore.self) private var store
    @Environment(TemplateShelf.self) private var shelf
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            card {
                infoRow("Name", session.name.isEmpty ? "—" : session.name)
                Rule().padding(.leading, 16)
                infoRow("Email", session.email ?? "—")
                Rule().padding(.leading, 16)
                infoRow("Signed in with", session.signInMethod)
                Rule().padding(.leading, 16)
                infoRow("Member since", session.memberSince.formatted(date: .abbreviated, time: .omitted))
            }
            .padding(.top, 8)

            Text("PASSWORD").font(AppFont.ui(12)).foregroundStyle(Theme.secondary).padding(.top, 28).padding(.bottom, 8)
            card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("No password to remember").font(AppFont.ui(16))
                    Text(session.account == "apple" || session.account == "google"
                         ? "You sign in with \(session.signInMethod). To recover access, recover that account."
                         : "REP signs you in with a one-time code sent to your email. Lost access to that email? Contact support and we'll help you move your account.")
                        .font(AppFont.ui(14)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }

            Button { confirmDelete = true } label: {
                Text("Delete account and data").font(AppFont.ui(16)).foregroundStyle(Theme.record)
                    .frame(maxWidth: .infinity, minHeight: 52).overlay(Capsule().stroke(Theme.rule))
            }
            .buttonStyle(.plain)
            .padding(.top, 32)
            note("Removes your account, and the results and videos you shared in challenges, from REP's server, and your profile, videos, drafts, templates and challenge history from this phone. Videos you saved to Photos stay there.")
        }
        .confirmationDialog("Delete your account and everything in REP?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) {
                // Server first (your results, videos and account), then this phone.
                Task { try? await Backend.shared.deleteAccount() }
                for p in store.projects { store.media.delete("made-\(p.id.uuidString).mp4") }
                store.clearAll()
                for t in shelf.items { shelf.delete(t) }
                try? FileManager.default.removeItem(at: Session.photoURL)
                session.name = ""
                session.signOut()
                app.popToRoot()
                app.phase = .intro
            }
        } message: { Text("This can't be undone.") }
    }
}

struct MembershipPage: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var restoring = false
    private var pro: Pro { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            card {
                VStack(alignment: .leading, spacing: 6) {
                    Text("CURRENT PLAN").font(AppFont.ui(11)).foregroundStyle(Theme.secondary)
                    Text(pro.isPro ? "REP Pro" : "Free").font(AppFont.ui(28, .light))
                    Text(pro.isPro ? "Unlimited videos, every style, clean videos and templates."
                                   : "2 videos to try REP, challenges included. Answering a friend's challenge is always free.")
                        .font(AppFont.ui(14)).foregroundStyle(Theme.secondary)
                }
                .padding(16)
            }
            .padding(.top, 8)
            Text(pro.isPro ? "INCLUDED" : "REP PRO").font(AppFont.ui(12)).foregroundStyle(Theme.secondary).padding(.top, 28).padding(.bottom, 8)
            card {
                ForEach(Pro.perks, id: \.text) { perk in
                    HStack(spacing: 12) {
                        Image(systemName: perk.icon).font(.system(size: 14, weight: .light)).frame(width: 20)
                        Text(perk.text).font(AppFont.ui(16))
                        Spacer()
                    }
                    .padding(.horizontal, 16).frame(height: 48)
                }
            }
            VStack(spacing: 10) {
                if pro.isPro {
                    OutlineButton(title: "Manage subscription") {
                        if let url = URL(string: "https://apps.apple.com/account/subscriptions") { openURL(url) }
                    }
                } else if pro.isAvailable {
                    CreamButton(title: "Try REP Pro free") { app.offerPro(.membership) }
                }
                if pro.isAvailable {
                    Button(restoring ? "Restoring…" : "Restore purchases") {
                        Task {
                            restoring = true
                            let found = (try? await pro.restore()) == true
                            restoring = false
                            app.say(found ? "REP Pro restored" : "No REP Pro subscription on this Apple ID")
                        }
                    }
                    .font(AppFont.ui(15)).foregroundStyle(Theme.secondary).buttonStyle(.plain)
                }
            }
            .padding(.top, 20)
            if !pro.isAvailable {
                note("Pro isn't on sale in this test build. Everything is unlocked while REP is in testing.")
            }
        }
    }
}

struct PreferencesPage: View {
    @AppStorage("rep.pref.weightUnit") private var weightUnit = "lb"
    @AppStorage("rep.pref.style") private var style = "quiet"
    @AppStorage("rep.pref.keepSound") private var keepSound = true
    @AppStorage("rep.pref.autoCount") private var autoCount = true
    @AppStorage("rep.pref.haptics") private var haptics = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            card {
                HStack {
                    Text("Weight unit").font(AppFont.ui(16))
                    Spacer()
                    Chip(title: "kg", selected: weightUnit == "kg", small: true) { weightUnit = "kg" }
                    Chip(title: "lb", selected: weightUnit == "lb", small: true) { weightUnit = "lb" }
                }
                .padding(.horizontal, 16).frame(height: 54)
                Rule().padding(.leading, 16)
                HStack {
                    Text("Default style").font(AppFont.ui(16))
                    Spacer()
                    Chip(title: "Quiet", selected: style == "quiet", small: true) { style = "quiet" }
                    Chip(title: "Ring", selected: style == "ring", small: true) { style = "ring" }
                }
                .padding(.horizontal, 16).frame(height: 54)
            }
            .padding(.top, 8)
            card {
                toggle("Count reps automatically", $autoCount)
                Rule().padding(.leading, 16)
                toggle("Keep the clip's sound", $keepSound)
                Rule().padding(.leading, 16)
                toggle("Haptics", $haptics)
            }
            .padding(.top, 16)
        }
    }

    private func toggle(_ title: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) { Text(title).font(AppFont.ui(16)) }
            .tint(Theme.cream)
            .padding(.horizontal, 16).frame(height: 54)
    }
}

struct NotificationsPage: View {
    @AppStorage("rep.notify.reminder") private var reminder = false
    @AppStorage("rep.notify.reminderTime") private var reminderTime: Double = 18 * 3600
    @AppStorage("rep.notify.challenges") private var challenges = true
    @State private var denied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            card {
                Toggle(isOn: Binding(get: { reminder }, set: { setReminder($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Training reminder").font(AppFont.ui(16))
                        Text("A nudge to film a set, once a day.").font(AppFont.ui(13)).foregroundStyle(Theme.secondary)
                    }
                }
                .tint(Theme.cream).padding(.horizontal, 16).frame(minHeight: 64)
                if reminder {
                    Rule().padding(.leading, 16)
                    DatePicker("Time", selection: Binding(
                        get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(reminderTime) },
                        set: { reminderTime = $0.timeIntervalSince(Calendar.current.startOfDay(for: $0)); schedule() }),
                               displayedComponents: .hourAndMinute)
                        .font(AppFont.ui(16)).padding(.horizontal, 16).frame(height: 54)
                }
                Rule().padding(.leading, 16)
                Toggle(isOn: $challenges) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Challenge replies").font(AppFont.ui(16))
                        Text("When a friend answers your challenge. Arrives with accounts.").font(AppFont.ui(13)).foregroundStyle(Theme.secondary)
                    }
                }
                .tint(Theme.cream).padding(.horizontal, 16).frame(minHeight: 64)
                .disabled(true)
            }
            .padding(.top, 8)
            if denied {
                note("Notifications are off for REP. Turn them on in the Settings app.")
                Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    .font(AppFont.ui(15)).foregroundStyle(Theme.text).buttonStyle(.plain).padding(.top, 8).padding(.leading, 4)
            }
        }
    }

    private func setReminder(_ on: Bool) {
        if !on {
            reminder = false
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rep.reminder"])
            return
        }
        Task {
            let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            await MainActor.run {
                denied = !ok
                reminder = ok
                if ok { schedule() }
            }
        }
    }

    private func schedule() {
        let c = UNMutableNotificationContent()
        c.title = "Time to train"
        c.body = "Film a set and put your number on it."
        var when = DateComponents()
        when.hour = Int(reminderTime) / 3600
        when.minute = (Int(reminderTime) % 3600) / 60
        let req = UNNotificationRequest(identifier: "rep.reminder", content: c,
                                        trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true))
        UNUserNotificationCenter.current().add(req)
    }
}

struct HelpPage: View {
    @State private var open: String?
    private let faqs: [(String, String)] = [
        ("How does REP count my reps?", "Your phone looks at your body's position in each frame and finds the movement that repeats. Nothing leaves your phone. You can always change the number."),
        ("The count is wrong. What helps?", "Film your whole body, side on, with the phone still. Good light helps. Then adjust the number with − and + in step 2."),
        ("Where are my videos?", "Finished videos are in Your videos on Home. Tap Save video to put a copy in Photos."),
        ("How do challenges work?", "Make a video, tap Challenge a friend and send the link. Your friend pastes it on the Challenges tab, films their attempt, and sends theirs back. Results are self-reported."),
        ("Why is there a REP mark on my video?", "Free videos carry a small REP mark. REP Pro will remove it."),
        ("How many videos can I make for free?", "2, and they can be challenges. Your first one gets everything in Pro. Answering a friend's challenge is always free. Publishing a video again after an edit doesn't count twice. REP Pro is unlimited."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            card {
                ForEach(faqs, id: \.0) { q, a in
                    VStack(alignment: .leading, spacing: 8) {
                        Button { withAnimation { open = open == q ? nil : q } } label: {
                            HStack {
                                Text(q).font(AppFont.ui(16)).multilineTextAlignment(.leading)
                                Spacer()
                                Image(systemName: open == q ? "minus" : "plus").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if open == q { Text(a).font(AppFont.ui(14)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
                    }
                    .padding(16)
                    if q != faqs.last?.0 { Rule().padding(.leading, 16) }
                }
            }
            .padding(.top, 8)
            CreamButton(title: "Email support", systemImage: "envelope") {
                if let u = URL(string: "mailto:\(Support.email)?subject=REP%20help") { UIApplication.shared.open(u) }
            }
            .padding(.top, 24)
        }
    }
}

struct BugPage: View {
    @Environment(AppModel.self) private var app
    @State private var text = ""
    @State private var mail = false

    private var details: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        var sys = utsname(); uname(&sys)
        let model = withUnsafePointer(to: &sys.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }
        return "REP \(v) (\(b)) · iOS \(UIDevice.current.systemVersion) · \(model)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What happened?").font(AppFont.ui(22, .light)).padding(.top, 8)
            TextEditor(text: $text)
                .font(AppFont.ui(16))
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 180)
                .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("What you tapped, what you expected, what you saw.").font(AppFont.ui(16)).foregroundStyle(Theme.secondary)
                            .padding(16).allowsHitTesting(false)
                    }
                }
            Text(details).font(AppFont.mono(12)).foregroundStyle(Theme.secondary)
            CreamButton(title: "Send report") {
                if MFMailComposeViewController.canSendMail() { mail = true }
                else if let u = URL(string: "mailto:\(Support.email)?subject=REP%20bug&body=\((text + "\n\n" + details).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                    UIApplication.shared.open(u)
                }
            }
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.4 : 1)
            note("In TestFlight you can also take a screenshot and tap Share Beta Feedback.")
        }
        .sheet(isPresented: $mail) {
            MailView(to: Support.email, subject: "REP bug", body: text + "\n\n" + details) { sent in
                mail = false
                if sent { text = ""; app.say("Thanks, report sent") }
            }
            .ignoresSafeArea()
        }
    }
}

struct MailView: UIViewControllerRepresentable {
    let to: String, subject: String, body: String
    let done: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.setToRecipients([to]); vc.setSubject(subject); vc.setMessageBody(body, isHTML: false)
        vc.mailComposeDelegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let done: (Bool) -> Void
        init(done: @escaping (Bool) -> Void) { self.done = done }
        func mailComposeController(_ c: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            done(result == .sent)
        }
    }
}

struct LegalPage: View {
    let text: String
    var body: some View {
        Text(text)
            .font(AppFont.ui(15))
            .foregroundStyle(Theme.soft)
            .lineSpacing(4)
            .padding(.top, 8)
            .textSelection(.enabled)
    }
}

/// Plain-language drafts. Have them reviewed before the public launch.
enum Legal {
    static let terms = """
    Last updated: December 2026 · Draft

    REP is a tool for turning your training clips into videos with your numbers on them.

    Your content. Your clips and videos stay yours. REP makes them on your phone and uploads only the videos you send in a challenge.

    Using REP. Use REP for lawful purposes. Only film and share people who agreed to it. Don't use REP to mislead anyone about a result.

    Training safely. REP isn't medical or coaching advice. Challenges are optional; go at your own pace and stop if anything hurts.

    Challenges. Results in challenges are self-reported. REP doesn't verify them.

    REP Pro. A subscription through the App Store, with a free week on the yearly plan. It renews automatically until you cancel in Settings › Apple ID › Subscriptions, at least 24 hours before the renewal date. Payment and refunds are handled by Apple.

    What you share. You own your videos. By sending one in a challenge you let REP store it and show it to the people in that challenge. Only share videos of yourself or of people who agreed to it. No nudity, harassment, hate, violence or anything illegal: REP has zero tolerance for it, removes reported content within 24 hours and closes the accounts that post it.

    Testing. REP is in testing. Features may change, and it may have bugs. It's provided as it is, without warranties.

    Ending. You can stop using REP and delete your data at any time in Profile › Account info.

    Contact. \(Support.email)
    """

    static let privacy = """
    Last updated: December 2026 · Draft

    The short version: your training stays on your phone, except what you share in a challenge.

    What stays on your phone. Your clips, drafts, templates and profile photo. Rep counting and video making happen on the device.

    Your account. When you sign up, REP keeps your account (from Apple or your email address) and the name you choose on its server, run by Supabase. You can also send a challenge without signing up; REP then uses a guest account with no name or email.

    Challenges. When you send or take on a challenge, your result, your name and a 720p copy of that challenge's video go to REP's server. Only the people taking part in that challenge can see them. Videos you don't use in a challenge are never uploaded.

    Challenge links. A link holds the challenge, your result and your first name. Anyone with the link can read those, but only people taking part can see the videos.

    Reporting and blocking. You can report a challenge video or block a person from its scoreboard. Reports are reviewed, and blocked people's results and videos are hidden from you.

    Purchases. Apple handles payment for REP Pro. REP uses RevenueCat to know whether you have Pro: it gets your REP account ID and your purchase history, never your card details.

    What REP doesn't collect. No health data, no contacts, no location, no advertising identifiers. REP has no ads and doesn't sell data.

    Camera, microphone and Photos. Used only when you film a set, pick a clip or save a video.

    Deleting your data. Profile › Account info › Delete account and data removes your account, results and challenge videos from the server, and everything REP stored on this phone.

    Contact. \(Support.email)
    """
}
