import CoreLocation
import SwiftUI

/// Météo via Open-Meteo (gratuit, sans compte). Nécessite le réseau.
enum WeatherService {
    private static let client = URLSession(configuration: .ephemeral)
    private struct Response: Decodable {
        struct Hourly: Decodable {
            let time: [Double]
            let temperature_2m, apparent_temperature, wind_speed_10m, wind_gusts_10m: [Double?]
            let snowfall, snow_depth: [Double?]
            let weather_code: [Int?]
        }
        let hourly: Hourly
    }

    @MainActor private static var recent: (Date, CLLocation, Weather)?
    @MainActor static func current(at location: CLLocation) async -> Weather? {
        if let recent, Date().timeIntervalSince(recent.0) < 900, location.distance(from: recent.1) < 1000 {
            return recent.2
        }
        let value = await fetch(location.coordinate, altitude: location.altitude, from: Date(), to: Date())
        if let value { recent = (Date(), location, value) }
        return value
    }

    static func weather(for session: SkiSession) async -> Weather? {
        guard let first = session.points.first, let last = session.points.last else { return nil }
        // Altitude moyenne skiée : la température change beaucoup avec la hauteur.
        let altitude = session.points.reduce(0) { $0 + $1.alt } / Double(session.points.count)
        return await fetch(CLLocationCoordinate2D(latitude: first.lat, longitude: first.lon),
                           altitude: altitude, from: first.time, to: last.time)
    }

    private static func fetch(_ coordinate: CLLocationCoordinate2D, altitude: Double,
                              from start: Date, to end: Date) async -> Weather? {
        let day = ISO8601DateFormatter()
        day.formatOptions = [.withFullDate]
        var url = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        var parameters = [
            // Deux décimales (environ 1 km) : inutile d'envoyer la position exacte.
            "latitude": String(format: "%.2f", coordinate.latitude),
            "longitude": String(format: "%.2f", coordinate.longitude),
            "hourly": "temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_gusts_10m,snowfall,snow_depth",
            "start_date": day.string(from: start.addingTimeInterval(-86_400)),
            "end_date": day.string(from: end),
            "timeformat": "unixtime",
        ]
        // Altitude inconnue : le service prend alors celle du terrain.
        if altitude > 0 { parameters["elevation"] = String(format: "%.0f", (altitude / 100).rounded() * 100) }
        url.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }

        guard !Task.isCancelled, UserDefaults.standard.bool(forKey: "weatherOptIn"),
              let (data, response) = try? await client.data(from: url.url!),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let hourly = (try? JSONDecoder().decode(Response.self, from: data))?.hourly,
              [hourly.temperature_2m.count, hourly.apparent_temperature.count, hourly.wind_speed_10m.count,
               hourly.wind_gusts_10m.count, hourly.snowfall.count, hourly.snow_depth.count,
               hourly.weather_code.count].allSatisfy({ $0 == hourly.time.count }) else { return nil }

        // Les heures qui recouvrent la sortie.
        let during = hourly.time.indices.filter {
            hourly.time[$0] > start.timeIntervalSince1970 - 3600 && hourly.time[$0] <= end.timeIntervalSince1970
        }
        let dayBefore = hourly.time.indices.filter {
            hourly.time[$0] > end.timeIntervalSince1970 - 86_400 && hourly.time[$0] <= end.timeIntervalSince1970
        }
        func values(_ series: [Double?]) -> [Double] { during.compactMap { series[$0] } }
        func mean(_ list: [Double]) -> Double { list.reduce(0, +) / Double(list.count) }
        let temperatures = values(hourly.temperature_2m)
        guard !temperatures.isEmpty else { return nil }

        return Weather(
            temperature: mean(temperatures),
            feelsLike: values(hourly.apparent_temperature).min() ?? mean(temperatures),
            code: during.compactMap { hourly.weather_code[$0] }.max() ?? 0,
            wind: values(hourly.wind_speed_10m).max() ?? 0,
            gusts: values(hourly.wind_gusts_10m).max() ?? 0,
            freshSnow: dayBefore.compactMap { hourly.snowfall[$0] }.reduce(0, +),
            snowDepth: (values(hourly.snow_depth).last ?? 0) * 100)
    }
}

extension Weather {
    var summary: (text: String, symbol: String) {
        switch code {
        case 0: (String(localized: "Grand soleil"), "sun.max.fill")
        case 1, 2: (String(localized: "Éclaircies"), "cloud.sun.fill")
        case 3: (String(localized: "Couvert"), "cloud.fill")
        case 45, 48: (String(localized: "Brouillard"), "cloud.fog.fill")
        case 71...77, 85, 86: (String(localized: "Neige"), "cloud.snow.fill")
        case 95...99: (String(localized: "Orage"), "cloud.bolt.rain.fill")
        default: (String(localized: "Pluie"), "cloud.rain.fill")
        }
    }
}

struct WeatherCard: View {
    let title: LocalizedStringKey
    let weather: Weather

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack {
                Image(systemName: weather.summary.symbol).symbolRenderingMode(.multicolor).font(.title)
                Text("\(Int(weather.temperature.rounded()))°").font(.title.bold())
                VStack(alignment: .leading) {
                    Text(weather.summary.text).font(.headline)
                    Text("Ressenti \(Int(weather.feelsLike.rounded()))°").font(.caption)
                }
            }
            Text("Vent \(Int(weather.wind)) km/h, rafales \(Int(weather.gusts)) km/h")
            Text("Neige fraîche 24 h : \(Int(weather.freshSnow.rounded())) cm · au sol : \(Int(weather.snowDepth.rounded())) cm (estimation)")
            Link("Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!).font(.caption2)
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.card, in: .rect(cornerRadius: 14))
    }
}
