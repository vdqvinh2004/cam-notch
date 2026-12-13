import Foundation
import Testing
@testable import CamNotchCore

private func fixture(current: String = #""time":1796886000,"interval":900,"temperature_2m":18.4,"apparent_temperature":18.5,"relative_humidity_2m":80,"wind_speed_10m":10.7,"weather_code":51,"is_day":1"#,
                     hourlyTemps: String = "18.4,18.6,null,19.0", dailyMin: String = "18.0,17.6") -> Data {
    Data("""
    {"latitude":21.05,"longitude":105.8,"utc_offset_seconds":25200,"timezone":"Asia/Bangkok",
     "current":{\(current)},
     "hourly":{"time":[1796886000,1796889600,1796893200,1796896800],"temperature_2m":[\(hourlyTemps)],
               "weather_code":[51,51,3,0],"is_day":[1,1,1,0],"precipitation_probability":[63,43,27,null]},
     "daily":{"time":[1796835600,1796922000],"weather_code":[53,51],"temperature_2m_max":[24.3,20.7],
              "temperature_2m_min":[\(dailyMin)],"precipitation_probability_max":[94,29]}}
    """.utf8)
}

@Test func forecastDecodesCurrentHoursAndDays() throws {
    let now = Date(timeIntervalSince1970: 1_796_886_500)
    let forecast = try WeatherForecast.decode(fixture(), fetchedAt: now)
    #expect(forecast.current.temperature == 18.4)
    #expect(forecast.current.humidity == 80)
    #expect(forecast.current.condition == .drizzle)
    #expect(forecast.current.isDay)
    #expect(forecast.timeZone.secondsFromGMT() == 25_200)
    #expect(forecast.fetchedAt == now)
    // The hour with a null temperature is skipped, not shown as 0°.
    #expect(forecast.hours.map(\.temperature) == [18.4, 18.6, 19.0])
    #expect(forecast.hours.last?.isDay == false)
    #expect(forecast.hours.last?.precipitationChance == nil)
    #expect(forecast.days.count == 2)
    #expect(forecast.days[0].high == 24.3 && forecast.days[0].low == 18.0 && forecast.days[0].precipitationChance == 94)
}

@Test func forecastRejectsMalformedAndImplausibleData() throws {
    let now = Date()
    #expect(throws: WeatherForecastError.malformed) { try WeatherForecast.decode(Data("{}".utf8), fetchedAt: now) }
    // A current temperature outside surface records is not shown.
    #expect(throws: WeatherForecastError.malformed) {
        try WeatherForecast.decode(fixture(current: #""time":1796886000,"temperature_2m":120,"weather_code":0,"is_day":1"#), fetchedAt: now)
    }
    // Hourly arrays of different lengths cannot be paired safely.
    #expect(throws: WeatherForecastError.malformed) { try WeatherForecast.decode(fixture(hourlyTemps: "18.4,18.6"), fetchedAt: now) }
    #expect(throws: WeatherForecastError.tooLarge) {
        try WeatherForecast.decode(Data(count: WeatherForecast.maximumResponseBytes + 1), fetchedAt: now)
    }
    // A day whose low is above its high is dropped; optional current values out of range become nil.
    let odd = try WeatherForecast.decode(fixture(current: #""time":1796886000,"temperature_2m":18,"relative_humidity_2m":140,"wind_speed_10m":-3,"weather_code":7,"is_day":0"#,
                                                 dailyMin: "30.0,17.6"), fetchedAt: now)
    #expect(odd.days.count == 1)
    #expect(odd.current.humidity == nil && odd.current.windSpeed == nil && odd.current.apparentTemperature == nil)
    #expect(odd.current.condition == .unknown)
}

@Test func requestRoundsLocationAndRejectsInvalidCoordinates() throws {
    let url = try WeatherForecast.requestURL(latitude: 21.028_511, longitude: 105.804_817)
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    #expect(url.host() == "api.open-meteo.com")
    #expect(items.first { $0.name == "latitude" }?.value == "21.03")
    #expect(items.first { $0.name == "longitude" }?.value == "105.80")
    #expect(items.first { $0.name == "timeformat" }?.value == "unixtime")
    #expect(throws: WeatherForecastError.invalidLocation) { try WeatherForecast.requestURL(latitude: 91, longitude: 0) }
    #expect(throws: WeatherForecastError.invalidLocation) { try WeatherForecast.requestURL(latitude: .nan, longitude: 0) }
}

@Test func weatherCodesMapToConditionsAndDayNightSymbols() {
    #expect(WeatherCondition(code: 0) == .clear)
    #expect(WeatherCondition(code: 65) == .heavyRain)
    #expect(WeatherCondition(code: 99) == .hail)
    #expect(WeatherCondition(code: -1) == .unknown)
    #expect(WeatherCondition.clear.symbol(isDay: true) == "sun.max.fill")
    #expect(WeatherCondition.clear.symbol(isDay: false) == "moon.stars.fill")
    #expect(WeatherCondition.showers.symbol(isDay: false) == "cloud.moon.rain.fill")
}
