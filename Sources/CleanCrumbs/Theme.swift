import SwiftUI
import AppKit

enum Theme {
    static let back = Color(red: 0.10, green: 0.09, blue: 0.085)
    static let side = Color(red: 0.15, green: 0.14, blue: 0.135)
    static let card = Color(red: 0.16, green: 0.15, blue: 0.145)
    static let accent = LinearGradient(colors: [.blue, .blue.opacity(0.75)], startPoint: .leading, endPoint: .trailing)
}

extension View {
    func card() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
    }
}

struct Pill: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.callout.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 7)
            .background(Theme.accent, in: Capsule()).foregroundStyle(.white)
            .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.7 : 1)
    }
}

struct Stat: View {
    let title: String, value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.system(size: 26, weight: .bold, design: .rounded))
        }
        .card()
    }
}

struct Ring: View {
    let fraction: Double
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.1), lineWidth: 10)
            Circle().trim(from: 0, to: min(fraction, 1))
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(fraction.formatted(.percent.precision(.fractionLength(0)))).font(.title.bold())
        }
        .frame(width: 130, height: 130)
    }
}

struct Slice: Shape {
    let start: Double, end: Double
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        p.move(to: c)
        p.addArc(center: c, radius: min(r.width, r.height) / 2, startAngle: .degrees(start * 360 - 90),
                 endAngle: .degrees(end * 360 - 90), clockwise: false)
        p.closeSubpath()
        return p
    }
}

struct SizeChart: View {
    let title: String
    let data: [(name: String, size: Int64)]
    private let colors: [Color] = [.teal, .blue, .purple, .pink, .orange, .yellow, .green, .gray]

    var rows: [(name: String, size: Int64)] {
        let rest = data.dropFirst(7).reduce(0) { $0 + $1.size }
        return Array(data.prefix(7)) + (rest > 0 ? [(name: "Other", size: rest)] : [])
    }
    func share(_ count: Int) -> Double {
        let total = rows.reduce(0) { $0 + $1.size }
        return Double(rows.prefix(count).reduce(0) { $0 + $1.size }) / Double(max(total, 1))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            HStack(alignment: .top, spacing: 20) {
                ZStack {
                    ForEach(rows.indices, id: \.self) { i in
                        Slice(start: share(i), end: share(i + 1)).fill(colors[i])
                    }
                }
                .frame(width: 150, height: 150)
                .overlay(Circle().fill(Theme.card).padding(38))
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(rows.indices, id: \.self) { i in
                        HStack {
                            Circle().fill(colors[i]).frame(width: 10, height: 10)
                            Text(rows[i].name).lineLimit(1)
                            Spacer()
                            Text("\((Double(rows[i].size) / 1_000_000).formatted(.number.precision(.fractionLength(1)))) MB").monospacedDigit()
                        }
                    }
                }
            }
        }
        .card()
    }
}
