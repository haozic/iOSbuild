import SwiftUI
import UIKit
import UserNotifications

@MainActor
final class NewIssueReminder: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NewIssueReminder()
    static let preferenceKey = "newIssueReminderState.v1"
    @Published private(set) var state = NewIssueReminderState()
    @Published private(set) var authorization: UNAuthorizationStatus?
    @Published private(set) var busy = false
    @Published private(set) var deliveryProblem = false

    private let defaults = UserDefaults.standard
    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        if let data = defaults.data(forKey: Self.preferenceKey),
           let saved = try? JSONDecoder().decode(NewIssueReminderState.self, from: data) {
            state = saved
        }
        // iOS normally suppresses a local notification banner when the app is
        // foregrounded. Only notifications scheduled by this reader use it.
        center.delegate = self
    }

    var permitted: Bool {
        switch authorization {
        case .authorized, .provisional, .ephemeral: return true
        default: return false
        }
    }

    func optedIn(_ id: String) -> Bool { state.selected.contains(id) }

    func enabledCount(in shelf: String) -> Int {
        let ids = Set(shelf.split(separator: ",").map(String.init))
        return Publication.allCases.filter { ids.contains($0.id) && optedIn($0.id) }.count
    }

    func summary(in shelf: String) -> String {
        let count = enabledCount(in: shelf)
        guard count > 0 else { return "已关闭" }
        if authorization == .denied { return "系统通知已关闭" }
        return "\(count) 种刊物"
    }

    func refreshAuthorization() async {
        authorization = await center.notificationSettings().authorizationStatus
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) { defaults.set(data, forKey: Self.preferenceKey) }
    }

    private func isEligible(_ id: String) -> Bool {
        let shelf = defaults.string(forKey:"sources") ?? allSources
        return shelf.split(separator: ",").contains(where: { $0 == id }) &&
            Publication.allCases.contains(where: { $0.id == id })
    }

    /// Called solely by a user's explicit per-source toggle. Never request
    /// authorization when the app launches, refreshes a feed or enters settings.
    func setEnabled(_ source: Publication, enabled: Bool) async {
        guard !busy else { return }
        if !enabled {
            state.set(source.id, enabled: false)
            save()
            await cancelPending(source.id)
            return
        }
        guard isEligible(source.id) else { return }
        busy = true
        defer { busy = false }
        await refreshAuthorization()
        if authorization == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            await refreshAuthorization()
        }
        guard permitted, isEligible(source.id) else { return }
        let latest = source.managedRevision.flatMap { NewIssueStamp(latest: $0.latest, kind: source.kind) }
        state.set(source.id, enabled: true, latest: latest)
        save()
        deliveryProblem = false
    }

    private func cancelPending(_ id: String) async {
        let prefix = "new-issue-" + id + "-"
        let requests = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: requests.filter { $0.identifier.hasPrefix(prefix) }.map(\.identifier))
    }

    /// Invoked only after the publication store accepts a freshly downloaded
    /// manifest. Local notifications are not a remote/server push subscription.
    func observe(_ registry: ManagedSourceManifest) async {
        guard !state.selected.isEmpty else { return }
        await refreshAuthorization()
        let shelf = Set((defaults.string(forKey: "sources") ?? allSources).split(separator: ",").map(String.init))
        let current = registry.sources.compactMap { row -> NewIssueAnnouncement? in
            guard row.iosEnabled, shelf.contains(row.id), let revision = row.revision?.value,
                  let stamp = NewIssueStamp(latest: revision.latest, kind: row.kind) else { return nil }
            return NewIssueAnnouncement(sourceID: row.id, title: row.name, kind: row.kind, stamp: stamp)
        }
        let old = state
        let announcements = state.observe(current, permitted: permitted)
        if state != old { save() } // persist before scheduling for at-most-once prompting
        // If the administrator hid a source or the user removed it from their
        // shelf, remove any immediate requests still waiting to be delivered.
        let currentIDs = Set(current.map(\.sourceID))
        for id in old.selected where !currentIDs.contains(id) { await cancelPending(id) }
        guard permitted, !announcements.isEmpty else { return }
        deliveryProblem = false
        for issue in announcements {
            guard optedIn(issue.sourceID), isEligible(issue.sourceID) else { continue }
            let content = UNMutableNotificationContent()
            content.title = "《\(issue.title)》已更新"
            content.body = issue.label + "，打开知更助手查看目录。"
            content.sound = .default
            content.userInfo = ["sourceID": issue.sourceID, "year": issue.stamp.year, "issue": issue.stamp.number]
            do {
                try await center.add(UNNotificationRequest(identifier: issue.identifier, content: content, trigger: nil))
            } catch {
                deliveryProblem = true
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        if notification.request.identifier.hasPrefix("new-issue-") {
            completionHandler([.banner, .list, .sound])
        } else {
            completionHandler([])
        }
    }
}

struct NewIssueReminderPage: View {
    @EnvironmentObject private var registry: PublicationDatesStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @ObservedObject private var reminders = NewIssueReminder.shared
    @AppStorage("sources") private var sources = allSources
    @AppStorage("newBadges") private var badges = true
    @AppStorage("disabledNewBadgeSources") private var disabledBadges = ""
    @State private var checking = false

    private var journals: [Publication] { Publication.allCases.filter { enabled(sources, $0) } }

    private func badgeBinding(_ id: String) -> Binding<Bool> {
        Binding(get: {
            !disabledBadges.split(separator: ",").contains(where: { $0 == id })
        }, set: { enabled in
            var ids = Set(disabledBadges.split(separator: ",").map(String.init))
            if enabled { ids.remove(id) } else { ids.insert(id) }
            disabledBadges = ids.sorted().joined(separator: ",")
        })
    }

    var body: some View {
        List {
            Section {
                Toggle("显示新刊标记", isOn: $badges)
                ForEach(journals) { source in
                    Toggle(source.name, isOn: badgeBinding(source.id)).disabled(!badges)
                }
                if journals.isEmpty { Text("暂无书架阅读源").foregroundStyle(.secondary) }
            } header: { Text("首页新刊标记") }
              footer: { Text("仅在书架显示「新一期」，不发送系统通知。") }

            Section {
                ForEach(journals) { source in
                    Toggle(isOn: Binding(get: { reminders.optedIn(source.id) }, set: { value in
                        Task { await reminders.setEnabled(source, enabled: value) }
                    })) {
                        Text(source.name)
                    }.disabled(reminders.busy)
                        .accessibilityIdentifier("new-issue-notification-" + source.id)
                }
                if journals.isEmpty { Text("暂无书架阅读源").foregroundStyle(.secondary) }
                if reminders.authorization == .denied {
                    Button("开启系统通知") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                }
                if reminders.deliveryProblem { Text("本次通知未能安排，请检查系统通知设置。").font(.footnote).foregroundStyle(.secondary) }
            } header: { Text("系统通知") }
              footer: { Text("按刊物订阅，发现下一期后发送本地通知。目前仅在应用打开或手动检查更新时检测新刊；不支持应用关闭时的远程推送。") }

            Section {
                Button {
                    Task {
                        checking = true
                        await registry.refresh(force: true)
                        await reminders.refreshAuthorization()
                        checking = false
                    }
                } label: {
                    HStack {
                        Label("检查新刊更新", systemImage: "arrow.clockwise")
                        Spacer()
                        if checking { ProgressView() }
                    }
                }.disabled(checking || reminders.busy)
            }
        }
        .navigationTitle("新刊提醒")
        .task(id: phase) {
            if phase == .active {
                await reminders.refreshAuthorization()
                await registry.refresh()
            }
        }
        .refreshable { await registry.refresh(force: true) }
    }
}
