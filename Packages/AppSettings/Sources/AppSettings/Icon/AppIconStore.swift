import AppKit
import Foundation
import Observation

/// Where the app's icon is shown, so the choice can be applied without the screen.
@MainActor
public protocol DockIconSurface: AnyObject {
    /// Shows `image` as the app's icon, or the bundle's own icon when `image` is `nil`.
    func show(_ image: NSImage?)
}

/// The Dock, through the application.
@MainActor
public final class SystemDockIcon: DockIconSurface {
    public init() {}

    public func show(_ image: NSImage?) {
        NSApplication.shared.applicationIconImage = image
    }
}

/// The icon the person chose for the app, kept on this Mac and shown in the Dock.
///
/// The Dock forgets an icon given while the app runs, so the app applies the choice at every launch with
/// ``applyChoice()``. The standard icon is the bundle's own, so choosing it hands the Dock back to the bundle.
@MainActor
@Observable
public final class AppIconStore {
    /// The key the choice is stored under.
    public static let storageKey = "preferences.appIcon"

    public var choice: AppIconChoice {
        didSet {
            defaults.set(choice.rawValue, forKey: Self.storageKey)
            applyChoice()
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let surface: any DockIconSurface

    public init(defaults: UserDefaults = .standard, surface: any DockIconSurface = SystemDockIcon()) {
        self.defaults = defaults
        self.surface = surface
        choice = defaults.string(forKey: Self.storageKey).flatMap(AppIconChoice.init(rawValue:)) ?? .standard
    }

    /// Shows the chosen icon.
    ///
    /// The app calls this once at launch. The standard icon is shown by handing the Dock back to the bundle.
    public func applyChoice() {
        surface.show(choice == .standard ? nil : choice.dockImage)
    }
}
