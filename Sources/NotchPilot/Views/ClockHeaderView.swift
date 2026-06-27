import SwiftUI

/// Time · weekday · date · city · weather — shown in the expanded panel header.
struct ClockHeaderView: View {
    @EnvironmentObject var weather: WeatherStore
    @EnvironmentObject var loc: LocalizationManager
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(alignment: alignment, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(time(ctx.date))
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(dateLine(ctx.date))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                if let w = weather.weather {
                    HStack(spacing: 4) {
                        Image(systemName: w.symbol).font(.system(size: 9, weight: .medium))
                        Text("\(w.city) · \(w.tempC)°").font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
    }

    private func time(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d)
    }

    private func dateLine(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = loc.language.locale
        // Locale-appropriate weekday + month + day (e.g. "周四 6月18日" / "Thu, Jun 18" / "6月18日(木)").
        f.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return f.string(from: d)
    }
}
