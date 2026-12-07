import AppKit
import SwiftUI

@main
struct AutoClickerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Auto Clicker", id: "main") {
            ContentView(model: model)
                .background(WindowAccessor { window in
                    // Don't open with the first number field focused and its text selected.
                    DispatchQueue.main.async { window.makeFirstResponder(nil) }
                    model.attach(window: window)
                })
        }
        .windowResizability(.contentSize)

        // Because clicks are suppressed over the app's own window and the hotkey works anywhere,
        // the window is optional: the menu bar item shows the state and can start/stop a run.
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Keep running in the menu bar when the window is closed; quit from the menu bar item.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

private struct MenuBarLabel: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "cursorarrow.click")
            if let countdown = model.countdown {
                Text("\(countdown)")
                    .monospacedDigit()
            } else if model.isRunning {
                Text(model.clickCount, format: .number.notation(.compactName))
                    .monospacedDigit()
            }
        }
        .accessibilityLabel(model.isRunning ? "Auto Clicker, clicking" : "Auto Clicker")
    }
}

private struct MenuContent: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(model.countdown != nil ? "Cancel" : model.isRunning ? "Stop Clicking" : "Start Clicking") {
            model.toggle()
        }

        Divider()

        Text(statusLine)

        if !model.isTrusted {
            Button("Grant Accessibility Access…") { model.openAccessibilitySettings() }
        }

        Divider()

        Button("Show Window") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Quit Auto Clicker") { NSApp.terminate(nil) }
    }

    private var statusLine: String {
        if let countdown = model.countdown {
            return "Starting in \(countdown)…"
        }
        if model.isRunning {
            return "Clicking — \(model.clickCount.formatted()) clicks"
        }
        if model.lastRunCompleted {
            return "Done — \(model.clickCount.formatted()) clicks"
        }
        if model.clickCount > 0 {
            return "Stopped after \(model.clickCount.formatted()) clicks"
        }
        return "Ready — \(model.hotkey.displayString) to start"
    }
}

/// Hands the hosting `NSWindow` to SwiftUI code once the view is in a window.
private struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        WindowReportingView(onWindow: onWindow)
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class WindowReportingView: NSView {
        let onWindow: (NSWindow) -> Void

        init(onWindow: @escaping (NSWindow) -> Void) {
            self.onWindow = onWindow
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                onWindow(window)
            }
        }
    }
}
