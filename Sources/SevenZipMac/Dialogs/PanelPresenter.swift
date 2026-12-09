import AppKit
import SwiftUI

/// Shows SwiftUI content in its own panel – either as a sheet on a browser
/// window or as a free-standing window (e.g. when started from a Finder service).
@MainActor
enum PanelPresenter {
    private static var open: [ObjectIdentifier: NSWindow] = [:]

    @discardableResult
    static func present<V: View>(
        title: String,
        parent: NSWindow?,
        asSheet: Bool = true,
        resizable: Bool = false,
        @ViewBuilder content: (_ close: @escaping () -> Void) -> V
    ) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable]
        if resizable { style.insert(.resizable) }
        let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300),
                             styleMask: style, backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = false

        let useSheet = asSheet && parent != nil && parent?.attachedSheet == nil
        let closeAction: () -> Void = { [weak window, weak parent] in
            guard let window else { return }
            if useSheet, let parent {
                parent.endSheet(window)
            }
            window.orderOut(nil)
            window.close()
            open[ObjectIdentifier(window)] = nil
        }

        let hosting = NSHostingController(rootView: content(closeAction))
        hosting.sizingOptions = [.preferredContentSize]
        window.contentViewController = hosting
        window.setContentSize(hosting.view.fittingSize)
        open[ObjectIdentifier(window)] = window

        if useSheet, let parent {
            parent.beginSheet(window)
        } else {
            window.center()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        }
        return window
    }
}

/// A plain window (not a sheet) that stays around, e.g. hash results or properties.
@MainActor
enum InfoWindow {
    static func show<V: View>(title: String, width: CGFloat = 520, height: CGFloat = 420, @ViewBuilder content: () -> V) {
        PanelPresenter.present(title: title, parent: nil, asSheet: false, resizable: true) { close in
            content()
                .frame(minWidth: width, idealWidth: width, minHeight: height, idealHeight: height)
                .onExitCommand { close() }
        }
    }
}
