import Foundation

/// A town the user picked for My Town, as Open-Meteo's place search returns it.
public struct Town: Codable, Sendable, Hashable, Identifiable {
    public var id: Int
    public var name: String
    /// The region or state, when there is one.
    public var region: String?
    public var country: String?
    /// ISO 3166 code, upper case.
    public var countryCode: String?
    public var latitude: Double
    public var longitude: Double
    /// An IANA time zone identifier, such as "Europe/Istanbul".
    public var timeZoneID: String

    public init(id: Int, name: String, region: String? = nil, country: String? = nil, countryCode: String? = nil,
                latitude: Double, longitude: Double, timeZoneID: String) {
        self.id = id
        self.name = name
        self.region = region
        self.country = country
        self.countryCode = countryCode
        self.latitude = latitude
        self.longitude = longitude
        self.timeZoneID = timeZoneID
    }

    public var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }
}

/// Today's weather in a town and the days after.
public struct Weather: Sendable, Hashable {
    public struct Day: Sendable, Hashable {
        public var date: DateComponents
        public var condition: WeatherCondition
        /// °C
        public var high: Double
        public var low: Double
    }

    /// °C
    public var temperature: Double
    public var feelsLike: Double
    public var condition: WeatherCondition
    public var isDay: Bool
    /// km/h
    public var wind: Double
    /// Percent.
    public var humidity: Double
    public var days: [Day]
    public var fetched: Date
}

/// The WMO weather codes Open-Meteo uses, folded into what the app tells apart.
public enum WeatherCondition: String, Sendable, Hashable, CaseIterable {
    case clear, partlyCloudy, cloudy, fog, drizzle, rain, freezingRain, snow, showers, snowShowers, thunderstorm, unknown

    public init(code: Int) {
        self = switch code {
        case 0, 1: .clear
        case 2: .partlyCloudy
        case 3: .cloudy
        case 45, 48: .fog
        case 51, 53, 55: .drizzle
        case 56, 57, 66, 67: .freezingRain
        case 61, 63, 65: .rain
        case 71, 73, 75, 77: .snow
        case 80, 81, 82: .showers
        case 85, 86: .snowShowers
        case 95, 96, 99: .thunderstorm
        default: .unknown
        }
    }

    /// An SF Symbol for it, by day or night.
    public func symbol(isDay: Bool) -> String {
        switch self {
        case .clear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .rain: "cloud.rain.fill"
        case .freezingRain: "cloud.sleet.fill"
        case .snow: "cloud.snow.fill"
        case .showers: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case .snowShowers: "cloud.snow.fill"
        case .thunderstorm: "cloud.bolt.rain.fill"
        case .unknown: "questionmark.circle"
        }
    }
}

/// Town search and weather from Open-Meteo (open-meteo.com): free, needs no key or account.
///
/// Only used once the user picks a town in My Town. Searching sends the typed name; the
/// weather sends the town's coordinates, rounded to about a kilometre. Nothing else about
/// the user goes out. Requests take the app's network setting, Tor included, and keep no
/// cookies. Open-Meteo's data is CC BY 4.0, so the screen credits it.
public final class OpenMeteo: @unchecked Sendable {
    public enum Failure: Error, Equatable {
        case http(Int)
        case unexpectedAnswer
    }

    nonisolated(unsafe) public private(set) static var shared = OpenMeteo(network: .direct)

    public static func configure(_ network: NetworkConfiguration) {
        shared.invalidate()
        shared = OpenMeteo(network: network)
    }

    static let geocoding = URL(string: "https://geocoding-api.open-meteo.com/v1/search")!
    static let forecast = URL(string: "https://api.open-meteo.com/v1/forecast")!
    public static let website = URL(string: "https://open-meteo.com")!

    private let session: URLSession

    public convenience init(network: NetworkConfiguration) {
        self.init(session: network.makeThirdPartySession())
    }

    init(session: URLSession) {
        self.session = session
    }

    public func invalidate() {
        session.invalidateAndCancel()
    }

    /// Towns matching a name, biggest first. `language` names them, such as "tr".
    public func searchTowns(_ name: String, language: String) async throws -> [Town] {
        let term = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 2 else { return [] }
        var url = URLComponents(url: Self.geocoding, resolvingAgainstBaseURL: false)!
        url.queryItems = [
            URLQueryItem(name: "name", value: String(term.prefix(80))),
            URLQueryItem(name: "count", value: "15"),
            URLQueryItem(name: "language", value: Self.languageCode(language)),
            URLQueryItem(name: "format", value: "json"),
        ]
        struct Answer: Decodable {
            struct Result: Decodable {
                let id: Int
                let name: String
                let latitude: Double
                let longitude: Double
                let timezone: String?
                let country: String?
                let country_code: String?
                let admin1: String?
            }
            let results: [Result]?
        }
        let answer: Answer = try await get(url.url!)
        return (answer.results ?? []).compactMap { result in
            // A town without a valid time zone can't show its clock.
            guard let zone = result.timezone, TimeZone(identifier: zone) != nil,
                  (-90...90).contains(result.latitude), (-180...180).contains(result.longitude) else { return nil }
            return Town(id: result.id, name: result.name, region: result.admin1, country: result.country,
                        countryCode: result.country_code?.uppercased(), latitude: result.latitude,
                        longitude: result.longitude, timeZoneID: zone)
        }
    }

    /// The weather now and for the next five days.
    public func weather(in town: Town) async throws -> Weather {
        var url = URLComponents(url: Self.forecast, resolvingAgainstBaseURL: false)!
        url.queryItems = [
            URLQueryItem(name: "latitude", value: Self.rounded(town.latitude)),
            URLQueryItem(name: "longitude", value: Self.rounded(town.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: town.timeZoneID),
            URLQueryItem(name: "forecast_days", value: "5"),
        ]
        return try Self.decodeWeather(try await data(url.url!))
    }

    static func decodeWeather(_ data: Data, now: Date = .now) throws -> Weather {
        struct Answer: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let apparent_temperature: Double?
                let weather_code: Int
                let is_day: Int?
                let wind_speed_10m: Double?
                let relative_humidity_2m: Double?
            }
            struct Daily: Decodable {
                let time: [String]
                let weather_code: [Int?]
                let temperature_2m_max: [Double?]
                let temperature_2m_min: [Double?]
            }
            let current: Current
            let daily: Daily?
        }
        let answer: Answer
        do {
            answer = try JSONDecoder().decode(Answer.self, from: data)
        } catch {
            throw Failure.unexpectedAnswer
        }
        var days: [Weather.Day] = []
        if let daily = answer.daily {
            for (index, day) in daily.time.enumerated() {
                let parts = day.split(separator: "-").compactMap { Int($0) }
                guard parts.count == 3, index < daily.weather_code.count, index < daily.temperature_2m_max.count,
                      index < daily.temperature_2m_min.count, let code = daily.weather_code[index],
                      let high = daily.temperature_2m_max[index], let low = daily.temperature_2m_min[index] else { continue }
                days.append(Weather.Day(date: DateComponents(year: parts[0], month: parts[1], day: parts[2]),
                                        condition: WeatherCondition(code: code), high: high, low: low))
            }
        }
        let current = answer.current
        return Weather(
            temperature: current.temperature_2m,
            feelsLike: current.apparent_temperature ?? current.temperature_2m,
            condition: WeatherCondition(code: current.weather_code),
            isDay: (current.is_day ?? 1) == 1,
            wind: current.wind_speed_10m ?? 0,
            humidity: current.relative_humidity_2m ?? 0,
            days: days,
            fetched: now
        )
    }

    /// Two decimals: about a kilometre, enough for a town's weather.
    static func rounded(_ degrees: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), degrees)
    }

    /// Open-Meteo knows names in a set of languages by their two-letter code.
    static func languageCode(_ language: String) -> String {
        let code = language.prefix(2).lowercased()
        return code.count == 2 && code.allSatisfy(\.isLetter) ? code : "en"
    }

    private func get<Answer: Decodable>(_ url: URL) async throws -> Answer {
        do {
            return try JSONDecoder().decode(Answer.self, from: try await data(url))
        } catch let failure as Failure {
            throw failure
        } catch is DecodingError {
            throw Failure.unexpectedAnswer
        }
    }

    private func data(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response): (Data, URLResponse)
        do {
            // Answers come from Open-Meteo's own hosts only.
            (data, response) = try await session.data(for: request, delegate: RedirectGuard.shared)
        } catch {
            throw HTTPClient.transportError(error)
        }
        guard let http = response as? HTTPURLResponse else { throw Failure.unexpectedAnswer }
        guard (200..<300).contains(http.statusCode) else { throw Failure.http(http.statusCode) }
        return data
    }
}
