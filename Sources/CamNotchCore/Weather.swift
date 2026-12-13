import Foundation

/// WMO weather interpretation codes as reported by Open-Meteo.
public enum WeatherCondition: Equatable, Sendable {
    case clear, mainlyClear, partlyCloudy, cloudy, fog, drizzle, freezingDrizzle, rain, heavyRain, freezingRain
    case snow, showers, snowShowers, thunderstorm, hail, unknown

    public init(code: Int) {
        self = switch code {
        case 0: .clear
        case 1: .mainlyClear
        case 2: .partlyCloudy
        case 3: .cloudy
        case 45, 48: .fog
        case 51, 53, 55: .drizzle
        case 56, 57: .freezingDrizzle
        case 61, 63: .rain
        case 65: .heavyRain
        case 66, 67: .freezingRain
        case 71, 73, 75, 77: .snow
        case 80, 81, 82: .showers
        case 85, 86: .snowShowers
        case 95: .thunderstorm
        case 96, 99: .hail
        default: .unknown
        }
    }

    public func symbol(isDay: Bool) -> String {
        switch self {
        case .clear, .mainlyClear: isDay ? "sun.max.fill" : "moon.stars.fill"
        case .partlyCloudy: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy, .unknown: "cloud.fill"
        case .fog: "cloud.fog.fill"
        case .drizzle: "cloud.drizzle.fill"
        case .freezingDrizzle, .freezingRain: "cloud.sleet.fill"
        case .rain: "cloud.rain.fill"
        case .heavyRain: "cloud.heavyrain.fill"
        case .showers: isDay ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case .snow, .snowShowers: "cloud.snow.fill"
        case .thunderstorm: "cloud.bolt.rain.fill"
        case .hail: "cloud.hail.fill"
        }
    }
}

public enum WeatherForecastError: Error, Equatable { case invalidLocation, tooLarge, malformed }

/// One Open-Meteo forecast, validated. Temperatures are °C, wind km/h, probabilities 0–100.
public struct WeatherForecast: Equatable, Sendable {
    public struct Current: Equatable, Sendable {
        public let time: Date
        public let temperature: Double
        public let apparentTemperature: Double?
        public let humidity: Int?
        public let windSpeed: Double?
        public let condition: WeatherCondition
        public let isDay: Bool
    }
    public struct Hour: Equatable, Sendable {
        public let time: Date
        public let temperature: Double
        public let condition: WeatherCondition
        public let isDay: Bool
        public let precipitationChance: Int?
    }
    public struct Day: Equatable, Sendable {
        public let date: Date
        public let condition: WeatherCondition
        public let high: Double
        public let low: Double
        public let precipitationChance: Int?
    }

    public let current: Current
    public let hours: [Hour]
    public let days: [Day]
    /// The forecast location's offset; daily dates are its local midnights.
    public let timeZone: TimeZone
    public let fetchedAt: Date

    public static let maximumResponseBytes = 256 * 1024
    static let hourCount = 7
    static let dayCount = 6

    /// The coordinates are rounded to two decimals (about 1 km) before they leave the Mac.
    public static func requestURL(latitude: Double, longitude: Double) throws -> URL {
        guard latitude.isFinite, longitude.isFinite, (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            throw WeatherForecastError.invalidLocation
        }
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        parts.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day,precipitation_probability"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            URLQueryItem(name: "forecast_hours", value: String(hourCount)),
            URLQueryItem(name: "forecast_days", value: String(dayCount)),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "timeformat", value: "unixtime"),
        ]
        return parts.url!
    }

    public static func decode(_ data: Data, fetchedAt: Date) throws -> WeatherForecast {
        guard data.count <= maximumResponseBytes else { throw WeatherForecastError.tooLarge }
        guard let raw = try? JSONDecoder().decode(Response.self, from: data),
              abs(raw.utc_offset_seconds) <= 14 * 3_600,
              let zone = TimeZone(secondsFromGMT: raw.utc_offset_seconds),
              let time = date(raw.current.time),
              let temperature = celsius(raw.current.temperature_2m),
              let code = raw.current.weather_code else { throw WeatherForecastError.malformed }
        let current = Current(time: time, temperature: temperature,
                              apparentTemperature: celsius(raw.current.apparent_temperature),
                              humidity: percent(raw.current.relative_humidity_2m),
                              windSpeed: raw.current.wind_speed_10m.flatMap { $0.isFinite && (0...500).contains($0) ? $0 : nil },
                              condition: WeatherCondition(code: code), isDay: raw.current.is_day != 0)

        let h = raw.hourly
        guard [h.temperature_2m.count, h.weather_code.count, h.is_day.count, h.precipitation_probability.count].allSatisfy({ $0 == h.time.count }) else {
            throw WeatherForecastError.malformed
        }
        let hours: [Hour] = h.time.indices.prefix(hourCount).compactMap { i in
            guard let time = date(h.time[i]), let temperature = celsius(h.temperature_2m[i]), let code = h.weather_code[i] else { return nil }
            return Hour(time: time, temperature: temperature, condition: WeatherCondition(code: code),
                        isDay: h.is_day[i].map { $0 != 0 } ?? true, precipitationChance: percent(h.precipitation_probability[i]))
        }

        let d = raw.daily
        guard [d.weather_code.count, d.temperature_2m_max.count, d.temperature_2m_min.count, d.precipitation_probability_max.count].allSatisfy({ $0 == d.time.count }) else {
            throw WeatherForecastError.malformed
        }
        let days: [Day] = d.time.indices.prefix(dayCount).compactMap { i in
            guard let date = date(d.time[i]), let code = d.weather_code[i],
                  let high = celsius(d.temperature_2m_max[i]), let low = celsius(d.temperature_2m_min[i]), low <= high else { return nil }
            return Day(date: date, condition: WeatherCondition(code: code), high: high, low: low,
                       precipitationChance: percent(d.precipitation_probability_max[i]))
        }
        return WeatherForecast(current: current, hours: hours, days: days, timeZone: zone, fetchedAt: fetchedAt)
    }

    // Plausible surface values only; anything else is treated as missing rather than shown.
    private static func celsius(_ value: Double?) -> Double? {
        guard let value, value.isFinite, (-95...65).contains(value) else { return nil }
        return value
    }
    private static func percent(_ value: Double?) -> Int? {
        guard let value, value.isFinite, (0...100).contains(value) else { return nil }
        return Int(value.rounded())
    }
    private static func date(_ value: Double?) -> Date? {
        guard let value, value.isFinite, value > 0, value < 4_102_444_800 else { return nil } // before 2100
        return Date(timeIntervalSince1970: value)
    }

    private struct Response: Decodable {
        struct Now: Decodable {
            let time: Double?
            let temperature_2m, apparent_temperature, relative_humidity_2m, wind_speed_10m: Double?
            let weather_code, is_day: Int?
        }
        struct Hourly: Decodable {
            let time: [Double?]
            let temperature_2m, precipitation_probability: [Double?]
            let weather_code, is_day: [Int?]
        }
        struct Daily: Decodable {
            let time: [Double?]
            let temperature_2m_max, temperature_2m_min, precipitation_probability_max: [Double?]
            let weather_code: [Int?]
        }
        let utc_offset_seconds: Int
        let current: Now
        let hourly: Hourly
        let daily: Daily
    }
}
