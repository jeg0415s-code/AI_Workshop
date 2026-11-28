import Foundation

// MARK: - 시드 DB (Data/*.json) 모델
// 원본: AI_Workshop/Data/*.json ("약물 및 물품 정리" 세션). 기준값은 코드에 하드코딩하지 않는다.

enum RiskLevel: String, Codable, CaseIterable, Comparable {
    case low, moderate, high

    var rank: Int {
        switch self {
        case .low: 0
        case .moderate: 1
        case .high: 2
        }
    }

    static func < (a: RiskLevel, b: RiskLevel) -> Bool { a.rank < b.rank }

    /// 앱 표시 이름 (안전/주의/위험)
    var displayName: String {
        switch self {
        case .low: "안전"
        case .moderate: "주의"
        case .high: "위험"
        }
    }

    /// 엔진(Python) 라벨 — 알림 제목 호환용
    var engineLabel: String {
        switch self {
        case .low: "낮음"
        case .moderate: "보통"
        case .high: "높음"
        }
    }
}

struct SeverityLevel: Codable, Identifiable, Hashable {
    let level: Int
    let code: String
    let nameKo: String
    let ginaStep: Int
    let alertGroup: String
    let symptomDescription: String
    let controllerSummary: String?
    let relieverSummary: String?
    var id: Int { level }
}

struct MedicationCategory: Codable, Identifiable, Hashable {
    let code: String
    let nameKo: String
    let role: String
    let description: String
    let form: String
    let carryPolicy: String
    let reminderType: String
    var id: String { code }

    var formIcon: String {
        switch form {
        case "oral": "pills.fill"
        case "injection": "syringe.fill"
        case "nasal_spray": "drop.fill"
        default: "lungs.fill"
        }
    }

    var formName: String {
        switch form {
        case "mdi": "흡입기(분무형)"
        case "dpi": "흡입기(건조분말)"
        case "soft_mist": "흡입기(미스트)"
        case "oral": "먹는 약"
        case "injection": "주사"
        case "nasal_spray": "코 스프레이"
        default: "흡입기"
        }
    }
}

struct Medication: Codable, Identifiable, Hashable {
    let id: String
    let categoryCode: String
    let ingredientKo: String
    let ingredientEn: String
    let brandExamples: [String]

    var displayName: String { brandExamples.first ?? ingredientKo }
}

struct WeatherCondition: Codable, Identifiable, Hashable {
    let code: String
    let nameKo: String
    let effect: String
    let seasonNote: String?
    let dataSource: String
    var id: String { code }
}

struct WeatherRule: Codable, Identifiable, Hashable {
    let id: String
    let conditionCode: String
    let metric: String
    let `operator`: String
    let valueMin: Double?
    let valueMax: Double?
    let valueText: String?
    let riskLevel: RiskLevel
    let labelKo: String
}

struct RiskAggregation: Codable, Hashable {
    let escalateWhenModerateConditionsGte: Int
    let defaultWhenNoneMatched: RiskLevel
}

struct Item: Codable, Identifiable, Hashable {
    let id: String
    let nameKo: String
    let purpose: String
    let alwaysCarry: Bool
    let minSeverity: Int
    let requiresFlag: String?
    let linkedMedCategories: [String]?
    let minRiskLevel: String
    let conditions: [String]

    var minRiskRank: Int {
        switch minRiskLevel {
        case "moderate": 1
        case "high": 2
        default: 0
        }
    }
}

struct AlertMatrixCell: Codable, Identifiable, Hashable {
    let id: String
    let alertGroup: String
    let riskLevel: RiskLevel
    let sendAlert: Bool
    let adviceKo: String?
    let notifyGuardian: Bool
    let promptPef: Bool
    let items: [String]
}

struct AlertSchedule: Codable, Hashable {
    let code: String
    let nameKo: String
    let templateKo: String
}

struct ActionZone: Codable, Hashable {
    let code: String
    let nameKo: String
    let signs: [String]
    let action: String
    let callEmergency: Bool
}

// MARK: - 로더

final class RuleData {
    static let shared = RuleData.load()

    let severity: [Int: SeverityLevel]
    let severityLevels: [SeverityLevel]
    let medCategories: [String: MedicationCategory]
    let medCategoryList: [MedicationCategory]
    let medications: [Medication]
    let conditions: [String: WeatherCondition]
    let rules: [WeatherRule]
    let aggregation: RiskAggregation
    let items: [Item]
    let itemsById: [String: Item]
    let matrix: [String: AlertMatrixCell]   // key: "group_risk"
    let schedules: [String: AlertSchedule]
    let actionZones: [ActionZone]

    init(severityLevels: [SeverityLevel], categories: [MedicationCategory], medications: [Medication],
         conditions: [WeatherCondition], rules: [WeatherRule], aggregation: RiskAggregation,
         items: [Item], matrix: [AlertMatrixCell], schedules: [AlertSchedule], zones: [ActionZone]) {
        self.severityLevels = severityLevels.sorted { $0.level < $1.level }
        self.severity = Dictionary(uniqueKeysWithValues: severityLevels.map { ($0.level, $0) })
        self.medCategoryList = categories
        self.medCategories = Dictionary(uniqueKeysWithValues: categories.map { ($0.code, $0) })
        self.medications = medications
        self.conditions = Dictionary(uniqueKeysWithValues: conditions.map { ($0.code, $0) })
        self.rules = rules
        self.aggregation = aggregation
        self.items = items
        self.itemsById = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        self.matrix = Dictionary(uniqueKeysWithValues: matrix.map { ("\($0.alertGroup)_\($0.riskLevel.rawValue)", $0) })
        self.schedules = Dictionary(uniqueKeysWithValues: schedules.map { ($0.code, $0) })
        self.actionZones = zones
    }

    func cell(group: String, risk: RiskLevel) -> AlertMatrixCell? {
        matrix["\(group)_\(risk.rawValue)"]
    }

    func categoryName(_ code: String) -> String {
        medCategories[code]?.nameKo ?? code
    }

    static func load(bundle: Bundle = .main) -> RuleData {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        func read<T: Decodable>(_ name: String, as type: T.Type) -> T {
            let candidates = [bundle, Bundle(for: RuleData.self)]
            for b in candidates {
                if let url = b.url(forResource: name, withExtension: "json"),
                   let data = try? Data(contentsOf: url) {
                    do {
                        return try decoder.decode(T.self, from: data)
                    } catch {
                        fatalError("\(name).json 파싱 실패: \(error)")
                    }
                }
            }
            fatalError("\(name).json 을 번들에서 찾을 수 없습니다")
        }

        struct SevFile: Decodable { let severityLevels: [SeverityLevel] }
        struct MedFile: Decodable { let medicationCategories: [MedicationCategory]; let medications: [Medication] }
        struct WeatherFile: Decodable { let riskAggregation: RiskAggregation; let weatherConditions: [WeatherCondition]; let weatherRules: [WeatherRule] }
        struct ItemFile: Decodable { let items: [Item] }
        struct MatrixFile: Decodable { let alertMatrix: [AlertMatrixCell]; let alertSchedules: [AlertSchedule] }
        struct ZoneFile: Decodable { let actionZones: [ActionZone] }

        let sev = read("severity_levels", as: SevFile.self)
        let med = read("medications", as: MedFile.self)
        let wr = read("weather_rules", as: WeatherFile.self)
        let it = read("items", as: ItemFile.self)
        let am = read("alert_matrix", as: MatrixFile.self)
        let az = read("action_zones", as: ZoneFile.self)

        return RuleData(severityLevels: sev.severityLevels, categories: med.medicationCategories,
                        medications: med.medications, conditions: wr.weatherConditions, rules: wr.weatherRules,
                        aggregation: wr.riskAggregation, items: it.items, matrix: am.alertMatrix,
                        schedules: am.alertSchedules, zones: az.actionZones)
    }
}
