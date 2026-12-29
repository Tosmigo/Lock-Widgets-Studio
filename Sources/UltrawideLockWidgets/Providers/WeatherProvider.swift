import Foundation

struct HourlyWeatherPoint: Identifiable, Equatable {
    var id: String { hourLabel }
    var hourLabel: String
    var temperatureC: Double
    var sfSymbolName: String
    var precipProb: Int
}

struct WeatherSnapshot: Equatable {
    var temperatureC: Double
    var feelsLikeC: Double
    var highC: Double
    var lowC: Double
    var humidity: Int
    var windKmh: Double
    var wmoCode: Int
    var isDay: Bool
    var conditionText: String
    var sfSymbolName: String
    var hourly: [HourlyWeatherPoint]
    var updatedAt: Date

    func formattedTemp(_ c: Double, unit: String) -> String {
        if unit.uppercased() == "F" {
            let f = c * 9.0 / 5.0 + 32.0
            return "\(Int(round(f)))°"
        }
        return "\(Int(round(c)))°"
    }
}

struct GeocodedCity: Identifiable, Equatable {
    var id: String { "\(name)-\(latitude)-\(longitude)" }
    var name: String
    var admin1: String?
    var country: String?
    var latitude: Double
    var longitude: Double

    var displayName: String {
        [name, admin1, country].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

enum WeatherProvider {
    private struct ForecastResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let apparent_temperature: Double
            let relative_humidity_2m: Double
            let is_day: Int
            let weather_code: Int
            let wind_speed_10m: Double
        }
        struct Daily: Decodable {
            let temperature_2m_max: [Double]
            let temperature_2m_min: [Double]
        }
        struct Hourly: Decodable {
            let time: [String]
            let temperature_2m: [Double]
            let weather_code: [Int]
            let precipitation_probability: [Int]?
        }
        let current: Current
        let daily: Daily
        let hourly: Hourly?
    }

    private struct GeoResponse: Decodable {
        struct Result: Decodable {
            let name: String
            let admin1: String?
            let country: String?
            let latitude: Double
            let longitude: Double
        }
        let results: [Result]?
    }

    static func fetch(latitude: Double, longitude: Double) async throws -> WeatherSnapshot {
        let urlString = String(
            format: "https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&current=temperature_2m,apparent_temperature,relative_humidity_2m,is_day,weather_code,wind_speed_10m&hourly=temperature_2m,weather_code,precipitation_probability&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=2",
            latitude, longitude
        )
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let decoded = try JSONDecoder().decode(ForecastResponse.self, from: data)
        let cur = decoded.current
        let isDay = cur.is_day == 1
        let (label, symbol) = mapWMO(code: cur.weather_code, isDay: isDay)

        var hourlyPoints: [HourlyWeatherPoint] = []
        if let h = decoded.hourly {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd'T'HH:mm"
            let now = Date()

            let count = min(h.time.count, min(h.temperature_2m.count, h.weather_code.count))
            for i in 0..<count {
                guard let dt = df.date(from: h.time[i]), dt >= now.addingTimeInterval(-1800) else { continue }
                let hr = Calendar.current.component(.hour, from: dt)
                let pointIsDay = (hr >= 7 && hr < 20)
                let (_, sym) = mapWMO(code: h.weather_code[i], isDay: pointIsDay)
                let pop = (h.precipitation_probability != nil && i < h.precipitation_probability!.count)
                    ? h.precipitation_probability![i] : 0
                hourlyPoints.append(
                    HourlyWeatherPoint(
                        hourLabel: String(format: "%02d:00", hr),
                        temperatureC: h.temperature_2m[i],
                        sfSymbolName: sym,
                        precipProb: pop
                    )
                )
                if hourlyPoints.count >= 6 { break }
            }
        }

        return WeatherSnapshot(
            temperatureC: cur.temperature_2m,
            feelsLikeC: cur.apparent_temperature,
            highC: decoded.daily.temperature_2m_max.first ?? cur.temperature_2m,
            lowC: decoded.daily.temperature_2m_min.first ?? cur.temperature_2m,
            humidity: Int(round(cur.relative_humidity_2m)),
            windKmh: cur.wind_speed_10m,
            wmoCode: cur.weather_code,
            isDay: isDay,
            conditionText: label,
            sfSymbolName: symbol,
            hourly: hourlyPoints,
            updatedAt: Date()
        )
    }

    static func searchCities(query: String) async throws -> [GeocodedCity] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search?name=\(encoded)&count=6&language=en&format=json")
        else { return [] }

        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (data, _) = try await URLSession.shared.data(for: request)
        let decoded = try JSONDecoder().decode(GeoResponse.self, from: data)
        return (decoded.results ?? []).map {
            GeocodedCity(
                name: $0.name,
                admin1: $0.admin1,
                country: $0.country,
                latitude: $0.latitude,
                longitude: $0.longitude
            )
        }
    }

    static func mapWMO(code: Int, isDay: Bool) -> (String, String) {
        switch code {
        case 0:
            return (isDay ? "Clear Sky" : "Clear Night", isDay ? "sun.max.fill" : "moon.stars.fill")
        case 1:
            return ("Mainly Clear", isDay ? "sun.max.fill" : "moon.stars.fill")
        case 2:
            return ("Partly Cloudy", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        case 3:
            return ("Overcast", "cloud.fill")
        case 45, 48:
            return ("Foggy", "cloud.fog.fill")
        case 51, 53, 55:
            return ("Drizzle", "cloud.drizzle.fill")
        case 56, 57:
            return ("Freezing Drizzle", "cloud.sleet.fill")
        case 61:
            return ("Light Rain", "cloud.rain.fill")
        case 63:
            return ("Rain", "cloud.rain.fill")
        case 65:
            return ("Heavy Rain", "cloud.heavyrain.fill")
        case 66, 67:
            return ("Freezing Rain", "cloud.sleet.fill")
        case 71, 73, 75, 77:
            return ("Snow", "cloud.snow.fill")
        case 80, 81, 82:
            return ("Rain Showers", "cloud.rain.fill")
        case 85, 86:
            return ("Snow Showers", "cloud.snow.fill")
        case 95:
            return ("Thunderstorm", "cloud.bolt.rain.fill")
        case 96, 99:
            return ("Storm & Hail", "cloud.bolt.rain.fill")
        default:
            return ("Fair", isDay ? "cloud.sun.fill" : "cloud.moon.fill")
        }
    }
}
