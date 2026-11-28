import Foundation
import CoreLocation

/// 위치 (앱 사용 중 권한만). 정밀 좌표는 지역 매칭·약국 검색에만 일시 사용한다.
@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {
    static let shared = LocationService()

    private let manager = CLLocationManager()
    private var continuations: [CheckedContinuation<CLLocation?, Never>] = []
    private var authContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    private(set) var lastLocation: CLLocation?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var status: CLAuthorizationStatus { manager.authorizationStatus }
    var isAuthorized: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }
    var isDenied: Bool { status == .denied || status == .restricted }

    func requestPermission() async -> CLAuthorizationStatus {
        guard status == .notDetermined else { return status }
        return await withCheckedContinuation { c in
            authContinuation = c
            manager.requestWhenInUseAuthorization()
        }
    }

    func currentLocation(precise: Bool = false) async -> CLLocation? {
        guard isAuthorized else { return nil }
        manager.desiredAccuracy = precise ? kCLLocationAccuracyHundredMeters : kCLLocationAccuracyKilometer
        if let l = lastLocation, Date().timeIntervalSince(l.timestamp) < 300, !precise { return l }
        return await withCheckedContinuation { c in
            continuations.append(c)
            if continuations.count == 1 { manager.requestLocation() }
        }
    }

    /// 위치 → 지역 (번들 지역표에서 가장 가까운 시·군·구, 이름은 역지오코딩으로 보정)
    func region(for location: CLLocation) async -> SavedRegion? {
        let lat = location.coordinate.latitude, lon = location.coordinate.longitude
        guard RegionCatalog.isInKorea(lat: lat, lon: lon) else { return nil }
        guard let near = RegionCatalog.nearest(lat: lat, lon: lon) else { return nil }
        var r = near.saved
        r.lat = lat
        r.lon = lon
        if let place = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Locale(identifier: "ko_KR")).first {
            let sub = place.subLocality ?? place.locality ?? ""
            if !sub.isEmpty, !r.name.contains(sub) { r.name = "\(r.name) \(sub)" }
        }
        return r
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let loc = locations.last
        Task { @MainActor in
            self.lastLocation = loc
            let cs = self.continuations
            self.continuations = []
            cs.forEach { $0.resume(returning: loc) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            let cs = self.continuations
            self.continuations = []
            cs.forEach { $0.resume(returning: nil) }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        Task { @MainActor in
            guard s != .notDetermined, let c = self.authContinuation else { return }
            self.authContinuation = nil
            c.resume(returning: s)
        }
    }
}
