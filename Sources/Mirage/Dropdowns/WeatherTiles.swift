import SwiftUI

/// Now, the next hours, three days, and a few details.
struct WeatherTiles: View {
    @Environment(Weather.self) private var weather
    @Environment(Clock.self) private var clock
    @Environment(Theme.self) private var theme

    var body: some View {
        Tiles {
            if let report = weather.report {
                let minute = WeatherReport.minute(of: clock.now)
                Tile { now(report, at: minute) }
                Tile { hours(report.slots(after: minute)) }
                Tile { days(report.days(calendar: .current)) }
                HStack(spacing: Tiles<Never>.gap) {
                    detail("Humidity", "\(report.now.humidity)%")
                    detail("\(report.now.winddir16Point) wind", "\(report.now.windspeedKmph) km/h")
                    detail("UV index", WeatherReport.uv(report.now.uvIndex))
                }
            } else {
                Tile { Text("Weather unavailable").foregroundStyle(theme.palette.textMuted).padding(.horizontal, 10).frame(height: 32) }
            }
            AppPill(symbol: "cloud.sun.fill", app: "Weather")
        }
        .onAppear { weather.refresh(olderThan: 10 * 60) }
    }

    /// Sun and dust get the accent colour, clouds and rain stay white.
    private func color(_ symbol: String) -> Color {
        symbol.contains("sun") ? theme.palette.accent : theme.palette.text
    }

    private func now(_ report: WeatherReport, at minute: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "location.fill").font(.system(size: 9))
                Text(report.place ?? "Here")
            }
            .font(.system(size: 11)).foregroundStyle(theme.palette.textMuted).frame(height: 24)
            HStack(spacing: 10) {
                let symbol = WeatherReport.symbol(report.now.weatherCode, isNight: report.today.isNight(at: minute))
                Image(systemName: symbol).font(.system(size: 28)).foregroundStyle(color(symbol))
                Text(WeatherReport.degrees(report.now.temp_C)).font(.system(size: 40, weight: .light))
                Spacer()
                Text(report.condition).lineLimit(2).multilineTextAlignment(.trailing)
            }
            .frame(height: 48)
            HStack {
                Text("H \(WeatherReport.degrees(report.today.maxtempC))   L \(WeatherReport.degrees(report.today.mintempC))")
                Spacer()
                Text("Feels like \(WeatherReport.degrees(report.now.FeelsLikeC))")
            }
            .font(.system(size: 11)).foregroundStyle(theme.palette.textMuted).frame(height: 24)
        }
        .padding(.horizontal, 10)
    }

    private func hours(_ slots: [WeatherReport.Slot]) -> some View {
        HStack(spacing: 0) {
            ForEach(slots, id: \.minute) { slot in
                VStack(spacing: 5) {
                    Text(slot.time).font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
                    Image(systemName: slot.symbol).font(.system(size: 15)).foregroundStyle(color(slot.symbol)).frame(height: 18)
                    Text(slot.value).font(.system(size: slot.isSun ? 11 : 13, weight: .semibold)).frame(height: 16)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 6)
    }

    /// The bars share one scale, so that the days compare.
    private func days(_ days: [WeatherReport.Outlook]) -> some View {
        ForEach(days, id: \.name) { day in
            HStack(spacing: 8) {
                Text(day.name).frame(width: 44, alignment: .leading)
                Image(systemName: day.symbol).foregroundStyle(color(day.symbol)).frame(width: 22)
                Text(day.low).foregroundStyle(theme.palette.textMuted).frame(width: 32, alignment: .trailing)
                GeometryReader { track in
                    let from = track.size.width * day.range.lowerBound, to = track.size.width * day.range.upperBound
                    Capsule().fill(theme.palette.disc)
                    Capsule().fill(theme.palette.accent).frame(width: max(to - from, 4)).offset(x: min(from, track.size.width - 4))
                }
                .frame(height: 4)
                Text(day.high).frame(width: 32, alignment: .trailing)
            }
            .monospacedDigit()
            .padding(.horizontal, 10).frame(height: 28)
            .accessibilityElement(children: .combine)
        }
    }

    private func detail(_ name: String, _ value: String) -> some View {
        Tile {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 11)).foregroundStyle(theme.palette.textMuted)
                Text(value).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 8).frame(height: 40)
        }
    }
}
