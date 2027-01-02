import SwiftUI

/// How a photo was taken, in numbers that can be filtered by.
enum ExposureNumber: String, CaseIterable {
    case iso = "ISO", aperture = "Aperture", shutter = "Shutter speed", compensation = "Exposure compensation", focalLength = "Focal length"

    /// As photographers write it. Files can say ƒ/2.8 as 2.83, and 1/60 s as 1/59.7.
    func value(of exposure: PhotoLibrary.Exposure) -> Double? {
        switch self {
        case .iso: exposure.iso.flatMap { $0 > 0 ? Double($0) : nil }
        case .aperture: exposure.aperture.flatMap { $0 > 0 ? ($0 * 10).rounded() / 10 : nil }
        case .shutter: exposure.seconds.flatMap { $0 > 0 ? $0 < 0.3 ? 1 / (1 / $0).rounded() : ($0 * 10).rounded() / 10 : nil }
        // Cameras count in thirds or halves.
        case .compensation: exposure.compensation.map { ($0 * 6).rounded() / 6 }
        case .focalLength: exposure.focalLength.flatMap { $0 >= 1 ? $0.rounded() : nil }
        }
    }

    /// Such as "ISO 200–800".
    func name(_ range: ClosedRange<Double>) -> String {
        let (low, high) = (number(range.lowerBound), number(range.upperBound))
        let numbers = low == high ? low : self == .compensation ? "\(low) – \(high)" : "\(low)–\(high)"
        return switch self {
        case .iso: "ISO \(numbers)"
        case .aperture: "ƒ/\(numbers)"
        case .shutter: "\(numbers) s"
        case .compensation: "\(numbers) EV"
        case .focalLength: "\(numbers) mm"
        }
    }

    private func number(_ value: Double) -> String {
        if self == .shutter, value < 0.3 { return "1/\(Int((1 / value).rounded()))" }
        // ISO without the dot of thousands, as on cameras.
        let text = value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
        return self == .compensation && value > 0 ? "+\(text)" : text
    }
}

/// A slider for each number, over the photos, which change along.
struct ExposureFilter: View {
    @Environment(\.dismiss) private var dismiss
    let exposures: Set<PhotoLibrary.Exposure>
    @Binding var ranges: [ExposureNumber: ClosedRange<Double>]
    @Binding var hasFlash: Bool?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    ForEach(ExposureNumber.allCases, id: \.self) { number in
                        // Only what there are photos of, so no stop is empty.
                        let stops = Set(exposures.compactMap(number.value(of:))).sorted()
                        if stops.count > 1 { RangeSlider(number: number, stops: stops, range: $ranges[number]) }
                    }
                    if hasFlash != nil || Set(exposures.compactMap(\.hasFlash)).count > 1 {
                        Picker("Flash", selection: $hasFlash) {
                            Text("Any").tag(Bool?.none)
                            Text("With flash").tag(Bool?.some(true))
                            Text("No flash").tag(Bool?.some(false))
                        }
                        .pickerStyle(.segmented)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Exposure and focal length")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { withAnimation(.snappy) { (ranges, hasFlash) = ([:], nil) } }.disabled(ranges.isEmpty && hasFlash == nil)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done", role: .close) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
    }
}

/// Two knobs for the lowest and the highest. They stop at every number there is a photo of.
private struct RangeSlider: View {
    private enum Knob { case lowest, highest }

    let number: ExposureNumber
    let stops: [Double]
    /// Nil takes every photo, also the ones that don't say.
    @Binding var range: ClosedRange<Double>?
    @State private var held: Knob?

    private let size = CGSize(width: 34, height: 24)
    private var last: Int { stops.count - 1 }
    private var low: Int { range.flatMap { range in stops.firstIndex { $0 >= range.lowerBound } } ?? 0 }
    private var high: Int { max(low, range.flatMap { range in stops.lastIndex { $0 <= range.upperBound } } ?? last) }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(number.rawValue.translated)
                Spacer()
                Text(number.name(stops[low]...stops[high])).monospacedDigit().foregroundStyle(range == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            }
            .font(.subheadline.weight(.medium))
            .accessibilityHidden(true)
            GeometryReader { frame in
                let step = (frame.size.width - size.width) / Double(last)
                ZStack(alignment: .leading) {
                    Capsule().fill(.fill).frame(height: 6)
                    Capsule().fill(.tint).frame(width: Double(high - low) * step + size.width, height: 6).offset(x: Double(low) * step)
                    knob(.lowest).offset(x: Double(low) * step)
                    knob(.highest).offset(x: Double(high) * step)
                }
                .frame(maxHeight: .infinity)
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { drag in
                            let start = (drag.startLocation.x - size.width / 2) / step
                            // When both are in one place, the way the finger goes decides.
                            let knob = held ?? (low == high ? (drag.translation.width > 0 ? .highest : .lowest) : abs(start - Double(low)) < abs(start - Double(high)) ? .lowest : .highest)
                            held = knob
                            move(knob, to: Int(((drag.location.x - size.width / 2) / step).rounded()))
                        }
                        .onEnded { _ in held = nil }
                )
            }
            .frame(height: 32)
        }
        .sensoryFeedback(.selection, trigger: range)
    }

    private func knob(_ knob: Knob) -> some View {
        let value = stops[knob == .lowest ? low : high]
        return Capsule().fill(.white)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            .frame(width: size.width, height: size.height)
            .scaleEffect(held == knob ? 1.15 : 1)
            .animation(.snappy, value: held)
            .accessibilityElement()
            .accessibilityLabel(knob == .lowest ? Text("\(number.rawValue.translated), lowest") : Text("\(number.rawValue.translated), highest"))
            .accessibilityValue(number.name(value...value))
            .accessibilityAdjustableAction { direction in
                move(knob, to: (knob == .lowest ? low : high) + (direction == .increment ? 1 : -1))
            }
    }

    private func move(_ knob: Knob, to stop: Int) {
        let (newLow, newHigh) = knob == .lowest ? (min(max(stop, 0), high), high) : (low, max(min(stop, last), low))
        range = newLow == 0 && newHigh == last ? nil : stops[newLow]...stops[newHigh]
    }
}
