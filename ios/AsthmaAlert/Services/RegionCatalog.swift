import Foundation
import CoreLocation

/// 지역 정보 (프롬프트 §2-2). 위경도에서 각 API용 코드를 계산한다.
struct RegionInfo: Hashable {
    let region: SavedRegion
    let gridNx: Int
    let gridNy: Int
    let midLandRegId: String
    let midTempRegId: String
    let airForecastArea: String     // 에어코리아 예보 권역명 (서울, 경기남부, 영동 ...)
    let airSidoName: String         // 에어코리아 시도명 (서울, 경기, 강원 ...)
    let pollenAreaNos: [String]     // 꽃가루 지역 코드 후보 (신/구 코드)
}

struct CatalogRegion: Codable, Hashable {
    let sido: String
    let sigungu: String
    let lat: Double
    let lon: Double

    var saved: SavedRegion {
        SavedRegion(name: sigungu.isEmpty ? sido : "\(sido) \(sigungu)", sido: sido, sigungu: sigungu, lat: lat, lon: lon)
    }
}

enum RegionCatalog {
    static let all: [CatalogRegion] = {
        guard let url = Bundle.main.url(forResource: "regions", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([CatalogRegion].self, from: data) else { return [] }
        return list
    }()

    static let defaultRegion = SavedRegion(name: "서울특별시 중구", sido: "서울특별시", sigungu: "중구", lat: 37.564, lon: 126.998)

    static func nearest(lat: Double, lon: Double) -> CatalogRegion? {
        all.min { distance2($0.lat, $0.lon, lat, lon) < distance2($1.lat, $1.lon, lat, lon) }
    }

    /// 한국 영역 안인지 (대략)
    static func isInKorea(lat: Double, lon: Double) -> Bool {
        (33.0...38.7).contains(lat) && (124.5...131.0).contains(lon)
    }

    private static func distance2(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        let dx = (b - d) * cos(a * .pi / 180)
        let dy = a - c
        return dx * dx + dy * dy
    }

    // MARK: 검색 (초성 포함)

    static func search(_ query: String) -> [CatalogRegion] {
        let q = query.replacingOccurrences(of: " ", with: "")
        guard !q.isEmpty else { return [] }
        let isChosungQuery = q.unicodeScalars.allSatisfy { Hangul.chosungSet.contains($0) }
        return all.filter { r in
            let full = (r.sido + r.sigungu).replacingOccurrences(of: " ", with: "")
            let short = Hangul.shortSido(r.sido) + r.sigungu
            if isChosungQuery {
                return Hangul.chosung(r.sigungu).hasPrefix(q) || Hangul.chosung(full).contains(q)
            }
            return full.contains(q) || short.contains(q)
        }
        .prefix(30)
        .map { $0 }
    }

    // MARK: 코드 계산

    static func info(for region: SavedRegion) -> RegionInfo {
        let (nx, ny) = KMAGrid.toGrid(lat: region.lat, lon: region.lon)
        let shortSido = Hangul.shortSido(region.sido)
        return RegionInfo(
            region: region,
            gridNx: nx, gridNy: ny,
            midLandRegId: midLandRegId(sido: shortSido, lon: region.lon),
            midTempRegId: nearestMidTemp(lat: region.lat, lon: region.lon),
            airForecastArea: airForecastArea(sido: shortSido, lat: region.lat, lon: region.lon),
            airSidoName: shortSido,
            pollenAreaNos: pollenCodes(sido: shortSido))
    }

    static func midLandRegId(sido: String, lon: Double) -> String {
        switch sido {
        case "서울", "인천", "경기": "11B00000"
        case "강원": lon >= 128.4 ? "11D20000" : "11D10000"
        case "대전", "세종", "충남": "11C20000"
        case "충북": "11C10000"
        case "광주", "전남": "11F20000"
        case "전북": "11F10000"
        case "대구", "경북": "11H10000"
        case "부산", "울산", "경남": "11H20000"
        case "제주": "11G00000"
        default: "11B00000"
        }
    }

    /// 중기기온 예보 대표 도시
    static let midTempCities: [(id: String, lat: Double, lon: Double)] = [
        ("11B10101", 37.57, 126.98),  // 서울
        ("11B20201", 37.46, 126.71),  // 인천
        ("11B20601", 37.26, 127.03),  // 수원
        ("11D10301", 37.88, 127.73),  // 춘천
        ("11D10401", 37.34, 127.92),  // 원주
        ("11D20501", 37.75, 128.88),  // 강릉
        ("11C20401", 36.35, 127.38),  // 대전
        ("11C20404", 36.48, 127.29),  // 세종
        ("11C20301", 36.81, 127.11),  // 천안
        ("11C10301", 36.64, 127.49),  // 청주
        ("11F10201", 35.82, 127.15),  // 전주
        ("11F20501", 35.16, 126.85),  // 광주
        ("21F20801", 34.81, 126.39),  // 목포
        ("11F20401", 34.76, 127.66),  // 여수
        ("11H10701", 35.87, 128.60),  // 대구
        ("11H10501", 36.57, 128.73),  // 안동
        ("11H10201", 36.02, 129.34),  // 포항
        ("11H20201", 35.18, 129.08),  // 부산
        ("11H20101", 35.54, 129.31),  // 울산
        ("11H20301", 35.23, 128.68),  // 창원
        ("11G00201", 33.50, 126.53),  // 제주
        ("11G00401", 33.25, 126.56),  // 서귀포
    ]

    static func nearestMidTemp(lat: Double, lon: Double) -> String {
        midTempCities.min { distance2($0.lat, $0.lon, lat, lon) < distance2($1.lat, $1.lon, lat, lon) }?.id ?? "11B10101"
    }

    static func airForecastArea(sido: String, lat: Double, lon: Double) -> String {
        switch sido {
        case "경기": lat >= 37.65 ? "경기북부" : "경기남부"
        case "강원": lon >= 128.4 ? "영동" : "영서"
        default: sido
        }
    }

    static func pollenCodes(sido: String) -> [String] {
        let map: [String: [String]] = [
            "서울": ["1100000000"], "부산": ["2600000000"], "대구": ["2700000000"], "인천": ["2800000000"],
            "광주": ["2900000000"], "대전": ["3000000000"], "울산": ["3100000000"], "세종": ["3611000000", "3600000000"],
            "경기": ["4100000000"], "강원": ["5100000000", "4200000000"], "충북": ["4300000000"], "충남": ["4400000000"],
            "전북": ["5200000000", "4500000000"], "전남": ["4600000000"], "경북": ["4700000000"], "경남": ["4800000000"],
            "제주": ["5000000000"],
        ]
        return map[sido] ?? ["1100000000"]
    }
}

// MARK: - 기상청 격자 변환 (LCC, 기상청 공개 공식)

enum KMAGrid {
    static func toGrid(lat: Double, lon: Double) -> (Int, Int) {
        let RE = 6371.00877, GRID = 5.0, SLAT1 = 30.0, SLAT2 = 60.0, OLON = 126.0, OLAT = 38.0
        let XO = 43.0, YO = 136.0
        let DEGRAD = Double.pi / 180.0

        let re = RE / GRID
        let slat1 = SLAT1 * DEGRAD, slat2 = SLAT2 * DEGRAD
        let olon = OLON * DEGRAD, olat = OLAT * DEGRAD

        var sn = tan(.pi * 0.25 + slat2 * 0.5) / tan(.pi * 0.25 + slat1 * 0.5)
        sn = log(cos(slat1) / cos(slat2)) / log(sn)
        var sf = tan(.pi * 0.25 + slat1 * 0.5)
        sf = pow(sf, sn) * cos(slat1) / sn
        var ro = tan(.pi * 0.25 + olat * 0.5)
        ro = re * sf / pow(ro, sn)

        var ra = tan(.pi * 0.25 + lat * DEGRAD * 0.5)
        ra = re * sf / pow(ra, sn)
        var theta = lon * DEGRAD - olon
        if theta > .pi { theta -= 2.0 * .pi }
        if theta < -.pi { theta += 2.0 * .pi }
        theta *= sn

        let x = Int(floor(ra * sin(theta) + XO + 0.5))
        let y = Int(floor(ro - ra * cos(theta) + YO + 0.5))
        return (x, y)
    }
}

// MARK: - 한글 유틸

enum Hangul {
    static let chosungList: [Character] = ["ㄱ","ㄲ","ㄴ","ㄷ","ㄸ","ㄹ","ㅁ","ㅂ","ㅃ","ㅅ","ㅆ","ㅇ","ㅈ","ㅉ","ㅊ","ㅋ","ㅌ","ㅍ","ㅎ"]
    static let chosungSet: Set<Unicode.Scalar> = Set(chosungList.flatMap { $0.unicodeScalars })

    static func chosung(_ s: String) -> String {
        String(s.map { ch -> Character in
            guard let v = ch.unicodeScalars.first?.value, (0xAC00...0xD7A3).contains(v) else { return ch }
            return chosungList[Int((v - 0xAC00) / 588)]
        })
    }

    static func shortSido(_ sido: String) -> String {
        let map: [String: String] = [
            "서울특별시": "서울", "부산광역시": "부산", "대구광역시": "대구", "인천광역시": "인천",
            "광주광역시": "광주", "대전광역시": "대전", "울산광역시": "울산", "세종특별자치시": "세종",
            "경기도": "경기", "강원특별자치도": "강원", "강원도": "강원", "충청북도": "충북", "충청남도": "충남",
            "전북특별자치도": "전북", "전라북도": "전북", "전라남도": "전남", "경상북도": "경북", "경상남도": "경남",
            "제주특별자치도": "제주",
        ]
        if let m = map[sido] { return m }
        for (k, v) in map where sido.hasPrefix(String(k.prefix(2))) { return v }
        return sido
    }
}
