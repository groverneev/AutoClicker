import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            if !model.isTrusted {
                permissionNotice
                Divider()
            }

            Form {
                Section { timingRows }
                Section { clickRows }
                Section { runRows }
            }
            .formStyle(.columns)
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 24)

            Divider()
            StatusBar(model: model)
        }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Extra space between the timing, clicking and run groups.
    private static let groupSpacing: CGFloat = 12

    // MARK: - Rows

    @ViewBuilder
    private var timingRows: some View {
        LabeledContent("Click every:") {
            HStack(spacing: 8) {
                NumberField(value: $model.settings.intervalValue, range: 1...999_999)
                Picker("Unit", selection: $model.settings.intervalUnit) {
                    ForEach(TimeUnit.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .fixedSize()
            }
        }

        LabeledContent {
            HStack(spacing: 8) {
                Toggle("Vary by up to ±", isOn: $model.settings.varies)
                NumberField(value: $model.settings.variation, range: 1...999_999, width: 56)
                    .disabled(!model.settings.varies)
                Text("ms")
                    .foregroundStyle(model.settings.varies ? .primary : .tertiary)
            }
        } label: {
            EmptyView()
        }

        LabeledContent {
            VStack(alignment: .leading, spacing: 8) {
                RhythmStrip(
                    delay: model.settings.delayRange,
                    isDouble: model.settings.clickType == .double,
                    litIndex: model.isRunning ? model.clickCount : nil
                )
                .frame(width: 280, height: 16)
                Text(rhythmCaption)
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 4)
        } label: {
            EmptyView()
        }
    }

    @ViewBuilder
    private var clickRows: some View {
        Picker("Button:", selection: $model.settings.button) {
            Text("Left").tag(MouseButton.left)
            Text("Middle").tag(MouseButton.middle)
            Text("Right").tag(MouseButton.right)
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .padding(.top, Self.groupSpacing)

        Picker("Click:", selection: $model.settings.clickType) {
            Text("Single").tag(ClickSettings.ClickType.single)
            Text("Double").tag(ClickSettings.ClickType.double)
        }
        .pickerStyle(.segmented)
        .fixedSize()

        Picker("Click at:", selection: targetBinding) {
            Text("The pointer").tag(ClickSettings.Target.pointer)
            spotLabel.tag(ClickSettings.Target.spot)
        }
        .pickerStyle(.radioGroup)
        .disabled(model.isActive)
    }

    /// "A fixed spot", followed by its coordinates once one has been picked.
    private var spotLabel: Text {
        guard let spot = model.settings.spot, model.settings.target == .spot else {
            return Text("A fixed spot")
        }
        return Text("A fixed spot  ")
            + Text("x \(Int(spot.x)), y \(Int(spot.y))").foregroundColor(.secondary).monospacedDigit()
    }

    @ViewBuilder
    private var runRows: some View {
        LabeledContent("Stop:") {
            HStack(spacing: 8) {
                Picker("Stop", selection: stopsBinding) {
                    Text("Never").tag(false)
                    Text("After").tag(true)
                }
                .labelsHidden()
                .fixedSize()

                if model.settings.stopMode != .never {
                    NumberField(value: stopValueBinding, range: 1...1_000_000)
                    Picker("Stop unit", selection: stopUnitBinding) {
                        Text("clicks").tag(StopUnit.clicks)
                        ForEach(TimeUnit.allCases.filter { $0 != .milliseconds }) { unit in
                            Text(unit.title).tag(StopUnit.time(unit))
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
        }
        .padding(.top, Self.groupSpacing)

        LabeledContent("Start:") {
            HStack(spacing: 8) {
                Toggle("Wait", isOn: $model.settings.countdown)
                NumberField(value: $model.settings.countdownSeconds, range: 1...60, width: 44)
                    .disabled(!model.settings.countdown)
                Text("seconds before clicking")
                    .foregroundStyle(model.settings.countdown ? .primary : .tertiary)
            }
        }
    }

    private var permissionNotice: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text("Auto Clicker needs Accessibility access to click in other apps")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Open Settings…", action: model.openAccessibilitySettings)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: - Bindings and text

    /// Choosing "A fixed spot" goes straight to picking it on screen; cancelling keeps the pointer.
    private var targetBinding: Binding<ClickSettings.Target> {
        Binding(
            get: { model.settings.target },
            set: { target in
                if target == .spot {
                    model.pickSpot()
                } else {
                    model.settings.target = target
                }
            }
        )
    }

    private enum StopUnit: Hashable {
        case clicks
        case time(TimeUnit)
    }

    private var stopsBinding: Binding<Bool> {
        Binding(
            get: { model.settings.stopMode != .never },
            set: { model.settings.stopMode = $0 ? .afterClicks : .never }
        )
    }

    private var stopUnitBinding: Binding<StopUnit> {
        Binding(
            get: {
                model.settings.stopMode == .afterTime ? .time(model.settings.stopTimeUnit) : .clicks
            },
            set: { unit in
                switch unit {
                case .clicks:
                    model.settings.stopMode = .afterClicks
                case .time(let timeUnit):
                    model.settings.stopMode = .afterTime
                    model.settings.stopTimeUnit = timeUnit
                }
            }
        )
    }

    private var stopValueBinding: Binding<Int> {
        model.settings.stopMode == .afterTime
            ? $model.settings.stopTimeValue
            : $model.settings.stopClicks
    }

    /// The rate in words, e.g. "10 clicks a second" or "a double click every 1.5–2.5 s".
    private var rhythmCaption: String {
        let range = model.settings.delayRange
        let noun = model.settings.clickType == .double ? "double clicks" : "clicks"
        if range.upperBound < 1_000 {
            let fastest = Self.rate(range.lowerBound)
            let slowest = Self.rate(range.upperBound)
            let rate = fastest == slowest ? fastest : "\(slowest)–\(fastest)"
            return "\(rate) \(noun) a second"
        }
        let single = model.settings.clickType == .double ? "a double click" : "a click"
        let shortest = Self.duration(range.lowerBound)
        let longest = Self.duration(range.upperBound)
        return shortest == longest ? "\(single.capitalizedFirst) every \(shortest)"
            : "\(single.capitalizedFirst) every \(shortest)–\(longest)"
    }

    private static func rate(_ milliseconds: Int) -> String {
        let perSecond = 1_000 / Double(milliseconds)
        return perSecond.formatted(.number.precision(.fractionLength(0...(perSecond < 10 ? 1 : 0))))
    }

    private static func duration(_ milliseconds: Int) -> String {
        let seconds = Double(milliseconds) / 1_000
        if seconds < 120 {
            return seconds.formatted(.number.precision(.fractionLength(0...1))) + " s"
        }
        let minutes = seconds / 60
        if minutes < 120 {
            return minutes.formatted(.number.precision(.fractionLength(0...1))) + " min"
        }
        return (minutes / 60).formatted(.number.precision(.fractionLength(0...1))) + " h"
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Status bar

/// The strip along the bottom: what's happening, the shortcut, and Start/Stop.
private struct StatusBar: View {
    let model: AppModel

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if model.isRunning {
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 8, height: 8)
                    }
                    Text(title)
                        .fontWeight(.medium)
                    detail
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                HotkeyRecorderButton(model: model)
            }

            Spacer(minLength: 0)

            Button(action: model.toggle) {
                Text(model.countdown != nil ? "Cancel" : model.isRunning ? "Stop" : "Start")
                    .frame(minWidth: 64)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help(model.isActive ? "Stop clicking" : "Start clicking")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var title: String {
        if let countdown = model.countdown { return "Starting in \(countdown)" }
        if model.isRunning { return "Clicking" }
        if model.lastRunCompleted { return "Done" }
        return model.clickCount > 0 ? "Stopped" : "Ready"
    }

    @ViewBuilder
    private var detail: some View {
        if model.isRunning, let job = model.runningJob {
            switch job.stop {
            case .never:
                Text(clicks(model.clickCount))
            case .afterClicks(let limit):
                Text("\(min(model.clickCount, limit).formatted()) of \(limit.formatted())")
            case .afterTime(let milliseconds):
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("\(clicks(model.clickCount)) · \(timeLeft(milliseconds, at: context.date)) left")
                }
            }
        } else if model.countdown == nil && model.clickCount > 0 {
            Text(clicks(model.clickCount))
        }
    }

    private func clicks(_ count: Int) -> String {
        count == 1 ? "1 click" : "\(count.formatted()) clicks"
    }

    private func timeLeft(_ milliseconds: Int, at date: Date) -> String {
        let elapsed = date.timeIntervalSince(model.runStartedAt ?? date)
        let left = max(0, Double(milliseconds) / 1_000 - elapsed)
        return Duration.seconds(left.rounded(.up)).formatted(.time(pattern: left >= 3_600 ? .hourMinuteSecond : .minuteSecond))
    }
}

// MARK: - Components

/// A row of ticks showing the rhythm of the clicks: evenly spaced for a fixed interval, uneven
/// when the timing varies, and paired for double clicks. While running, a short trail of ticks
/// lights up in time with the clicks.
private struct RhythmStrip: View {
    let delay: ClosedRange<Int>
    let isDouble: Bool
    /// The click count of the run in progress, or `nil` when idle.
    let litIndex: Int?

    private let tickCount = 32
    private let trail = 8

    var body: some View {
        Canvas { context, size in
            let spacing = size.width / CGFloat(tickCount)
            let middle = Double(delay.lowerBound + delay.upperBound) / 2
            let spread = min(0.9, Double(delay.upperBound - delay.lowerBound) / 2 / max(middle, 1))
            let head = litIndex.flatMap { $0 > 0 ? ($0 - 1) % tickCount : nil }

            for index in 0..<tickCount {
                let offset = Self.jitter(index) * spread * spacing * 0.5
                let x = (CGFloat(index) + 0.5) * spacing + offset
                let color: Color
                if let head, case let distance = (head - index + tickCount) % tickCount, distance < trail {
                    color = Color.accentColor.opacity(1 - Double(distance) / Double(trail) * 0.8)
                } else {
                    color = Color.primary.opacity(0.22)
                }
                let lines: [CGFloat] = isDouble ? [x - 1.75, x + 1.75] : [x]
                let width: CGFloat = isDouble ? 1.5 : 2
                for lineX in lines {
                    let rect = CGRect(x: lineX - width / 2, y: 0, width: width, height: size.height)
                    context.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(color))
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// A fixed pseudo-random value in -1...1 per tick, so the strip doesn't reshuffle on redraw.
    private static func jitter(_ index: Int) -> Double {
        let value = sin(Double(index + 1) * 12.9898) * 43_758.5453
        return (value - value.rounded(.down)) * 2 - 1
    }
}

/// A compact number box that keeps its value inside `range`.
private struct NumberField: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var width: CGFloat = 72

    var body: some View {
        TextField("", value: clamped, format: .number.grouping(.never))
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: width)
    }

    private var clamped: Binding<Int> {
        Binding(get: { value }, set: { value = min(range.upperBound, max(range.lowerBound, $0)) })
    }
}
