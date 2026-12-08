import AppKit
import BrowserDesign
import SwiftUI

enum Appearance: String, CaseIterable, Identifiable {
    case light = "Light"
    case dark = "Dark"
    var id: Self { self }
    var scheme: ColorScheme { self == .light ? .light : .dark }
    var nsAppearance: NSAppearance? { NSAppearance(named: self == .light ? .aqua : .darkAqua) }
}

@MainActor @Observable final class Model {
    var appearance: Appearance = .light {
        didSet { NSApp.appearance = appearance.nsAppearance }
    }
    var kind: BarKind = .formatting
    var interactive = true
    /// When set, the app shows one variant at a time and saves a picture of each, in light and dark, to this folder.
    let shootFolder: URL?
    var shootVariant: Variant = .currentClassic

    init() {
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--shoot"), arguments.indices.contains(index + 1) {
            shootFolder = URL(fileURLWithPath: arguments[index + 1])
        } else {
            shootFolder = nil
        }
    }
}

@main
struct GlassBarVariantsApp: App {
    @State private var model = Model()

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("Glass Bar Variants", id: "main") {
            Group {
                if model.shootFolder != nil {
                    ShootView(model: model)
                } else {
                    ComparisonView(model: model)
                }
            }
            .onAppear {
                NSApp.appearance = model.appearance.nsAppearance
                NSApp.activate()
            }
        }
        .defaultSize(width: 1380, height: 980)
        .windowResizability(model.shootFolder != nil ? .contentSize : .automatic)
    }
}

/// Every variant side by side, with the switches.
struct ComparisonView: View {
    @Bindable var model: Model

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20)], spacing: 20) {
                ForEach(Variant.allCases) { variant in
                    VariantCard(variant: variant, kind: model.kind, interactive: model.interactive)
                }
            }
            .padding(20)
        }
        .background(DesignColor.desk)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Appearance", selection: $model.appearance) {
                    ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            ToolbarItem {
                Picker("Bar", selection: $model.kind) {
                    ForEach(BarKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .fixedSize()
            }
            ToolbarItem {
                Toggle("Glass reacts to the pointer", isOn: $model.interactive)
                    .toggleStyle(.checkbox)
            }
        }
        .preferredColorScheme(model.appearance.scheme)
    }
}

/// One variant: its name, what differs, and the bar floating over a page.
struct VariantCard: View {
    let variant: Variant
    let kind: BarKind
    let interactive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(variant.number)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(variant.isCurrent ? Color.orange.opacity(0.25) : Color.accentColor.opacity(0.2), in: Capsule())
                Text(variant.title).font(.headline)
            }
            Text(variant.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 34, alignment: .topLeading)
            PageUnderBar()
                .bottomBar {
                    VariantBar(variant: variant, kind: kind, interactive: interactive)
                }
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(DesignColor.line) }
        }
    }
}

/// For the saved pictures: one variant, with the open bar and the folded bar.
struct ShootView: View {
    let model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.shootVariant.number).font(.headline)
                Text(model.shootVariant.title).font(.headline)
                Spacer()
                Text(model.appearance.rawValue).foregroundStyle(.secondary)
            }
            Text(model.shootVariant.detail).font(.callout).foregroundStyle(.secondary)
            ForEach([BarKind.formatting, .folded]) { kind in
                PageUnderBar()
                    .bottomBar { VariantBar(variant: model.shootVariant, kind: kind, interactive: false) }
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(DesignColor.line) }
            }
        }
        .padding(20)
        .frame(width: 760)
        .background(DesignColor.desk)
        .preferredColorScheme(model.appearance.scheme)
        .task { await shoot() }
    }

    private func shoot() async {
        guard let folder = model.shootFolder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? await Task.sleep(for: .seconds(1.5))
        for appearance in Appearance.allCases {
            for (index, variant) in Variant.allCases.enumerated() {
                model.appearance = appearance
                model.shootVariant = variant
                try? await Task.sleep(for: .seconds(1.2))
                guard let window = NSApp.windows.first(where: { $0.isVisible }) else { continue }
                let name = String(format: "%02d %@ %@ (%@).png", index + 1, variant.number, variant.title, appearance.rawValue)
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                process.arguments = ["-x", "-o", "-l\(window.windowNumber)", folder.appending(path: name).path]
                try? process.run()
                process.waitUntilExit()
            }
        }
        NSApp.terminate(nil)
    }
}

/// A page with text, colour and a photograph, laid out so the bar's band crosses all three.
struct PageUnderBar: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(verbatim: "Notes from the coast road").font(.title2.weight(.semibold))
                    Text(verbatim: Self.paragraph)
                    Text(verbatim: Self.paragraph2)
                }
                .padding(24)
                HStack(spacing: 0) {
                    Color(red: 0.16, green: 0.45, blue: 0.47).frame(width: 70)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "Tuesday").font(.headline)
                        Text(verbatim: "Fog until noon, then a bright, hard light on the water and the first swallows over the cliff path. By evening the wind had dropped and the bay was flat and silver.")
                            .font(.callout)
                    }
                    .padding(12)
                    .frame(width: 190, alignment: .topLeading)
                    .frame(maxHeight: .infinity, alignment: .top)
                    LinearGradient(colors: [Color(red: 0.86, green: 0.27, blue: 0.56), Color(red: 0.62, green: 0.2, blue: 0.62)], startPoint: .top, endPoint: .bottom)
                        .overlay {
                            Image(systemName: "star.fill").font(.system(size: 34)).foregroundStyle(.white.opacity(0.35))
                                .offset(x: -10, y: 30)
                        }
                        .frame(width: 110)
                    Color(white: 0.95).frame(width: 40)
                    Photo()
                }
                .frame(height: 190)
                .foregroundStyle(DesignColor.text)
            }
            .foregroundStyle(DesignColor.text)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .defaultScrollAnchor(.bottom)
        .background(DesignColor.sheet)
    }

    static let paragraph = "The road follows the cliffs for most of the afternoon. Where it turns inland, the hedges close in and the sea is only a sound, until a gate opens onto the headland again."
    static let paragraph2 = "We stopped twice: once for the lighthouse, white against a sky that could not decide, and once for tea in a café whose windows had not been cleaned since the summer."
}

struct Photo: View {
    private static let image: NSImage? = {
        let paths = [
            "/System/Library/Desktop Pictures/.thumbnails/Big Sur Coastline.heic",
            "/System/Library/Desktop Pictures/.thumbnails/Big Sur Aerial.heic",
            "/System/Library/Desktop Pictures/Sonoma.heic",
        ]
        return paths.lazy.compactMap { NSImage(contentsOfFile: $0) }.first
    }()

    var body: some View {
        if let image = Self.image {
            Color.clear
                .overlay { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
                .clipped()
        } else {
            LinearGradient(colors: [.orange, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}
