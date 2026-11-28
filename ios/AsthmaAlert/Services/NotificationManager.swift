import Foundation
import UserNotifications

/// 로컬 알림 (프롬프트 §4). 서버 푸시 없음.
enum NotificationManager {
    static let categoryOnce = "ALERT_ONCE"
    static let categoryRepeat = "ALERT_REPEAT"
    static let actionMute = "MUTE_TODAY"
    static let actionDetail = "OPEN_DETAIL"
    static let idPrefix = "alert-"
    /// iOS 예약 한도 64개 중 확인·경고용 여유분을 남긴다
    static let maxPending = 60

    static var center: UNUserNotificationCenter { .current() }

    static func registerCategories() {
        let detail = UNNotificationAction(identifier: actionDetail, title: "자세히 보기", options: [.foreground])
        let mute = UNNotificationAction(identifier: actionMute, title: "챙겼어요 · 오늘 알림 해제", options: [])
        let once = UNNotificationCategory(identifier: categoryOnce, actions: [detail], intentIdentifiers: [], options: [])
        let rep = UNNotificationCategory(identifier: categoryRepeat, actions: [mute, detail], intentIdentifiers: [], options: [])
        center.setNotificationCategories([once, rep])
    }

    static func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    static func id(date: String, minute: Int) -> String {
        "\(idPrefix)\(date.replacingOccurrences(of: "-", with: ""))-\(String(format: "%02d%02d", minute / 60, minute % 60))"
    }

    struct Planned: Equatable {
        let id: String
        let date: String
        let minute: Int
        let title: String
        let body: String
        let category: String
    }

    /// 예약 계획 계산 (순수 함수 — 테스트 가능)
    static func plan(results: [DayResult], settings: AlertSettings, demo: DemoSettings, now: Date = Date()) -> [Planned] {
        guard settings.enabled else { return [] }
        let cal = DateFmt.calendar
        let today = DateFmt.todayString(now)
        let nowMinute = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        var out: [Planned] = []

        for r in results {
            let date = r.forecastDate
            guard date >= today else { continue }
            // 알림은 그날 울리므로 항상 "오늘" 기준 문구
            let main = MessageBuilder.main(r, dayLabel: "오늘")
            let day = settings.schedule(for: date)
            let demoNow = demo.unlocked && demo.oneMinuteInterval && settings.mode == .repeat && date == today
            // 꺼진 요일은 건너뜀 (시연 1분 주기는 예외)
            if !day.enabled && !demoNow { continue }

            switch settings.mode {
            case .once:
                let m = day.onceMinute
                if date == today && m <= nowMinute { continue }
                out.append(Planned(id: id(date: date, minute: m), date: date, minute: m,
                                   title: main.title, body: main.body, category: categoryOnce))

            case .repeat:
                if settings.isMuted(on: date) { continue }
                var times: [Int]
                if demo.unlocked && demo.oneMinuteInterval && date == today {
                    // 시연: 지금부터 1분마다
                    times = Array((nowMinute + 1)...(min(nowMinute + 30, 23 * 60 + 59)))
                } else if demo.unlocked && demo.oneMinuteInterval {
                    continue
                } else {
                    times = settings.repeatTimes(day)
                }
                if r.riskLevel == .low { times = Array(times.prefix(1)) }   // 안전한 날은 첫 알림 1회만
                for (k, m) in times.enumerated() {
                    if date == today && m <= nowMinute { continue }
                    let msg = (k == 0 || r.riskLevel == .low) ? main : MessageBuilder.reminder(r)
                    out.append(Planned(id: id(date: date, minute: m), date: date, minute: m,
                                       title: msg.title, body: msg.body, category: categoryRepeat))
                }
            }
            if out.count >= maxPending { break }
        }
        return Array(out.prefix(maxPending))
    }

    static func reschedule(results: [DayResult], settings: AlertSettings, demo: DemoSettings) async -> Int {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)

        let planned = plan(results: results, settings: settings, demo: demo)
        for p in planned {
            let content = UNMutableNotificationContent()
            content.title = p.title
            content.body = p.body
            content.sound = .default
            content.categoryIdentifier = p.category
            content.threadIdentifier = p.date
            content.userInfo = ["date": p.date]
            content.interruptionLevel = .active
            guard let day = DateFmt.day.date(from: p.date) else { continue }
            var comps = DateFmt.calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = p.minute / 60
            comps.minute = p.minute % 60
            comps.timeZone = DateFmt.seoul
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: p.id, content: content, trigger: trigger))
        }
        return planned.count
    }

    /// 해당 날짜의 남은 예약 알림 취소 (오늘 알림 해제)
    static func cancel(date: String) async -> Int {
        let prefix = "\(idPrefix)\(date.replacingOccurrences(of: "-", with: ""))-"
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        return ids.count
    }

    static func pendingCount(date: String) async -> Int {
        let prefix = "\(idPrefix)\(date.replacingOccurrences(of: "-", with: ""))-"
        return await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }.count
    }

    /// 즉시(몇 초 뒤) 알림
    static func sendNow(id: String, title: String, body: String, date: String, after seconds: TimeInterval = 1,
                        silent: Bool = false, category: String? = nil) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = silent ? nil : .default
        content.interruptionLevel = silent ? .passive : .active
        content.userInfo = ["date": date]
        if let category { content.categoryIdentifier = category }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, seconds), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
