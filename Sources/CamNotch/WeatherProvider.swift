import AppKit
import CamNotchCore
import CoreLocation
import Foundation
import Observation

/// Local weather from Open-Meteo (CC BY 4.0, no account). Each refresh takes one coarse location fix, rounds it to about
/// 1 km and sends only that to Open-Meteo. Neither the location nor the forecast is saved; only the on/off choice is.
@MainActor @Observable
final class WeatherProvider: NSObject, @preconcurrency CLLocationManagerDelegate {
    enum Status: Equatable { case disconnected, locating, loading, ready, unavailable }
    static let attributionURL = URL(string: "https://open-meteo.com/")!
    static let refreshInterval: Duration = .seconds(30 * 60)

    private(set) var status: Status = .disconnected
    private(set) var forecast: WeatherForecast?
    private(set) var error: String?
    private(set) var enabled: Bool
    /// True while a refresh runs over a forecast that is already shown.
    private(set) var refreshing = false

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let location = CLLocationManager()
    @ObservationIgnored private let session: URLSession
    @ObservationIgnored private var request: Task<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private var schedule: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var awaitingFix = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.bool(forKey: "weather.enabled")
        let configuration = URLSessionConfiguration.ephemeral // no disk cache of URLs that carry coordinates
        configuration.timeoutIntervalForRequest = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpAdditionalHeaders = ["User-Agent": "CamNotch"]
        session = URLSession(configuration: configuration)
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    }

    /// Not granted yet (or denied): Try Again cannot help, the owner allows it in System Settings.
    var hasLocationAccess: Bool { location.authorizationStatus == .authorizedAlways }
    static func openLocationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") { NSWorkspace.shared.open(url) }
    }

    /// Explicit user action; may request location permission.
    func connect() {
        enabled = true
        defaults.set(true, forKey: "weather.enabled")
        refresh()
    }

    func disconnect() {
        enabled = false
        defaults.set(false, forKey: "weather.enabled")
        stop()
    }

    /// At launch: resumes only when the owner enabled weather and location access is already granted.
    func restoreIfAuthorized() {
        guard enabled else { return }
        switch location.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: refresh()
        default: error = tr("Weather needs location access. Try Again, or allow CamNotch in Location Settings.")
        }
    }

    /// Opening the Weather page fetches again when the forecast is over a minute old. Without a forecast it does nothing,
    /// so a missing permission is not asked for every time the page opens.
    func refreshOnOpen() {
        guard let forecast, Date().timeIntervalSince(forecast.fetchedAt) > 60 else { return }
        refresh()
    }

    func refresh() {
        guard enabled, !awaitingFix, request == nil else { return }
        schedule?.cancel(); schedule = nil
        generation &+= 1
        error = nil
        if forecast == nil { status = .locating } else { refreshing = true }
        awaitingFix = true
        let token = generation
        let asking = location.authorizationStatus == .notDetermined
        // The owner may take a while to answer the permission prompt.
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(asking ? 120 : 45)) } catch { return }
            guard let self, self.generation == token else { return }
            self.fail(asking ? tr("Location access was not granted. Allow CamNotch in Privacy & Security › Location Services, then try again.")
                             : tr("Weather request timed out. Try again when location and network are available."))
        }
        switch location.authorizationStatus {
        case .notDetermined:
            // macOS shows the location prompt only for the active app; the notch panel never activates CamNotch.
            (NSApp as LegacyActivation).activate(ignoringOtherApps: true)
            location.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: location.requestLocation()
        case .denied, .restricted: fail(tr("Location access is unavailable. Check Privacy & Security settings."))
        @unknown default: fail(tr("Location authorization is unavailable."))
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard awaitingFix else {
            // Allowed later in System Settings: fetch now instead of waiting for the next manual try.
            if enabled, forecast == nil, request == nil, manager.authorizationStatus == .authorizedAlways { refresh() }
            return
        }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        case .denied, .restricted: fail(tr("Location access is unavailable. Check Privacy & Security settings."))
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard awaitingFix else { return }
        guard let fix = locations.last, fix.horizontalAccuracy >= 0, abs(fix.timestamp.timeIntervalSinceNow) < 300 else {
            fail(tr("A current location is unavailable. Try again."))
            return
        }
        awaitingFix = false
        let url: URL
        do { url = try WeatherForecast.requestURL(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude) }
        catch { fail(tr("A current location is unavailable. Try again.")); return }
        if forecast == nil { status = .loading }
        let token = generation
        request = Task { [weak self, session] in
            let result: Result<WeatherForecast, any Error>
            do {
                let (data, response) = try await session.data(from: url)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                result = .success(try WeatherForecast.decode(data, fetchedAt: Date()))
            } catch { result = .failure(error) }
            guard let self, self.generation == token, !Task.isCancelled else { return }
            self.request = nil
            switch result {
            case .success(let forecast): self.finish(forecast)
            case .failure: self.fail(tr("Weather is unavailable. Check your network connection, then try again."))
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        guard awaitingFix else { return }
        fail(tr("Location is unavailable. Check location access and try again."))
    }

    /// Cancels work and clears the forecast; the saved on/off choice is kept.
    func stop() {
        generation &+= 1
        cancelWork()
        forecast = nil
        error = nil
        status = .disconnected
    }

    private func finish(_ value: WeatherForecast) {
        cancelWork()
        forecast = value
        status = .ready
        scheduleRefresh()
    }

    /// A failed refresh keeps the forecast already shown; its age tells the owner it may be stale.
    private func fail(_ message: String) {
        cancelWork()
        error = message
        status = forecast == nil ? .unavailable : .ready
        if forecast != nil { scheduleRefresh() }
    }

    private func cancelWork() {
        awaitingFix = false
        refreshing = false
        request?.cancel(); request = nil
        timeout?.cancel(); timeout = nil
        schedule?.cancel(); schedule = nil
    }

    private func scheduleRefresh() {
        schedule = Task { [weak self] in
            do { try await Task.sleep(for: Self.refreshInterval) } catch { return }
            self?.schedule = nil
            self?.refresh()
        }
    }
}
