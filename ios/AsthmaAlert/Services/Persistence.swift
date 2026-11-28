import Foundation

/// 보낸 알림 기록 (schema.sql alerts 구조)
struct AlertLog: Codable, Hashable, Identifiable {
    var id: String              // 알림 식별자
    var date: String
    var title: String
    var body: String
    var scheduledAt: Date
    var openedAt: Date?
    var checklistDone = false
    var mutedAt: Date?
}

/// 기기 안에만 저장되는 앱 전체 상태 (§7-1: 서버 전송 없음)
struct AppSnapshot: Codable {
    var onboardingDone = false
    var profile = UserProfile()
    var alert = AlertSettings()
    var demo = DemoSettings()
    var useCurrentLocation = true
    var homeRegion: SavedRegion = RegionCatalog.defaultRegion
    var favorites: [SavedRegion] = []
    var recents: [SavedRegion] = []
    var forecastCache: [String: ForecastBundle] = [:]
    /// 날짜별 체크한 물품 id
    var checks: [String: [String]] = [:]
    var alertLog: [AlertLog] = []
    /// 날짜별 위험도 기록 (캘린더의 지난 날 표시용)
    var riskHistory: [String: RiskLevel] = [:]
}

enum Persistence {
    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("app_state.json")
    }

    static func load() -> AppSnapshot {
        guard let data = try? Data(contentsOf: fileURL) else { return AppSnapshot() }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode(AppSnapshot.self, from: data)) ?? AppSnapshot()
    }

    static func save(_ s: AppSnapshot) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(s) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    static func wipe() {
        try? FileManager.default.removeItem(at: fileURL)
        UserDefaults.standard.removeObject(forKey: APIClient.keyDefaultsKey)
    }
}
