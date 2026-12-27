import AppKit
import Testing
@testable import Mirage

@Test func readsTimesAndDegrees() {
    #expect(WeatherReport.minutes("12:05 AM") == 5)
    #expect(WeatherReport.minutes("07:12 AM") == 432)
    #expect(WeatherReport.minutes("12:30 PM") == 750)
    #expect(WeatherReport.minutes("05:40 PM") == 1060)
    #expect(WeatherReport.minutes("No sunrise") == nil)
    #expect(WeatherReport.degrees("-2") == "−2°")
    #expect(WeatherReport.degrees("0") == "0°")
}

@Test func readsAReport() throws {
    let json = """
    {"current_condition":[{"temp_C":"-2","FeelsLikeC":"-6","weatherCode":"113","humidity":"80","windspeedKmph":"9",
      "winddir16Point":"NNW","uvIndex":"0","weatherDesc":[{"value":"Clear "}],"extra":"ignored"}],
     "nearest_area":[{"areaName":[{"value":"Sampletown"}],"country":[{"value":"Nowhere"}]}],
     "weather":[{"date":"2026-12-24","maxtempC":"3","mintempC":"-4","astronomy":[{"sunrise":"07:50 AM","sunset":"04:20 PM"}],
      "hourly":[{"time":"0","tempC":"-3","weatherCode":"116"},{"time":"1200","tempC":"2","weatherCode":"338"}]}]}
    """
    let report = try JSONDecoder().decode(WeatherReport.self, from: Data(json.utf8))
    #expect(report.isComplete && report.now.temp_C == "-2")
    #expect(report.today.isNight(at: 7 * 60) && !report.today.isNight(at: 8 * 60) && report.today.isNight(at: 16 * 60 + 20))
    #expect(WeatherReport.symbol("113", isNight: true) == "moon.stars.fill")
    #expect(WeatherReport.symbol("338", isNight: true) == "cloud.snow.fill")
    #expect(WeatherReport.symbol("999", isNight: false) == "cloud.fill")
}

/// Two days with a forecast every three hours, and a third one.
private func forecast() throws -> WeatherReport {
    func day(_ date: String, high: Int, low: Int, code: Int) -> String {
        let hours = (0..<8).map { "{\"time\":\"\($0 * 300)\",\"tempC\":\"\($0)\",\"weatherCode\":\"\(code)\"}" }.joined(separator: ",")
        return """
        {"date":"\(date)","maxtempC":"\(high)","mintempC":"\(low)","hourly":[\(hours)],
         "astronomy":[{"sunrise":"07:48 AM","sunset":"04:43 PM"}]}
        """
    }
    let json = """
    {"current_condition":[{"temp_C":"-1","FeelsLikeC":"-6","weatherCode":"116","humidity":"82","windspeedKmph":"12",
      "winddir16Point":"NW","uvIndex":"1","weatherDesc":[{"value":" Partly cloudy "}]}],
     "nearest_area":[{"areaName":[{"value":"Sampletown"}],"country":[{"value":"Nowhere"}]}],
     "weather":[\(day("2026-12-24", high: 1, low: -5, code: 113)),\(day("2026-12-25", high: 3, low: -4, code: 116)),
                \(day("2026-12-26", high: 5, low: 5, code: 296))]}
    """
    return try JSONDecoder().decode(WeatherReport.self, from: Data(json.utf8))
}

@Test func showsTheNextHours() throws {
    let report = try forecast()
    let morning = report.slots(after: 10 * 60 + 20)
    #expect(morning.map(\.time) == ["Now", "12 PM", "3 PM", "4:43", "6 PM"])
    #expect(morning.map(\.value) == ["−1°", "4°", "5°", "Sunset", "6°"])
    #expect(morning.map(\.symbol) == ["cloud.sun.fill", "sun.max.fill", "sun.max.fill", "sunset.fill", "moon.stars.fill"])
    // Late in the evening it goes on into tomorrow.
    let night = report.slots(after: 23 * 60 + 30)
    #expect(night.map(\.time) == ["Now", "12 AM", "3 AM", "6 AM", "7:48"])
    #expect(night.last?.value == "Sunrise" && night[0].symbol == "cloud.moon.fill")
    // At 5 PM the sun is down and stays down for the next four forecasts.
    #expect(report.slots(after: 17 * 60).map(\.time) == ["Now", "6 PM", "9 PM", "12 AM", "3 AM"])
}

@Test func showsThreeDays() throws {
    let report = try forecast()
    let days = report.days(calendar: Calendar(identifier: .gregorian))
    #expect(days.map(\.low) == ["−5°", "−4°", "5°"] && days.map(\.high) == ["1°", "3°", "5°"])
    #expect(days[0].name == "Today" && days[0].range == 0...0.6 && days[1].range == 0.1...0.8 && days[2].range == 1...1)
    #expect(days.map(\.symbol) == ["sun.max.fill", "cloud.sun.fill", "cloud.drizzle.fill"])
    #expect(report.place == "Sampletown, Nowhere" && report.condition == "Partly cloudy")
    #expect(["0", "3", "7", "8", "11"].map(WeatherReport.uv) == ["0 · Low", "3 · Moderate", "7 · High", "8 · Very high", "11 · Extreme"])
}

@Test func everySymbolExists() {
    let codes = [113, 116, 119, 122, 134, 143, 176, 299, 305, 200, 182, 179]
    var names = Set(codes.flatMap { [WeatherReport.symbol("\($0)", isNight: true), WeatherReport.symbol("\($0)", isNight: false)] })
    for device in ["AirPods Max", "AirPods Pro", "AirPods", "Beats Fit Pro", "Display", "Dock"] {
        names.insert(Sound.symbol(name: device, transport: 0))
    }
    for transport in ["blue", "bltn", "hdmi", "airp"] {
        names.insert(Sound.symbol(name: "", transport: transport.utf8.reduce(0) { $0 << 8 | UInt32($1) }))
    }
    for level in [0, 0.2, 0.5, 1] { names.insert(Sound.symbol(level: level, isMuted: false)) }
    for name in ["AirPods Max", "AirPods Pro", "FreePods", "Powerbeats", "Beats Fit Pro", "Beats Solo", "iPhone", "iPad", "Watch", "HRM", "X"] {
        names.insert(Bluetooth.Device(id: "", name: name, kind: nil, isConnected: false, battery: nil).symbol)
    }
    for kind in ["Keyboard", "Mouse", "Trackpad", "Headphones", "Speaker", "Gamepad"] {
        names.insert(Bluetooth.Device(id: "", name: "", kind: kind, isConnected: false, battery: nil).symbol)
    }
    for percent in stride(from: 0, through: 100, by: 10) { names.insert(Bluetooth.Device.batterySymbol(percent)) }
    names.formUnion(["gearshape.fill", "calendar", "location.fill", "sunrise.fill", "sunset.fill", "iphone", "apple.logo", "wifi", "wifi.slash", "laptopcomputer", "gearshape", "lock", "moon.zzz", "arrow.clockwise", "power",
                     "speaker.fill", "speaker.slash.fill", "arrow.up.right", "sun.max.fill"])
    let missing = names.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
    #expect(missing.isEmpty, "no such SF Symbol: \(missing.sorted())")
}
