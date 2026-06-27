import Foundation
import Combine

/// City + current weather for the expanded header. City/coords come from IP geolocation (no
/// location permission), weather from Open-Meteo (free, no API key). All HTTPS. Degrades silently
/// to "no weather" when offline/blocked; refreshes hourly.
@MainActor
final class WeatherStore: ObservableObject {

    struct Weather: Equatable {
        var city: String
        var tempC: Int
        var code: Int
        var symbol: String      // SF Symbol
        var desc: String        // localized-ish short text
    }

    @Published private(set) var weather: Weather?

    private var timer: Timer?
    /// User override; empty = auto (IP). Mirrored from AppConfig via `setCityOverride`.
    private var cityOverride = ""

    func start() {
        refresh()
        let t = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func setCityOverride(_ city: String) {
        let c = city.trimmingCharacters(in: .whitespaces)
        guard c != cityOverride else { return }
        cityOverride = c
        refresh()
    }

    func refresh() {
        let override = cityOverride
        Task { [weak self] in
            let w = await Self.fetch(cityOverride: override)
            guard let self else { return }
            if let w { self.weather = w }
        }
    }

    // MARK: - Networking (nonisolated → off-main)

    private nonisolated static func fetch(cityOverride: String) async -> Weather? {
        // 1) Resolve coordinates + city.
        var city = cityOverride
        var lat: Double?, lon: Double?
        if !cityOverride.isEmpty {
            if let g = await geocode(cityOverride) { lat = g.lat; lon = g.lon; city = g.name }
        } else if let ip = await ipLocate() {
            lat = ip.lat; lon = ip.lon; city = ip.city
        }
        guard let lat, let lon, !city.isEmpty else { return nil }

        // 2) Current weather.
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code&timezone=auto"),
              let data = await get(url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cur = obj["current"] as? [String: Any] else { return nil }
        let temp = (cur["temperature_2m"] as? Double) ?? 0
        let code = (cur["weather_code"] as? Int) ?? Int((cur["weather_code"] as? Double) ?? 0)
        let (sym, desc) = wmo(code)
        return Weather(city: city, tempC: Int(temp.rounded()), code: code, symbol: sym, desc: desc)
    }

    private nonisolated static func ipLocate() async -> (city: String, lat: Double, lon: Double)? {
        guard let url = URL(string: "https://ipapi.co/json/"),
              let data = await get(url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let city = (o["city"] as? String) ?? ""
        guard let lat = o["latitude"] as? Double, let lon = o["longitude"] as? Double, !city.isEmpty else { return nil }
        return (city, lat, lon)
    }

    private nonisolated static func geocode(_ name: String) async -> (name: String, lat: Double, lon: Double)? {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        c?.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "1")]
        guard let url = c?.url, let data = await get(url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = o["results"] as? [[String: Any]], let first = results.first,
              let lat = first["latitude"] as? Double, let lon = first["longitude"] as? Double else { return nil }
        return ((first["name"] as? String) ?? name, lat, lon)
    }

    private nonisolated static func get(_ url: URL) async -> Data? {
        var req = URLRequest(url: url, timeoutInterval: 6)
        req.setValue("NotchPilot/0.1", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) { return nil }
            return data
        } catch { return nil }
    }

    /// WMO weather code → (SF Symbol, short description).
    private nonisolated static func wmo(_ code: Int) -> (String, String) {
        switch code {
        case 0:        return ("sun.max.fill", L("weather.clear"))
        case 1, 2:     return ("cloud.sun.fill", L("weather.cloudy"))
        case 3:        return ("cloud.fill", L("weather.overcast"))
        case 45, 48:   return ("cloud.fog.fill", L("weather.fog"))
        case 51, 53, 55, 56, 57: return ("cloud.drizzle.fill", L("weather.drizzle"))
        case 61, 63, 65, 66, 67: return ("cloud.rain.fill", L("weather.rain"))
        case 71, 73, 75, 77:     return ("cloud.snow.fill", L("weather.snow"))
        case 80, 81, 82:         return ("cloud.heavyrain.fill", L("weather.showers"))
        case 85, 86:             return ("cloud.snow.fill", L("weather.snow_showers"))
        case 95, 96, 99:         return ("cloud.bolt.rain.fill", L("weather.thunderstorm"))
        default:                 return ("cloud.fill", "—")
        }
    }
}
