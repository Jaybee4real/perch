import SwiftUI
import AppKit

enum LaptopScreen {
    static var current: NSScreen? {
        NSScreen.screens.first { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let display = screen.deviceDescription[key] as? CGDirectDisplayID else { return false }
            return CGDisplayIsBuiltin(display) != 0
        }
    }

    static func lockedFrame(panel: NSRect, from source: NSRect, to laptop: NSRect, visible: NSRect) -> NSRect {
        let gapFromRight = max(source.maxX - panel.maxX, 0)
        let left = min(max(laptop.maxX - gapFromRight - panel.width, visible.minX), visible.maxX - panel.width)
        return NSRect(x: left, y: visible.maxY - panel.height, width: panel.width, height: panel.height)
    }
}

struct LaptopLock: NSViewRepresentable {
    let locked: Bool
    let onHeight: (CGFloat) -> Void

    func makeNSView(context: Context) -> LockView { LockView() }

    func updateNSView(_ view: LockView, context: Context) {
        view.onHeight = onHeight
        view.locked = locked
    }

    final class LockView: NSView {
        var onHeight: (CGFloat) -> Void = { _ in }
        var locked = true { didSet { if locked != oldValue { apply() } } }
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            guard let window else { return }
            let names = [NSWindow.didMoveNotification, NSWindow.didResizeNotification,
                         NSWindow.didBecomeKeyNotification, NSWindow.didChangeScreenNotification]
            observers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: nil) { [weak self] _ in
                    self?.apply()
                }
            }
            apply()
        }

        private func stopObserving() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
        }

        private func apply() {
            guard let window else { return }
            let laptop = locked ? LaptopScreen.current : nil
            if let screen = laptop ?? window.screen {
                let height = screen.visibleFrame.height - 8
                DispatchQueue.main.async { self.onHeight(height) }
            }
            guard let laptop, let source = window.screen, source != laptop else { return }
            window.setFrame(LaptopScreen.lockedFrame(panel: window.frame, from: source.frame,
                                                     to: laptop.frame, visible: laptop.visibleFrame), display: true)
        }

        deinit { stopObserving() }
    }
}

struct PanelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
