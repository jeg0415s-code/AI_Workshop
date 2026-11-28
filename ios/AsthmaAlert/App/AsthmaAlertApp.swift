import SwiftUI
import UserNotifications
import BackgroundTasks

@main
struct AsthmaAlertApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var app = AppState.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, app.s.onboardingDone {
                Task { await app.bootstrap() }
            }
            if phase == .background {
                AppDelegate.scheduleRefresh()
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let refreshTaskId = "kr.aiworkshop.asthmaalert.refresh"

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        NotificationManager.registerCategories()
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshTaskId, using: nil) { task in
            Self.handleRefresh(task as! BGAppRefreshTask)
        }
        return true
    }

    // MARK: 백그라운드 갱신 (§2-4)

    static func scheduleRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshTaskId)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 3 * 3600)
        try? BGTaskScheduler.shared.submit(req)
    }

    static func handleRefresh(_ task: BGAppRefreshTask) {
        scheduleRefresh()
        let work = Task { @MainActor in
            let app = AppState.shared
            if app.s.onboardingDone {
                await app.refresh(force: true)
            }
            task.setTaskCompleted(success: true)
        }
        task.expirationHandler = { work.cancel() }
    }

    // MARK: 알림

    /// 앱을 보고 있을 때도 배너·소리로 표시
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let date = info["date"] as? String ?? DateFmt.todayString()
        let action = response.actionIdentifier
        let id = response.notification.request.identifier
        await MainActor.run {
            let app = AppState.shared
            if let i = app.s.alertLog.firstIndex(where: { $0.id == id }) {
                app.s.alertLog[i].openedAt = Date()
            }
        }
        switch action {
        case NotificationManager.actionMute:
            await AppState.shared.muteToday(fromNotification: true)
        case NotificationManager.actionDetail, UNNotificationDefaultActionIdentifier:
            await MainActor.run { AppState.shared.deepLinkDate = date }
        default:
            break
        }
    }
}
