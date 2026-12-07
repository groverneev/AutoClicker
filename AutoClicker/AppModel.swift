import AppKit
import Observation

@MainActor
@Observable
final class AppModel {
    var settings = ClickSettings.load() {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            if let session {
                // Edits apply to the run in progress from its next click.
                session.update(settings.job)
                runningJob = settings.job
            } else {
                resetRunDisplayForEditedSettings()
            }
        }
    }

    var hotkey = Hotkey.load() {
        didSet {
            hotkey.save()
            registerHotkey()
        }
    }

    /// While recording a new shortcut the old one is unregistered, so pressing it gets captured
    /// by the recorder instead of toggling the clicker.
    var isRecordingHotkey = false {
        didSet { registerHotkey() }
    }

    private(set) var isRunning = false
    private(set) var clickCount = 0
    private(set) var isTrusted = AccessibilityPermission.isTrusted

    /// Seconds left before the first click while the start countdown runs, otherwise `nil`.
    private(set) var countdown: Int?

    /// The job of the run in progress and when it started, for showing progress.
    private(set) var runningJob: ClickJob?
    private(set) var runStartedAt: Date?
    /// Whether the most recent run stopped by itself because it reached its click or time limit.
    private(set) var lastRunCompleted = false

    /// Running or counting down to a run.
    var isActive: Bool { isRunning || countdown != nil }

    @ObservationIgnored private let exclusionZone = ExclusionZone(nil)
    @ObservationIgnored private var session: ClickSession?
    @ObservationIgnored private var sessionID: UUID?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var activity: NSObjectProtocol?
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var windowObservers: [NSObjectProtocol] = []

    init() {
        HotkeyCenter.shared.onPress = { [weak self] in self?.toggle() }
        registerHotkey()
        watchAccessibilityPermission()
    }

    // MARK: - Start / stop

    func toggle() {
        isActive ? stop() : start()
    }

    func start() {
        guard !isActive else { return }

        isTrusted = AccessibilityPermission.isTrusted
        guard isTrusted else {
            AccessibilityPermission.requestAccess()
            return
        }

        // Commit any number the user is still typing so it's included in the job.
        window?.makeFirstResponder(nil)
        lastRunCompleted = false
        clickCount = 0

        guard settings.countdown else {
            beginSession()
            return
        }
        let seconds = max(1, settings.countdownSeconds)
        countdown = seconds
        countdownTask = Task { [weak self] in
            for remaining in stride(from: seconds, through: 1, by: -1) {
                self?.countdown = remaining
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
            }
            self?.countdown = nil
            self?.beginSession()
        }
    }

    func stop() {
        if countdown != nil {
            countdownTask?.cancel()
            countdownTask = nil
            countdown = nil
            return
        }
        session?.stop()
        // Keep the click count from the session that just ended, but stop listening to it.
        cleanUpAfterSession()
    }

    private func beginSession() {
        // Callbacks from a previous session can still arrive after a quick stop/start, so each
        // session is tagged and stale callbacks are ignored.
        let sessionID = UUID()
        let job = settings.job
        let session = ClickSession(
            job: job,
            exclusionZone: exclusionZone,
            onProgress: { [weak self] count in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.sessionProgressed(sessionID, count: count) }
                }
            },
            onFinish: { [weak self] count, completed in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.sessionFinished(sessionID, count: count, completed: completed)
                    }
                }
            }
        )
        self.session = session
        self.sessionID = sessionID
        clickCount = 0
        runningJob = job
        runStartedAt = Date()
        isRunning = true

        // Keep App Nap from throttling the click thread while the app is in the background.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical, .idleDisplaySleepDisabled],
            reason: "Auto clicking"
        )

        session.start()
    }

    private func sessionProgressed(_ id: UUID, count: Int) {
        guard id == sessionID else { return }
        clickCount = count
    }

    private func sessionFinished(_ id: UUID, count: Int, completed: Bool) {
        guard id == sessionID else { return }
        clickCount = count
        lastRunCompleted = completed
        cleanUpAfterSession()
    }

    private func cleanUpAfterSession() {
        session = nil
        sessionID = nil
        isRunning = false
        runningJob = nil
        runStartedAt = nil
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
        }
        activity = nil
    }

    /// Editing the settings clears the count from the previous run, so the window doesn't keep
    /// reporting an old result while you're setting up the next one.
    private func resetRunDisplayForEditedSettings() {
        guard !isActive else { return }
        clickCount = 0
        lastRunCompleted = false
    }

    // MARK: - Fixed spot

    /// Hides the window, lets the user click anywhere on screen, and clicks there from then on.
    func pickSpot() {
        // The overlay would catch the auto-clicks of a run in progress.
        guard !isActive else { return }
        let window = self.window
        window?.orderOut(nil)
        SpotPicker.pick { [weak self] point in
            if let self, let point {
                self.settings.spot = ScreenPoint(x: point.x.rounded(), y: point.y.rounded())
                self.settings.target = .spot
            }
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: - Hotkey

    private func registerHotkey() {
        HotkeyCenter.shared.register(isRecordingHotkey ? nil : hotkey)
    }

    func resetHotkey() {
        hotkey = .defaultShortcut
    }

    // MARK: - Accessibility

    func openAccessibilitySettings() {
        AccessibilityPermission.requestAccess()
        AccessibilityPermission.openSettings()
    }

    private func watchAccessibilityPermission() {
        Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let trusted = AccessibilityPermission.isTrusted
                if trusted != self.isTrusted {
                    self.isTrusted = trusted
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: - Window tracking

    /// Tracks the main window so clicks landing on it are suppressed.
    func attach(window: NSWindow) {
        guard window !== self.window else { return }
        self.window = window
        windowObservers.forEach(NotificationCenter.default.removeObserver)

        let names: [Notification.Name] = [
            NSWindow.didMoveNotification, NSWindow.didResizeNotification,
            NSWindow.didChangeScreenNotification, NSWindow.didMiniaturizeNotification,
            NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification,
            NSWindow.didChangeOcclusionStateNotification,
        ]
        windowObservers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateExclusionZone() }
            }
        }
        windowObservers += [NSApplication.didHideNotification, NSApplication.didUnhideNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateExclusionZone() }
            }
        }
        updateExclusionZone()
    }

    private func updateExclusionZone() {
        guard let window, window.isVisible, !window.isMiniaturized, !NSApp.isHidden,
              let primaryScreen = NSScreen.screens.first
        else {
            exclusionZone.value = nil
            return
        }
        // Convert from Cocoa (bottom-left origin) to CoreGraphics (top-left origin) coordinates.
        let frame = window.frame
        exclusionZone.value = CGRect(
            x: frame.minX,
            y: primaryScreen.frame.maxY - frame.maxY,
            width: frame.width,
            height: frame.height
        )
    }
}
