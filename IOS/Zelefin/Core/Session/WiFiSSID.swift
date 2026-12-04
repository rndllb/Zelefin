import Foundation

import CoreLocation
import NetworkExtension

enum WiFiSSID {
    /// Mac Catalyst has no Wi-Fi name API (`NEHotspotNetwork` answers with an error there), so the
    /// Mac recognizes home by the server's subnet alone.
    static func current() async -> String? {
        #if targetEnvironment(macCatalyst) || os(tvOS)
        nil
        #else
        await HotspotSSID.fetch()
        #endif
    }

    static func requestAccess() async {
        #if !targetEnvironment(macCatalyst) && !os(tvOS)
        await LocationSSIDAccess.shared.request()
        #endif
    }
}

@MainActor
final class LocationSSIDAccess: NSObject, CLLocationManagerDelegate {
    static let shared = LocationSSIDAccess()
    private let manager = CLLocationManager()
    private var pending: CheckedContinuation<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
    }

    func request() async {
        switch manager.authorizationStatus {
        case .notDetermined:
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                pending = continuation
                manager.requestWhenInUseAuthorization()
            }
        default:
            break
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            pending?.resume()
            pending = nil
        }
    }
}

enum HotspotSSID {
    static func fetch() async -> String? {
        #if os(tvOS)
        nil
        #else
        await withCheckedContinuation { continuation in
            NEHotspotNetwork.fetchCurrent { network in
                let name = network?.ssid.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                continuation.resume(returning: name.isEmpty ? nil : name)
            }
        }
        #endif
    }
}
