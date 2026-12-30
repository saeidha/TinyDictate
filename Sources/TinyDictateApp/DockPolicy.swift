import AppKit

@MainActor
enum DockPolicy {

    static func apply(isShownInDock: Bool) {

        NSApp.setActivationPolicy(isShownInDock ? .regular : .accessory)
    }
}
