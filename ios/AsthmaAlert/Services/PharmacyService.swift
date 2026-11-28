import Foundation
import MapKit
import CoreLocation

struct Pharmacy: Identifiable, Hashable {
    let id: String
    let name: String
    let address: String
    let phone: String?
    let coordinate: CLLocationCoordinate2D
    var distanceM: Double
    /// 오늘 운영시간 (HHmm). nil 이면 정보 없음
    let start: String?
    let end: String?
    /// 운영시간이 시연용 가상 값인지 (공공데이터 키가 없을 때)
    let hoursAreMock: Bool

    static func == (a: Pharmacy, b: Pharmacy) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    func isOpen(at now: Date = Date()) -> Bool? {
        guard let s = start.flatMap(Int.init), let e = end.flatMap(Int.init) else { return nil }
        let cal = DateFmt.calendar
        let cur = cal.component(.hour, from: now) * 100 + cal.component(.minute, from: now)
        if e <= s { return cur >= s || cur < e }        // 자정 넘김
        return cur >= s && cur < e
    }

    var isNight: Bool { (end.flatMap(Int.init) ?? 0) >= 2200 || (end.flatMap(Int.init) ?? 9999) < 600 }

    var hoursText: String {
        guard let s = start, let e = end, s.count == 4, e.count == 4 else { return "운영시간 정보 없음" }
        return "\(s.prefix(2)):\(s.suffix(2)) ~ \(e.prefix(2)):\(e.suffix(2))"
    }

    var distanceText: String {
        distanceM < 1000 ? "\(Int(distanceM))m" : String(format: "%.1fkm", distanceM / 1000)
    }
}

enum StockLevel: String {
    case inStock = "in_stock", low, out

    var label: String {
        switch self {
        case .inStock: "재고 있음"
        case .low: "재고 적음"
        case .out: "재고 없음"
        }
    }

    var icon: String {
        switch self {
        case .inStock: "checkmark.circle.fill"
        case .low: "exclamationmark.circle.fill"
        case .out: "xmark.circle.fill"
        }
    }
}

enum PharmacyService {
    static let base = "https://apis.data.go.kr/B552657/ErmctInsttInfoInqireService/getParmacyLcinfoInqire"

    static func nearby(_ center: CLLocationCoordinate2D, radiusM: Double) async -> (list: [Pharmacy], source: String) {
        if APIClient.hasKey, let list = try? await fromPublicData(center), !list.isEmpty {
            return (list.filter { $0.distanceM <= radiusM }, "국립중앙의료원 (공공데이터포털)")
        }
        let list = await fromMapKit(center, radiusM: radiusM)
        return (list, "Apple 지도 · 운영시간은 시연용 가상 값")
    }

    // MARK: 공공데이터 (XML)

    static func fromPublicData(_ c: CLLocationCoordinate2D) async throws -> [Pharmacy] {
        let data = try await APIClient.data(base, [
            "WGS84_LON": String(c.longitude), "WGS84_LAT": String(c.latitude), "pageNo": "1", "numOfRows": "60",
        ])
        let rows = SimpleXMLItems.parse(data)
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        return rows.compactMap { r in
            guard let lat = r["latitude"].flatMap(Double.init), let lon = r["longitude"].flatMap(Double.init),
                  let name = r["dutyName"] else { return nil }
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            let dist = here.distance(from: CLLocation(latitude: lat, longitude: lon))
            return Pharmacy(id: r["hpid"] ?? "\(name)\(lat)", name: name, address: r["dutyAddr"] ?? "",
                            phone: r["dutyTel1"], coordinate: coord, distanceM: dist,
                            start: r["startTime"].map(pad4), end: r["endTime"].map(pad4), hoursAreMock: false)
        }
        .sorted { $0.distanceM < $1.distanceM }
    }

    private static func pad4(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.count == 3 ? "0" + t : t
    }

    // MARK: Apple 지도 (키 없을 때)

    static func fromMapKit(_ c: CLLocationCoordinate2D, radiusM: Double) async -> [Pharmacy] {
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = "약국"
        req.region = MKCoordinateRegion(center: c, latitudinalMeters: radiusM * 2.2, longitudinalMeters: radiusM * 2.2)
        req.resultTypes = .pointOfInterest
        guard let res = try? await MKLocalSearch(request: req).start() else { return [] }
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        let hours = MockStock.config.mockHours
        return res.mapItems.compactMap { item in
            let coord = item.placemark.coordinate
            let dist = here.distance(from: CLLocation(latitude: coord.latitude, longitude: coord.longitude))
            guard dist <= radiusM else { return nil }
            let name = item.name ?? "약국"
            let id = "\(name)-\(Int(coord.latitude * 10000))-\(Int(coord.longitude * 10000))"
            let h = hours.isEmpty ? nil : hours[MockStock.hash(id) % hours.count]
            return Pharmacy(id: id, name: name, address: item.placemark.title ?? "", phone: item.phoneNumber,
                            coordinate: coord, distanceM: dist, start: h?.start, end: h?.end, hoursAreMock: true)
        }
        .sorted { $0.distanceM < $1.distanceM }
    }
}

/// 시연용 가상 재고 (§5-6). 실제 재고와 무관하다.
enum MockStock {
    struct Config: Decodable {
        struct Hours: Decodable { let start: String; let end: String }
        let weights: [String: Int]
        let mockHours: [Hours]
    }

    static let config: Config = {
        let dec = JSONDecoder()
        dec.keyDecodingStrategy = .convertFromSnakeCase
        if let url = Bundle.main.url(forResource: "mock_pharmacy_stock", withExtension: "json"),
           let data = try? Data(contentsOf: url), let c = try? dec.decode(Config.self, from: data) {
            return c
        }
        return Config(weights: ["in_stock": 60, "low": 25, "out": 15], mockHours: [])
    }()

    /// 결정적 해시 (FNV-1a) — 앱을 다시 켜도 같은 결과
    static func hash(_ s: String) -> Int {
        var h: UInt64 = 1469598103934665603
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Int(h % 1_000_000)
    }

    static func level(pharmacyId: String, itemKey: String) -> StockLevel {
        let w = config.weights
        let a = w["in_stock"] ?? 60, b = w["low"] ?? 25, c = w["out"] ?? 15
        let v = hash(pharmacyId + "|" + itemKey) % max(1, a + b + c)
        if v < a { return .inStock }
        if v < a + b { return .low }
        return .out
    }
}

/// 공공데이터 XML 응답의 <item> 목록을 [태그: 값] 으로 단순 파싱
final class SimpleXMLItems: NSObject, XMLParserDelegate {
    private var rows: [[String: String]] = []
    private var current: [String: String]?
    private var text = ""

    static func parse(_ data: Data) -> [[String: String]] {
        let p = XMLParser(data: data)
        let d = SimpleXMLItems()
        p.delegate = d
        p.parse()
        return d.rows
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if name == "item" { current = [:] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "item" {
            if let c = current { rows.append(c) }
            current = nil
        } else if current != nil {
            current?[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = ""
    }
}
