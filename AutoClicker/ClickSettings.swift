import CoreGraphics
import Foundation

enum TimeUnit: String, Codable, CaseIterable, Identifiable {
    case milliseconds, seconds, minutes, hours

    var id: Self { self }

    var milliseconds: Int {
        switch self {
        case .milliseconds: 1
        case .seconds: 1_000
        case .minutes: 60_000
        case .hours: 3_600_000
        }
    }

    var title: String {
        switch self {
        case .milliseconds: "milliseconds"
        case .seconds: "seconds"
        case .minutes: "minutes"
        case .hours: "hours"
        }
    }
}

/// A point in global CoreGraphics coordinates (top-left origin of the main display).
struct ScreenPoint: Codable, Equatable {
    var x: Double
    var y: Double

    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

/// Everything the user can configure in the main window. Persisted as JSON in UserDefaults.
struct ClickSettings: Codable, Equatable {
    enum ClickType: String, Codable { case single, double }
    enum Target: String, Codable { case pointer, spot }
    enum StopMode: String, Codable { case never, afterClicks, afterTime }

    var intervalValue = 100
    var intervalUnit = TimeUnit.milliseconds
    /// When on, each wait is randomly up to `variation` ms shorter or longer than the interval.
    var varies = false
    var variation = 20

    var button = MouseButton.left
    var clickType = ClickType.single

    var target = Target.pointer
    var spot: ScreenPoint?

    var stopMode = StopMode.never
    var stopClicks = 100
    var stopTimeValue = 1
    var stopTimeUnit = TimeUnit.minutes

    /// Wait `countdownSeconds` between pressing Start and the first click.
    var countdown = false
    var countdownSeconds = 3

    init() {}

    /// The interval in milliseconds, never less than 1 ms.
    var intervalMilliseconds: Int {
        max(1, intervalValue.multipliedReportingOverflow(by: intervalUnit.milliseconds).partialValue)
    }

    /// The range each wait is drawn from.
    var delayRange: ClosedRange<Int> {
        let base = intervalMilliseconds
        guard varies, variation > 0 else { return base...base }
        return max(1, base - variation)...(base + variation)
    }

    var job: ClickJob {
        let stop: ClickJob.Stop = switch stopMode {
        case .never: .never
        case .afterClicks: .afterClicks(max(1, stopClicks))
        case .afterTime: .afterTime(milliseconds: max(1, stopTimeValue) * stopTimeUnit.milliseconds)
        }
        let location: CGPoint? = target == .spot ? spot?.cgPoint : nil
        return ClickJob(
            delay: delayRange,
            button: button,
            isDouble: clickType == .double,
            location: location,
            stop: stop
        )
    }

    // Decode field by field so settings saved by an older version keep whatever still applies
    // instead of resetting everything.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        let defaults = ClickSettings()
        intervalValue = value(.intervalValue, defaults.intervalValue)
        intervalUnit = value(.intervalUnit, defaults.intervalUnit)
        varies = value(.varies, defaults.varies)
        variation = value(.variation, defaults.variation)
        button = value(.button, defaults.button)
        clickType = value(.clickType, defaults.clickType)
        target = value(.target, defaults.target)
        spot = value(.spot, defaults.spot)
        stopMode = value(.stopMode, defaults.stopMode)
        stopClicks = value(.stopClicks, defaults.stopClicks)
        stopTimeValue = value(.stopTimeValue, defaults.stopTimeValue)
        stopTimeUnit = value(.stopTimeUnit, defaults.stopTimeUnit)
        countdown = value(.countdown, defaults.countdown)
        countdownSeconds = value(.countdownSeconds, defaults.countdownSeconds)
        if target == .spot && spot == nil { target = .pointer }
    }
}

extension ClickSettings {
    private static let defaultsKey = "clickSettings"

    static func load() -> ClickSettings {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let settings = try? JSONDecoder().decode(ClickSettings.self, from: data)
        else { return ClickSettings() }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}
