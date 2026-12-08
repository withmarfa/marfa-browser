import AppKit
import BrowserDesign
import SwiftUI

@main
struct GlassBarVariantsApp: App {
    @State private var model = Model()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("Bar Explorations", id: "main") {
            RootView(model: model)
                .onAppear {
                    NSApp.appearance = model.appearance.nsAppearance
                    NSApp.activate()
                }
                .task { if model.shootFolder != nil { await shoot() } }
        }
        .defaultSize(width: 1440, height: 1000)
    }

    private func shoot() async {
        guard let folder = model.shootFolder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? await Task.sleep(for: .seconds(1.5))
        let pages = CommandLine.arguments.contains("--final") ? [Page.final] : Page.allCases.filter { $0 != .glass && $0 != .final }
        for ground in [Ground.glass, .classic] {
            for appearance in Appearance.allCases {
                for (index, page) in pages.enumerated() {
                    model.ground = ground
                    model.appearance = appearance
                    model.page = page
                    try? await Task.sleep(for: .seconds(1.2))
                    guard let window = NSApp.windows.first(where: { $0.isVisible }) else { continue }
                    let name = String(
                        format: "R2 %d %@, %@ (%@).png", index + 1, page.title, ground.rawValue, appearance.rawValue)
                    let process = Process()
                    process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                    process.arguments = ["-x", "-o", "-l\(window.windowNumber)", folder.appending(path: name).path]
                    try? process.run()
                    process.waitUntilExit()
                }
            }
        }
        NSApp.terminate(nil)
    }
}

