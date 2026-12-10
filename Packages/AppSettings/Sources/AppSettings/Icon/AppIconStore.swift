import AppKit
import Foundation
import Observation

/// Where the app's icon is shown, so the choice can be applied without the screen.
@MainActor
protocol DockIconSurface: AnyObject {
    /// The appearance the Dock draws the app in now.
    var appearance: IconAppearance { get }

    /// Shows `image` as the app's icon, or the bundle's own icon when `image` is `nil`.
    func show(_ image: NSImage?)

    /// Calls `handler` each time the appearance changes, until the surface goes.
    func observeAppearance(_ handler: @escaping @MainActor () -> Void)
}

/// The Dock, through the application.
@MainActor
final class SystemDockIcon: DockIconSurface {
    private var observation: NSKeyValueObservation?

    init() {}

    var appearance: IconAppearance { IconAppearance(NSApplication.shared.effectiveAppearance) }

    func show(_ image: NSImage?) {
        NSApplication.shared.applicationIconImage = image
    }

    func observeAppearance(_ handler: @escaping @MainActor () -> Void) {
        observation = NSApplication.shared.observe(\.effectiveAppearance) { _, _ in
            MainActor.assumeIsolated { handler() }
        }
    }
}

/// The icon the person chose for the app, kept on this Mac and shown in the Dock.
///
/// The Dock forgets an icon given while the app runs, so the app applies the choice at every launch with
/// ``applyChoice()``. The standard icon is the bundle's own, so choosing it hands the Dock back to the bundle, which
/// keeps every appearance the system gives the icon: light, dark, clear and tinted. Any other icon is a picture the app
/// draws, so it is drawn again for the light or dark appearance each time the appearance changes.
@MainActor
@Observable
public final class AppIconStore {
    /// The key the choice is stored under.
    static let storageKey = "preferences.appIcon"

    public var choice: AppIconChoice {
        didSet {
            defaults.set(choice.rawValue, forKey: Self.storageKey)
            applyChoice()
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let surface: any DockIconSurface
    @ObservationIgnored private var isObserving = false

    public convenience init(defaults: UserDefaults) {
        self.init(defaults: defaults, surface: SystemDockIcon())
    }

    init(defaults: UserDefaults, surface: any DockIconSurface) {
        self.defaults = defaults
        self.surface = surface
        choice = defaults.string(forKey: Self.storageKey).flatMap(AppIconChoice.init(rawValue:)) ?? .standard
    }

    /// Shows the chosen icon.
    ///
    /// The app calls this once at launch. The standard icon is shown by handing the Dock back to the bundle.
    public func applyChoice() {
        if !isObserving {
            isObserving = true
            surface.observeAppearance { [weak self] in self?.appearanceChanged() }
        }
        show()
    }

    private func appearanceChanged() {
        if choice != .standard { show() }
    }

    private func show() {
        surface.show(choice == .standard ? nil : choice.dockImage(for: surface.appearance))
    }
}
