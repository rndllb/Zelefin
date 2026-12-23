import Foundation

/// Evey's official plugins draw only inside its web page, so the app has its own screens for them.
/// Each screen appears only while its plugin is installed.
struct EveyPlugins: Sendable {
    var weatherID: String?
    var librarianID: String?
    var switcherID: String?
    var isAdmin = false
}

extension EveyLibraryClient {
    private struct PluginList: Decodable {
        struct Plugin: Decodable {
            var id: String?
            var name: String?
        }

        var plugins: [Plugin]?
    }

    private struct Account: Decodable { var isAdmin: Bool? }
    private struct Token: Decodable { var token: String? }

    func installedPlugins() async -> EveyPlugins {
        var found = EveyPlugins()
        guard let list = try? await api.decode(PluginList.self, "/api/v1/plugins") else { return found }
        for plugin in list.plugins ?? [] {
            switch plugin.name?.lowercased() {
            case "weather": found.weatherID = plugin.id
            case "librarian": found.librarianID = plugin.id
            case "switcher": found.switcherID = plugin.id
            default: break
            }
        }
        found.isAdmin = (try? await api.decode(Account.self, "/api/v1/users/me"))?.isAdmin == true
        return found
    }

    /// What a plugin may read on this user's behalf, such as file paths for an administrator.
    func pluginToken(_ id: String) async throws -> String {
        let data = try await api.data("POST", "/api/v1/plugins/\(id)/token", body: Data("{}".utf8))
        guard let token = (try? JSONDecoder().decode(Token.self, from: data))?.token else {
            throw ZelefinError.server("Evey didn't let the app act for this plugin.")
        }
        return token
    }
}

// MARK: - Weather

struct EveyPlace: Hashable, Sendable {
    var city: String
    var latitude: Double?
    var longitude: Double?
    var fahrenheit: Bool
    /// Set when a city is picked from the search; nil leaves what the server has.
    var region: String?
    var country: String?
}

struct EveyForecast: Sendable {
    var city: String
    var temperature: Double
    var code: Int
    var isDay: Bool
    var fahrenheit: Bool

    var condition: String {
        switch code {
        case 0: "Clear"
        case 1, 2: "Partly cloudy"
        case 3: "Cloudy"
        case 45, 48: "Fog"
        case 51 ... 57: "Drizzle"
        case 61 ... 67, 80 ... 82: "Rain"
        case 71 ... 77, 85, 86: "Snow"
        case 95 ... 99: "Thunderstorm"
        default: "Weather"
        }
    }

    var symbol: String {
        switch code {
        case 0: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: "cloud.fog.fill"
        case 51 ... 57: "cloud.drizzle.fill"
        case 61 ... 67, 80 ... 82: "cloud.rain.fill"
        case 71 ... 77, 85, 86: "cloud.snow.fill"
        case 95 ... 99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }
}

struct EveyCity: Decodable, Hashable, Sendable {
    var name: String
    var latitude: Double
    var longitude: Double
    var admin1: String?
    var country: String?

    var region: String { [admin1, country].compactMap(\.self).joined(separator: ", ") }
}

/// Open-Meteo, the service the Weather plugin itself uses.
enum EveyWeatherService {
    private struct Forecast: Decodable {
        struct Current: Decodable {
            var temperature: Double
            var weathercode: Int
            var is_day: Int
        }

        var current_weather: Current
    }

    private struct Cities: Decodable { var results: [EveyCity]? }

    private static func get<T: Decodable>(_ type: T.Type, _ base: String, _ query: [String: String]) async throws -> T {
        var parts = URLComponents(string: base)
        parts?.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts?.url else { throw ZelefinError.invalidServerURL }
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func cities(_ name: String) async throws -> [EveyCity] {
        try await get(Cities.self, "https://geocoding-api.open-meteo.com/v1/search", ["name": name, "count": "8"]).results ?? []
    }

    static func forecast(_ place: EveyPlace) async throws -> EveyForecast {
        var city = place.city
        var latitude = place.latitude
        var longitude = place.longitude
        if latitude == nil || longitude == nil {
            guard let match = try await cities(place.city).first else { throw ZelefinError.server("No city called \(place.city).") }
            (city, latitude, longitude) = (match.name, match.latitude, match.longitude)
        }
        var query = ["latitude": "\(latitude ?? 0)", "longitude": "\(longitude ?? 0)", "current_weather": "true", "timezone": "auto"]
        if place.fahrenheit { query["temperature_unit"] = "fahrenheit" }
        let current = try await get(Forecast.self, "https://api.open-meteo.com/v1/forecast", query).current_weather
        return EveyForecast(city: city, temperature: current.temperature, code: current.weathercode, isDay: current.is_day == 1, fahrenheit: place.fahrenheit)
    }
}

extension EveyLibraryClient {
    /// The profile's own city if it picked one, otherwise the server's default.
    func weatherPlace(pluginID: String) async throws -> EveyPlace {
        let token = try await pluginToken(pluginID)
        func pref(_ key: String) async -> String? {
            struct Pref: Decodable { var value: String? }
            guard let data = try? await api.pluginData("GET", "/api/v1/plugin-prefs/\(key)", token: token) else { return nil }
            let value = (try? JSONDecoder().decode(Pref.self, from: data))?.value?.trimmingCharacters(in: .whitespaces)
            return value?.isEmpty == false ? value : nil
        }
        let data = try? await api.data("GET", "/api/v1/plugins/\(pluginID)/config")
        let config = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])?["values"] as? [String: Any] ?? [:]
        func setting(_ key: String) -> String? { config[key].map { "\($0)" } }
        let units = await pref("residence.units") ?? setting("units")
        let fahrenheit = units == "fahrenheit"
        if let city = await pref("residence.city") {
            let latitude = await pref("residence.lat").flatMap(Double.init)
            let longitude = await pref("residence.lon").flatMap(Double.init)
            return EveyPlace(city: city, latitude: latitude, longitude: longitude, fahrenheit: fahrenheit)
        }
        return EveyPlace(
            city: setting("city") ?? "Paris",
            latitude: setting("lat").flatMap(Double.init),
            longitude: setting("lon").flatMap(Double.init),
            fahrenheit: fahrenheit
        )
    }

    /// Saved where the web page keeps it, so both show the same city.
    func saveWeatherPlace(_ place: EveyPlace, pluginID: String) async throws {
        let token = try await pluginToken(pluginID)
        var values = [
            "residence.units": place.fahrenheit ? "fahrenheit" : "celsius",
            "residence.city": place.city,
            "residence.lat": place.latitude.map { "\($0)" } ?? "",
            "residence.lon": place.longitude.map { "\($0)" } ?? ""
        ]
        // The plugin's own screens name these beside the city (Weather 1.2.0).
        values["residence.region"] = place.region
        values["residence.country"] = place.country
        for (key, value) in values {
            _ = try await api.pluginData("PUT", "/api/v1/plugin-prefs/\(key)", token: token, body: api.json(["value": value]))
        }
    }
}

// MARK: - Listing

/// A film or series as a plugin sees it. File details reach only an administrator's Librarian.
struct EveyPublicItem: Decodable, Hashable, Sendable, Identifiable {
    struct Quality: Decodable, Hashable, Sendable {
        var width: EveyInt?
        var height: EveyInt?
        var videoCodec: String?
        var hdrType: String?
        var bitDepth: EveyInt?
        var bitrate: EveyInt?
        var audioCodec: String?
        var audioChannels: EveyInt?
        var durationMs: EveyInt?
    }

    struct SeriesFiles: Decodable, Hashable, Sendable {
        var folder: String?
        var seasons: EveyInt?
        var episodes: EveyInt?
        var size: EveyInt?
    }

    var id: String
    var type: String?
    var title: String?
    var year: Int?
    var filePath: String?
    var fileSize: EveyInt?
    var quality: Quality?
    var series: SeriesFiles?

    var isSeries: Bool { type == "MEDIA_ITEM_TYPE_SERIES" }

    var mediaItem: MediaItem? {
        EveyMapper.item(EveyMedia(id: id, title: title), as: isSeries ? .series : .movie)
    }
}

extension EveyLibraryClient {
    /// Every film and series, a page at a time.
    func publicItems(token: String? = nil) async throws -> [EveyPublicItem] {
        struct Page: Decodable { var items: [EveyPublicItem]? }
        var all: [EveyPublicItem] = []
        for type in ["MEDIA_ITEM_TYPE_MOVIE", "MEDIA_ITEM_TYPE_SERIES"] {
            var page = 1
            while page <= 200 {
                let query: [(String, String?)] = [("type", type), ("pagination.page", "\(page)"), ("pagination.pageSize", "500")]
                let data = if let token {
                    try await api.pluginData("GET", "/api/v1/public/media", token: token, query: query)
                } else {
                    try await api.data("GET", "/api/v1/public/media", query: query)
                }
                let items = (try JSONDecoder().decode(Page.self, from: data)).items ?? []
                all += items
                if items.count < 500 { break }
                page += 1
            }
        }
        return all
    }
}
