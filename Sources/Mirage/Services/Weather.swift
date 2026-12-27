import AppKit
import Network
import Observation

/// The weather from wttr.in, which finds your place from your internet address. Fetched every 30 minutes, when the Mac
/// wakes, and when a dropdown opens on a report older than 10 minutes.
@Observable final class Weather {
    private(set) var report: WeatherReport?
    @ObservationIgnored private var fetchedAt = Date.distantPast
    @ObservationIgnored private var fetching: Task<Void, Never>?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let network = NWPathMonitor()

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refresh(olderThan: 60) } }
        // Fetches at launch, and again as soon as the Mac is back online after a failed try.
        network.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            MainActor.assumeIsolated { self?.refresh(olderThan: 30 * 60) }
        }
        network.start(queue: .main)
        let timer = Timer(timeInterval: 5 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(olderThan: 30 * 60) }
        }
        timer.tolerance = 60
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func refresh(olderThan age: TimeInterval) {
        guard fetching == nil, Date().timeIntervalSince(fetchedAt) > age else { return }
        fetching = Task {
            var request = URLRequest(url: URL(string: "https://wttr.in/?format=j1")!, timeoutInterval: 10)
            request.setValue("curl/8", forHTTPHeaderField: "User-Agent")
            if let (data, _) = try? await URLSession.shared.data(for: request),
               let report = try? JSONDecoder().decode(WeatherReport.self, from: data), report.isComplete {
                self.report = report
                fetchedAt = Date()
            }
            fetching = nil
        }
    }
}

/// wttr.in's answer (format j1). Every number arrives as text.
nonisolated struct WeatherReport: Decodable, Sendable {
    struct Text: Decodable { let value: String }

    struct Now: Decodable {
        let temp_C, FeelsLikeC, weatherCode, humidity, windspeedKmph, winddir16Point, uvIndex: String
        let weatherDesc: [Text]
    }

    struct Day: Decodable {
        struct Sun: Decodable { let sunrise, sunset: String }
        struct Hour: Decodable { let time, tempC, weatherCode: String }
        let date, maxtempC, mintempC: String
        let astronomy: [Sun]
        let hourly: [Hour]

        /// Whether the sun is down at `minute` of this day.
        func isNight(at minute: Int) -> Bool {
            guard let sun = astronomy.first, let sunrise = WeatherReport.minutes(sun.sunrise),
                  let sunset = WeatherReport.minutes(sun.sunset) else { return false }
            return minute < sunrise || minute >= sunset
        }
    }

    struct Area: Decodable { let areaName, country: [Text] }

    let current_condition: [Now]
    let weather: [Day]
    let nearest_area: [Area]?

    var isComplete: Bool { !current_condition.isEmpty && !weather.isEmpty }
    var now: Now { current_condition[0] }
    var today: Day { weather[0] }

    /// "05:40 PM" → minutes after midnight.
    static func minutes(_ clock: String) -> Int? {
        guard let match = clock.wholeMatch(of: /(\d+):(\d+) ([AP])M/), let hour = Int(match.1), let minute = Int(match.2) else { return nil }
        return (hour % 12 + (match.3 == "P" ? 12 : 0)) * 60 + minute
    }

    /// "-2" → "−2°"
    static func degrees(_ value: String) -> String {
        let number = Int(value) ?? 0
        return (number < 0 ? "−" : "") + "\(abs(number))°"
    }

    /// The SF Symbol for a condition. The codes are World Weather Online's; wttr.in adds 134, 137 and 140 for dust and sand
    /// storms and 152 for smog.
    static func symbol(_ code: String, isNight: Bool) -> String {
        switch Int(code) ?? 0 {
        case 113: isNight ? "moon.stars.fill" : "sun.max.fill"
        case 116: isNight ? "cloud.moon.fill" : "cloud.sun.fill"
        case 122, 152: "smoke.fill"
        case 134, 137, 140: isNight ? "moon.dust.fill" : "sun.dust.fill"
        case 143, 248, 260: "cloud.fog.fill"
        case 176, 263, 266, 293, 296, 353: "cloud.drizzle.fill"
        case 299, 302, 356: "cloud.rain.fill"
        case 305, 308, 359: "cloud.heavyrain.fill"
        case 200, 386, 389, 392, 395: "cloud.bolt.rain.fill"
        case 182, 185, 281, 284, 311, 314, 317, 320, 350, 362, 365, 374, 377: "cloud.sleet.fill"
        case 179, 227, 230, 323, 326, 329, 332, 335, 338, 368, 371: "cloud.snow.fill"
        default: "cloud.fill"
        }
    }
}

// MARK: What the dropdown shows

nonisolated extension WeatherReport {
    /// One column of the hourly strip: a temperature, or the next sunrise or sunset.
    struct Slot: Equatable {
        /// Minutes after today's midnight
        let minute: Int
        let time: String
        let symbol: String
        let value: String
        var isSun = false
    }

    /// One line of the three-day outlook.
    struct Outlook: Equatable {
        let name: String
        let symbol: String
        let low: String
        let high: String
        /// Where low and high lie between the coldest (0) and the warmest (1) of the three days.
        let range: ClosedRange<Double>
    }

    var place: String? {
        nearest_area?.first.map { [$0.areaName.first?.value, $0.country.first?.value].compactMap(\.self).joined(separator: ", ") }
    }

    var condition: String { now.weatherDesc.first?.value.trimmingCharacters(in: .whitespaces) ?? "" }

    static func minute(of date: Date) -> Int {
        let time = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (time.hour ?? 0) * 60 + (time.minute ?? 0)
    }

    /// Five columns: now, the next forecasts (one every three hours), and the next sunrise or sunset in place of the last one
    /// if it comes before.
    func slots(after minute: Int) -> [Slot] {
        var slots: [Slot] = []
        for (offset, day) in weather.prefix(2).enumerated() {
            for hour in day.hourly {
                let local = (Int(hour.time) ?? 0) / 100 * 60, at = offset * 1440 + local
                guard at > minute, slots.count < 4 else { continue }
                slots.append(Slot(
                    minute: at, time: "\(Self.hour12(at)) \(at / 60 % 24 < 12 ? "AM" : "PM")",
                    symbol: Self.symbol(hour.weatherCode, isNight: day.isNight(at: local)), value: Self.degrees(hour.tempC)))
            }
        }
        let suns = weather.prefix(2).enumerated().flatMap { offset, day in
            [(day.astronomy.first?.sunrise, "Sunrise"), (day.astronomy.first?.sunset, "Sunset")].compactMap { clock, name in
                clock.flatMap(Self.minutes).map { (at: offset * 1440 + $0, name: name) }
            }
        }
        if let last = slots.last, let sun = suns.first(where: { $0.at > minute && $0.at < last.minute }) {
            slots[slots.count - 1] = Slot(
                minute: sun.at, time: "\(Self.hour12(sun.at)):\(String(format: "%02d", sun.at % 60))",
                symbol: "\(sun.name.lowercased()).fill", value: sun.name, isSun: true)
            slots.sort { $0.minute < $1.minute }
        }
        let now = Slot(
            minute: minute, time: "Now", symbol: Self.symbol(now.weatherCode, isNight: today.isNight(at: minute)),
            value: Self.degrees(now.temp_C))
        return [now] + slots
    }

    func days(calendar: Calendar) -> [Outlook] {
        let days = weather.prefix(3).map { (day: $0, low: Double($0.mintempC) ?? 0, high: Double($0.maxtempC) ?? 0) }
        let coldest = days.map(\.low).min() ?? 0, span = max((days.map(\.high).max() ?? 0) - coldest, 1)
        return days.enumerated().map { index, entry in
            let date = entry.day.date.split(separator: "-").compactMap { Int($0) }
            let weekday = date.count == 3
                ? calendar.date(from: DateComponents(year: date[0], month: date[1], day: date[2], hour: 12)).map { calendar.component(.weekday, from: $0) } : nil
            let noon = entry.day.hourly.first { $0.time == "1200" } ?? entry.day.hourly.last
            let from = (entry.low - coldest) / span
            return Outlook(
                name: index == 0 ? "Today" : weekday.map { calendar.shortWeekdaySymbols[$0 - 1] } ?? "",
                symbol: Self.symbol(noon?.weatherCode ?? "", isNight: false),
                low: Self.degrees(entry.day.mintempC), high: Self.degrees(entry.day.maxtempC),
                range: from...max(from, (entry.high - coldest) / span))
        }
    }

    /// "3" → "3 · Moderate"
    static func uv(_ index: String) -> String {
        let level = switch Int(index) ?? 0 {
        case 11...: "Extreme"
        case 8...: "Very high"
        case 6...: "High"
        case 3...: "Moderate"
        default: "Low"
        }
        return "\(index) · \(level)"
    }

    private static func hour12(_ minute: Int) -> Int { (minute / 60 % 12 + 11) % 12 + 1 }
}
