import CoreLocation
import SwiftUI

/// Current conditions and today's high/low from Open-Meteo (free, no API key).
/// Location: the city typed in Settings, or else this Mac's location (asks once), rounded to ~1 km.
@MainActor
@Observable
final class WeatherService: NSObject, CLLocationManagerDelegate {
    struct Conditions: Equatable {
        var temperature: Double
        var high: Double
        var low: Double
        var code: Int
        var isDay: Bool
        var place: String
        var updated: Date
    }

    enum Status: Equatable {
        case idle, loading, needsLocation, failed(String)
    }

    private(set) var conditions: Conditions?
    private(set) var status: Status = .idle

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let location = CLLocationManager()
    @ObservationIgnored private var refreshTimer: Timer?
    @ObservationIgnored private var placeName = ""

    init(settings: AppSettings) {
        self.settings = settings
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        guard refreshTimer == nil else { return }
        refresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func refresh() {
        guard settings.weatherEnabled else { return }
        status = .loading
        let city = settings.weatherCity.trimmingCharacters(in: .whitespaces)
        if !city.isEmpty {
            Task { await loadCity(city) }
            return
        }
        switch location.authorizationStatus {
        case .notDetermined:
            location.requestWhenInUseAuthorization()
        case .denied, .restricted:
            status = .needsLocation
        default:
            location.requestLocation()
        }
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            guard self.settings.weatherCity.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            switch manager.authorizationStatus {
            case .authorized, .authorizedAlways: manager.requestLocation()
            case .denied, .restricted: self.status = .needsLocation
            default: break
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor in
            let place = await Self.reverseGeocode(CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
            await self.load(latitude: coordinate.latitude, longitude: coordinate.longitude, place: place)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            if self.conditions == nil { self.status = .needsLocation }
        }
    }

    // MARK: Network

    private func loadCity(_ city: String) async {
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        components.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1")]
        do {
            let (data, _) = try await URLSession.shared.data(from: components.url!)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (root["results"] as? [[String: Any]])?.first,
                  let lat = first["latitude"] as? Double, let lon = first["longitude"] as? Double else {
                status = .failed("City not found")
                return
            }
            await load(latitude: lat, longitude: lon, place: first["name"] as? String ?? city)
        } catch {
            status = .failed("Offline")
        }
    }

    private func load(latitude: Double, longitude: Double, place: String) async {
        // Round to ~1 km before sending anywhere.
        let lat = (latitude * 100).rounded() / 100
        let lon = (longitude * 100).rounded() / 100
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            .init(name: "latitude", value: String(lat)),
            .init(name: "longitude", value: String(lon)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            .init(name: "forecast_days", value: "1"),
            .init(name: "timezone", value: "auto"),
            .init(name: "temperature_unit", value: settings.temperatureUnit == .fahrenheit ? "fahrenheit" : "celsius"),
        ]
        do {
            let (data, _) = try await URLSession.shared.data(from: components.url!)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let current = root["current"] as? [String: Any],
                  let daily = root["daily"] as? [String: Any],
                  let temperature = current["temperature_2m"] as? Double else {
                status = .failed("No data")
                return
            }
            conditions = Conditions(
                temperature: temperature,
                high: (daily["temperature_2m_max"] as? [Double])?.first ?? temperature,
                low: (daily["temperature_2m_min"] as? [Double])?.first ?? temperature,
                code: current["weather_code"] as? Int ?? 0,
                isDay: (current["is_day"] as? Int ?? 1) == 1,
                place: place,
                updated: Date()
            )
            status = .idle
        } catch {
            status = .failed("Offline")
        }
    }

    private static func reverseGeocode(_ location: CLLocation) async -> String {
        let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first
        return placemark?.locality ?? placemark?.administrativeArea ?? ""
    }

    // MARK: Presentation

    /// SF Symbol for a WMO weather code.
    static func symbol(code: Int, isDay: Bool) -> String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    static func describe(code: Int) -> String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Cloudy"
        case 45, 48: "Fog"
        case 51...57: "Drizzle"
        case 61...67: "Rain"
        case 71...77: "Snow"
        case 80...82: "Showers"
        case 85, 86: "Snow showers"
        case 95...99: "Thunderstorm"
        default: "—"
        }
    }
}

/// Compact weather for the Home sidebar header.
struct WeatherBadge: View {
    @Environment(WeatherService.self) private var weather
    @Environment(AppSettings.self) private var settings

    var body: some View {
        if settings.weatherEnabled {
            Group {
                if let c = weather.conditions {
                    VStack(alignment: .trailing, spacing: 0) {
                        HStack(spacing: 4) {
                            Image(systemName: WeatherService.symbol(code: c.code, isDay: c.isDay))
                                .symbolRenderingMode(.multicolor)
                                .font(.system(size: 13))
                            Text("\(Int(c.temperature.rounded()))°")
                                .font(.system(size: 17, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        Text("H\(Int(c.high.rounded()))° L\(Int(c.low.rounded()))°")
                            .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .help("\(WeatherService.describe(code: c.code))\(c.place.isEmpty ? "" : " in \(c.place)") · updated \(c.updated.formatted(date: .omitted, time: .shortened))")
                } else if weather.status == .needsLocation {
                    Button {
                        SettingsWindowController.shared.show()
                    } label: {
                        Label("Set city", systemImage: "location.slash")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    .buttonStyle(.plain)
                    .help("Allow Location for MyNotch, or type a city in Settings → Features → Weather")
                } else if case .failed(let message) = weather.status {
                    Image(systemName: "cloud.slash")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.35))
                        .help("Weather: \(message)")
                }
            }
            .onTapGesture { weather.refresh() }
        }
    }
}
