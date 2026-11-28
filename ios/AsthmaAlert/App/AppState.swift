import Foundation
import SwiftUI
import UserNotifications
import CoreLocation

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var s: AppSnapshot {
        didSet { Persistence.save(s) }
    }

    // 현재 화면 상태
    var currentRegion: SavedRegion
    var bundle: ForecastBundle?
    var results: [DayResult] = []
    var isLoading = false
    var errorMessage: String?
    var isOffline = false
    var notificationStatus: UNAuthorizationStatus = .notDetermined
    var pendingTodayCount = 0
    var toast: String?
    /// 알림의 [자세히 보기] → 날짜 상세로 이동
    var deepLinkDate: String? {
        didSet { if deepLinkDate != nil { tab = .home } }
    }
    /// 하단 탭
    var tab: AppTab = .home

    let data = RuleData.shared

    private init() {
        let snap = Persistence.load()
        self.s = snap
        self.currentRegion = snap.homeRegion
        if let cached = snap.forecastCache[snap.homeRegion.id] {
            self.bundle = cached
            self.results = Self.compute(cached, profile: snap.profile, demo: snap.demo)
        }
    }

    // MARK: 계산

    static func compute(_ bundle: ForecastBundle, profile: UserProfile, demo: DemoSettings) -> [DayResult] {
        let user = EngineUser(profile: profile)
        let today = DateFmt.todayString()
        return bundle.days
            .filter { $0.date >= today }
            .compactMap { fc in
                let forced = (demo.unlocked && fc.date == today) ? demo.forcedRisk : nil
                return try? RiskEngine.buildChecklist(user: user, forecast: fc, forcedRisk: forced)
            }
    }

    func recompute() {
        guard let b = bundle else { results = []; return }
        results = Self.compute(b, profile: s.profile, demo: s.demo)
        for r in results where r.forecastDate == DateFmt.todayString() {
            s.riskHistory[r.forecastDate] = r.riskLevel
        }
    }

    var today: DayResult? { results.first { $0.forecastDate == DateFmt.todayString() } ?? results.first }
    var todayForecast: DailyForecast? { bundle?.days.first { $0.date == DateFmt.todayString() } }

    func forecast(for date: String) -> DailyForecast? { bundle?.days.first { $0.date == date } }
    func result(for date: String) -> DayResult? { results.first { $0.forecastDate == date } }

    var usingMock: Bool { s.demo.useMockWeather || !APIClient.hasKey }

    // MARK: 지역·예보 갱신

    @ObservationIgnored private var bootstrapping = false

    func bootstrap() async {
        guard !bootstrapping else { return }
        bootstrapping = true
        defer { bootstrapping = false }
        notificationStatus = await NotificationManager.authorizationStatus()
        await resolveRegion()
        await refresh()
    }

    func resolveRegion() async {
        guard s.useCurrentLocation else {
            currentRegion = s.homeRegion
            return
        }
        let loc = LocationService.shared
        guard loc.isAuthorized, let l = await loc.currentLocation(), let r = await loc.region(for: l) else {
            currentRegion = s.homeRegion
            return
        }
        currentRegion = r
        s.homeRegion = r
    }

    func refresh(force: Bool = false) async {
        isLoading = true
        defer { isLoading = false }
        let prevTodayRisk = today?.riskLevel
        if let b = await loadBundle(for: currentRegion, force: force) {
            bundle = b
        }
        recompute()
        await afterResultsChanged(previousTodayRisk: prevTodayRisk)
    }

    /// 캐시 우선. 실패하면 캐시 → (키 없음/시연) 가짜 데이터.
    func loadBundle(for region: SavedRegion, force: Bool = false) async -> ForecastBundle? {
        let isCurrent = region.id == currentRegion.id
        func status(_ offline: Bool, _ message: String?) {
            guard isCurrent else { return }
            isOffline = offline
            errorMessage = message
        }
        let cached = s.forecastCache[region.id]
        if usingMock {
            status(false, nil)
            return MockForecasts.bundle(region: region, scenario: s.demo.scenario)
        }
        if !force, let c = cached, !c.isMock, Date().timeIntervalSince(c.fetchedAt) < 3600,
           c.days.first?.date == DateFmt.todayString() {
            status(false, nil)
            return c
        }
        do {
            let b = try await ForecastProvider.fetch(region: region)
            s.forecastCache[region.id] = b
            trimCache()
            status(false, nil)
            return b
        } catch {
            if let c = cached {
                status(true, "오프라인 · \(DateFmt.hm.string(from: c.fetchedAt)) 기준 예보예요")
                return c
            }
            status(true, "날씨 정보를 불러올 수 없어요 (\(error.localizedDescription))")
            return nil
        }
    }

    private func trimCache() {
        if s.forecastCache.count > 12 {
            let old = s.forecastCache.sorted { $0.value.fetchedAt < $1.value.fetchedAt }.prefix(s.forecastCache.count - 12)
            for (k, _) in old where k != s.homeRegion.id { s.forecastCache.removeValue(forKey: k) }
        }
    }

    func setAlertRegion(_ region: SavedRegion) async {
        s.useCurrentLocation = false
        s.homeRegion = region
        currentRegion = region
        await refresh(force: true)
        showToast("\(region.shortName) 기준으로 알려드릴게요")
    }

    func useCurrentLocation() async {
        s.useCurrentLocation = true
        await resolveRegion()
        await refresh(force: true)
    }

    // MARK: 알림

    func afterResultsChanged(previousTodayRisk: RiskLevel?) async {
        let todayStr = DateFmt.todayString()
        // 해제 후 위험 단계로 새로 상승 → 1회 경고 (§4-3 예외)
        if s.alert.mode == .repeat, s.alert.isMuted(on: todayStr),
           let now = today, now.riskLevel == .high,
           let prev = previousTodayRisk, prev < .high,
           s.alert.escalationSentDate != todayStr {
            let m = MessageBuilder.escalation(now)
            await NotificationManager.sendNow(id: "escalate-\(todayStr)", title: m.title, body: m.body, date: todayStr)
            s.alert.escalationSentDate = todayStr
        }
        await rescheduleNotifications()
    }

    func rescheduleNotifications() async {
        notificationStatus = await NotificationManager.authorizationStatus()
        guard notificationStatus == .authorized || notificationStatus == .provisional else {
            pendingTodayCount = 0
            return
        }
        _ = await NotificationManager.reschedule(results: results, settings: s.alert, demo: s.demo)
        let plan = NotificationManager.plan(results: results, settings: s.alert, demo: s.demo)
        for p in plan where !s.alertLog.contains(where: { $0.id == p.id }) {
            s.alertLog.append(AlertLog(id: p.id, date: p.date, title: p.title, body: p.body,
                                       scheduledAt: DateFmt.day.date(from: p.date) ?? Date()))
        }
        if s.alertLog.count > 300 { s.alertLog.removeFirst(s.alertLog.count - 300) }
        pendingTodayCount = await NotificationManager.pendingCount(date: DateFmt.todayString())
    }

    func requestNotificationPermission() async {
        _ = await NotificationManager.requestPermission()
        await rescheduleNotifications()
    }

    var isMutedToday: Bool { s.alert.isMuted(on: DateFmt.todayString()) }

    /// [챙겼어요 · 오늘 알림 해제]
    func muteToday(fromNotification: Bool = false) async {
        let todayStr = DateFmt.todayString()
        s.alert.mutedDate = todayStr
        let cancelled = await NotificationManager.cancel(date: todayStr)
        for i in s.alertLog.indices where s.alertLog[i].date == todayStr {
            s.alertLog[i].checklistDone = true
            s.alertLog[i].mutedAt = Date()
        }
        pendingTodayCount = 0
        let next = nextAlertText(after: todayStr)
        if fromNotification {
            await NotificationManager.sendNow(id: "muted-\(todayStr)", title: "오늘 알림을 껐어요 ✅",
                                              body: "남은 알림 \(cancelled)개를 취소했어요. \(next) 다시 알려드릴게요.",
                                              date: todayStr, silent: true)
        } else {
            showToast("오늘 남은 알림을 껐어요. \(next) 다시 알려드릴게요")
        }
    }

    /// 다음 알림이 울리는 요일·시각 문구 ("내일 09:00에", "월요일 08:00에")
    func nextAlertText(after date: String) -> String {
        let base = DateFmt.day.date(from: date) ?? Date()
        for n in 1...7 {
            let d = DateFmt.day.string(from: DateFmt.addDays(n, to: base))
            if let m = s.alert.firstMinute(on: d) {
                let label = n == 1 ? "내일" : "\(AlertSettings.weekdayNames[AlertSettings.weekdayIndex(d)])요일"
                return "\(label) \(AlertSettings.timeText(m))에"
            }
        }
        return "다음 알림 때"
    }

    var todaySchedule: DaySchedule { s.alert.schedule(for: DateFmt.todayString()) }

    func unmuteToday() async {
        s.alert.mutedDate = nil
        await rescheduleNotifications()
        showToast("오늘 남은 알림을 다시 켰어요")
    }

    func updateAlertSettings(_ new: AlertSettings) async {
        var n = new
        n.mutedDate = s.alert.mutedDate        // 해제 상태는 유지
        n.escalationSentDate = s.alert.escalationSentDate
        s.alert = n
        await rescheduleNotifications()
    }

    // MARK: 체크리스트

    func isChecked(_ item: String, date: String) -> Bool { s.checks[date]?.contains(item) ?? false }

    func toggleCheck(_ item: String, date: String) {
        var set = Set(s.checks[date] ?? [])
        if set.contains(item) { set.remove(item) } else { set.insert(item) }
        s.checks[date] = Array(set)
        // 오래된 기록 정리
        let cutoff = DateFmt.day.string(from: DateFmt.addDays(-30))
        s.checks = s.checks.filter { $0.key >= cutoff }
    }

    func allChecked(_ r: DayResult) -> Bool {
        !r.checklist.isEmpty && r.checklist.allSatisfy { isChecked($0.itemId, date: r.forecastDate) }
    }

    // MARK: 프로필

    func saveProfile(_ p: UserProfile) async {
        s.profile = p
        recompute()
        await rescheduleNotifications()
    }

    func completeOnboarding(profile: UserProfile, alert: AlertSettings) async {
        s.profile = profile
        s.alert = alert
        s.onboardingDone = true
        await bootstrap()
    }

    func updateDemo(_ d: DemoSettings) async {
        s.demo = d
        await refresh(force: true)
    }

    func wipeAll() {
        Persistence.wipe()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        s = AppSnapshot()
        bundle = nil
        results = []
        currentRegion = s.homeRegion
    }

    // MARK: 지역 즐겨찾기·최근

    func addRecent(_ r: SavedRegion) {
        s.recents.removeAll { $0.id == r.id }
        s.recents.insert(r, at: 0)
        if s.recents.count > 5 { s.recents = Array(s.recents.prefix(5)) }
    }

    func isFavorite(_ r: SavedRegion) -> Bool { s.favorites.contains { $0.id == r.id } }

    func toggleFavorite(_ r: SavedRegion) {
        if isFavorite(r) { s.favorites.removeAll { $0.id == r.id } } else { s.favorites.append(r) }
    }

    func showToast(_ text: String) {
        toast = text
        Task {
            try? await Task.sleep(for: .seconds(3))
            if self.toast == text { self.toast = nil }
        }
    }
}
