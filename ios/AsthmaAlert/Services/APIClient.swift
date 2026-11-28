import Foundation

enum APIError: LocalizedError {
    case noKey
    case badResponse(String)
    case service(String)
    case empty

    var errorDescription: String? {
        switch self {
        case .noKey: "공공데이터포털 인증키가 없어요"
        case .badResponse(let s): "응답을 읽을 수 없어요 (\(s))"
        case .service(let s): "서비스 오류: \(s)"
        case .empty: "데이터가 없어요"
        }
    }
}

/// 공공데이터포털(data.go.kr) 공통 클라이언트.
/// 인증키는 하나로 승인받은 모든 API에 쓸 수 있다.
enum APIClient {
    static let keyDefaultsKey = "dataGoKrServiceKey"

    /// 우선순위: 앱 안에서 입력한 키 → 번들 Secrets.plist
    static var serviceKey: String? {
        if let k = UserDefaults.standard.string(forKey: keyDefaultsKey)?.trimmingCharacters(in: .whitespacesAndNewlines), !k.isEmpty {
            return k
        }
        if let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
           let dict = NSDictionary(contentsOf: url),
           let k = dict["DATA_GO_KR_SERVICE_KEY"] as? String,
           !k.isEmpty, !k.hasPrefix("YOUR_") {
            return k
        }
        return nil
    }

    static var hasKey: Bool { serviceKey != nil }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 12
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    private static let queryAllowed: CharacterSet = {
        var s = CharacterSet.urlQueryAllowed
        s.remove(charactersIn: "+/=&?")
        return s
    }()

    static func url(_ base: String, _ params: [String: String]) throws -> URL {
        guard let key = serviceKey else { throw APIError.noKey }
        // 이미 인코딩된 키(Encoding 키)는 그대로, 디코딩 키는 인코딩
        let encodedKey = key.contains("%") ? key : (key.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? key)
        var parts = ["serviceKey=\(encodedKey)"]
        for (k, v) in params.sorted(by: { $0.key < $1.key }) {
            parts.append("\(k)=\(v.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? v)")
        }
        guard let url = URL(string: "\(base)?\(parts.joined(separator: "&"))") else {
            throw APIError.badResponse("URL")
        }
        return url
    }

    static func data(_ base: String, _ params: [String: String]) async throws -> Data {
        let (data, response) = try await session.data(from: url(base, params))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw APIError.service("HTTP \(http.statusCode)")
        }
        // 인증 실패 등은 JSON 요청에도 XML 로 돌아온다
        if let text = String(data: data.prefix(400), encoding: .utf8), text.contains("<OpenAPI_ServiceResponse") || text.contains("SERVICE_KEY") {
            let msg = text.range(of: "<returnAuthMsg>").flatMap { r in
                text[r.upperBound...].components(separatedBy: "<").first
            } ?? "인증키 확인 필요"
            throw APIError.service(msg)
        }
        return data
    }

    /// 공공데이터포털 표준 JSON: response.header.resultCode / response.body.items.item
    static func items(_ base: String, _ params: [String: String]) async throws -> [[String: Any]] {
        let d = try await data(base, params)
        guard let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            throw APIError.badResponse(String(data: d.prefix(120), encoding: .utf8) ?? "?")
        }
        let response = (root["response"] as? [String: Any]) ?? root
        if let header = response["header"] as? [String: Any],
           let code = header["resultCode"] as? String, code != "00" {
            if code == "03" { throw APIError.empty }   // NO_DATA
            throw APIError.service("\(code) \(header["resultMsg"] as? String ?? "")")
        }
        guard let body = response["body"] as? [String: Any] else { throw APIError.empty }
        if let items = body["items"] as? [[String: Any]] { return items }   // 에어코리아 형식
        if let items = body["items"] as? [String: Any] {
            if let arr = items["item"] as? [[String: Any]] { return arr }
            if let one = items["item"] as? [String: Any] { return [one] }
        }
        throw APIError.empty
    }
}

extension Dictionary where Key == String, Value == Any {
    func double(_ key: String) -> Double? {
        if let d = self[key] as? Double { return d }
        if let i = self[key] as? Int { return Double(i) }
        if let s = self[key] as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    func string(_ key: String) -> String? {
        if let s = self[key] as? String { return s }
        if let n = self[key] as? NSNumber { return n.stringValue }
        return nil
    }
}
