import AppKit
import SwiftUI

/// Covers every screen with a dim overlay and a crosshair; the next click picks a spot in global
/// CoreGraphics coordinates. Escape (or a right-click) cancels.
@MainActor
enum SpotPicker {
    private static var windows: [NSWindow] = []
    private static var completion: ((CGPoint?) -> Void)?

    static func pick(completion: @escaping (CGPoint?) -> Void) {
        guard windows.isEmpty else { return }
        self.completion = completion

        let mouseScreen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        windows = NSScreen.screens.map { screen in
            let window = OverlayWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.level = .screenSaver
            window.isOpaque = false
            window.backgroundColor = NSColor.black.withAlphaComponent(0.25)
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            window.isReleasedWhenClosed = false

            let content = PickerView(frame: NSRect(origin: .zero, size: screen.frame.size))
            content.onFinish = finish
            let hint = NSHostingView(rootView: PickerHint())
            hint.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(hint)
            NSLayoutConstraint.activate([
                hint.centerXAnchor.constraint(equalTo: content.centerXAnchor),
                hint.topAnchor.constraint(equalTo: content.topAnchor, constant: 96),
            ])
            window.contentView = content
            window.setFrame(screen.frame, display: false)
            return window
        }

        NSApp.activate(ignoringOtherApps: true)
        for window in windows {
            window.orderFrontRegardless()
        }
        let keyWindow = windows[NSScreen.screens.firstIndex { $0 == mouseScreen } ?? 0]
        keyWindow.makeKey()
        keyWindow.makeFirstResponder(keyWindow.contentView)
        NSCursor.crosshair.push()
    }

    private static func finish(_ point: CGPoint?) {
        NSCursor.pop()
        windows.forEach { $0.orderOut(nil) }
        windows = []
        let completion = completion
        self.completion = nil
        completion?(point)
    }

    private final class OverlayWindow: NSWindow {
        override var canBecomeKey: Bool { true }
    }

    private final class PickerView: NSView {
        var onFinish: ((CGPoint?) -> Void)?

        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .crosshair)
        }

        override func mouseDown(with event: NSEvent) {
            onFinish?(CGEvent(source: nil)?.location)
        }

        override func rightMouseDown(with event: NSEvent) {
            onFinish?(nil)
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 { // Escape
                onFinish?(nil)
            } else {
                super.keyDown(with: event)
            }
        }
    }
}

private struct PickerHint: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("Click the spot Auto Clicker should click")
            Text("esc to cancel")
                .foregroundStyle(.secondary)
        }
        .font(.system(size: 13))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}
