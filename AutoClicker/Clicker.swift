import CoreGraphics
import Foundation

enum MouseButton: String, Codable, CaseIterable, Identifiable, Sendable {
    case left
    case right
    case middle

    var id: Self { self }

    var title: String { rawValue.capitalized }

    fileprivate var cgButton: CGMouseButton {
        switch self {
        case .left: .left
        case .right: .right
        case .middle: .center
        }
    }

    fileprivate var downType: CGEventType {
        switch self {
        case .left: .leftMouseDown
        case .right: .rightMouseDown
        case .middle: .otherMouseDown
        }
    }

    fileprivate var upType: CGEventType {
        switch self {
        case .left: .leftMouseUp
        case .right: .rightMouseUp
        case .middle: .otherMouseUp
        }
    }
}

/// A snapshot of what to click, where, how often and when to stop.
struct ClickJob: Sendable, Equatable {
    enum Stop: Sendable, Equatable {
        case never
        case afterClicks(Int)
        case afterTime(milliseconds: Int)
    }

    /// Each wait between clicks is drawn from this range, in milliseconds.
    var delay: ClosedRange<Int>
    var button: MouseButton
    var isDouble: Bool
    /// `nil` clicks wherever the pointer is.
    var location: CGPoint?
    var stop: Stop

    var nextDelayNanoseconds: UInt64 {
        UInt64(max(1, Int.random(in: delay))) * 1_000_000
    }
}

/// A value shared between the main thread and the click thread.
final class Locked<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Value

    init(_ value: Value) { _value = value }

    var value: Value {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}

/// Screen area (in global CoreGraphics coordinates) where clicks are suppressed — the app's own
/// window, so the clicker never clicks its own Stop button.
typealias ExclusionZone = Locked<CGRect?>

/// One run of the auto clicker on a dedicated high-priority thread. Create a new session for
/// every start; a stopped session can't be restarted. The job can be changed while it runs.
final class ClickSession: @unchecked Sendable {
    private let job: Locked<ClickJob>
    private let exclusionZone: ExclusionZone
    private let stopSignal = DispatchSemaphore(value: 0)
    private let onProgress: @Sendable (Int) -> Void
    private let onFinish: @Sendable (_ count: Int, _ completed: Bool) -> Void

    /// Minimum time between progress callbacks so fast intervals don't flood the main thread.
    private static let progressThrottle: UInt64 = 50_000_000

    init(
        job: ClickJob,
        exclusionZone: ExclusionZone,
        onProgress: @escaping @Sendable (Int) -> Void,
        onFinish: @escaping @Sendable (_ count: Int, _ completed: Bool) -> Void
    ) {
        self.job = Locked(job)
        self.exclusionZone = exclusionZone
        self.onProgress = onProgress
        self.onFinish = onFinish
    }

    func start() {
        let thread = Thread { [self] in run() }
        thread.name = "AutoClicker.ClickSession"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func stop() {
        stopSignal.signal()
    }

    /// Applies new settings from the next click on.
    func update(_ newJob: ClickJob) {
        job.value = newJob
    }

    private func run() {
        let source = CGEventSource(stateID: .hidSystemState)
        let startedAt = DispatchTime.now().uptimeNanoseconds
        var count = 0
        var lastReport: UInt64 = 0
        var deadline = startedAt
        var completed = false

        while true {
            let job = job.value
            if click(job, source: source) {
                count += 1
            }

            let now = DispatchTime.now().uptimeNanoseconds
            if now - lastReport >= Self.progressThrottle {
                lastReport = now
                onProgress(count)
            }

            // Schedule against the previous deadline so the average rate doesn't drift, but don't
            // try to "catch up" with a burst if we fell behind.
            deadline = max(deadline + job.nextDelayNanoseconds, now)

            switch job.stop {
            case .never:
                break
            case .afterClicks(let limit):
                if count >= limit { completed = true }
            case .afterTime(let milliseconds):
                let end = startedAt + UInt64(milliseconds) * 1_000_000
                if deadline >= end {
                    // The next click would land after the time is up, so wait out the rest of the
                    // time and finish.
                    completed = stopSignal.wait(timeout: DispatchTime(uptimeNanoseconds: end)) == .timedOut
                    onFinish(count, completed)
                    return
                }
            }
            if completed { break }

            if stopSignal.wait(timeout: DispatchTime(uptimeNanoseconds: deadline)) == .success {
                break
            }
        }

        onFinish(count, completed)
    }

    /// Posts one click (or a double click) at the job's location or the current pointer position.
    /// Returns `false` if the click was suppressed because it would land on the app's own window.
    private func click(_ job: ClickJob, source: CGEventSource?) -> Bool {
        guard let pointer = CGEvent(source: nil)?.location else { return false }
        let location = job.location ?? pointer
        if let zone = exclusionZone.value, zone.contains(location) { return false }

        let button = job.button
        for clickState in job.isDouble ? [1, 2] : [1] {
            guard
                let down = CGEvent(mouseEventSource: source, mouseType: button.downType,
                                   mouseCursorPosition: location, mouseButton: button.cgButton),
                let up = CGEvent(mouseEventSource: source, mouseType: button.upType,
                                 mouseCursorPosition: location, mouseButton: button.cgButton)
            else { return false }
            down.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))
            up.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }

        // Clicking at a fixed spot moves the pointer there, so put it back where it was.
        if location != pointer,
           let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                              mouseCursorPosition: pointer, mouseButton: .left) {
            move.post(tap: .cghidEventTap)
        }
        return true
    }
}
