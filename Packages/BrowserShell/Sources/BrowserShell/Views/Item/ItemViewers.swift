import AVFoundation
import AVKit
import AppKit
import BrowserCore
import BrowserDesign
import Observation
import PDFKit
import SwiftUI
import WebKit

typealias DesignWords = BrowserDesign.Words

/// A picture, fitted to the page or at a zoom, with the bottom bar's zoom.
struct PictureViewer: View {
    let url: URL
    @State private var zoom: Double?
    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                ScrollView([.horizontal, .vertical]) {
                    if let zoom {
                        Image(nsImage: image)
                            .resizable()
                            .frame(width: image.size.width * zoom, height: image.size.height * zoom)
                            .clipShape(.rect(cornerRadius: Radius.row))
                    } else {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .clipShape(.rect(cornerRadius: Radius.row))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .defaultScrollAnchor(.center)
                .bottomBar { ZoomBar(zoom: $zoom) }
            } else if failed {
                ViewerProblem()
            } else {
                LoadingSpinner(Text(verbatim: ItemWords.readingFile))
            }
        }
        .task(id: url) {
            image = nil
            failed = false
            let loaded = await Self.read(url)
            image = loaded
            failed = loaded == nil
        }
    }

    @concurrent private static func read(_ url: URL) async -> NSImage? { NSImage(contentsOf: url) }
}

/// The zoom of a picture or a saved web page: the bottom bar's minus, value and plus.
struct ZoomBar: View {
    @Binding var zoom: Double?
    @State private var isFolded = false
    private static let steps: [Double] = [0.25, 0.5, 0.75, 1, 1.5, 2, 4]

    var body: some View {
        BottomBar(isFolded: $isFolded) {
            BarButton(.minus, .zoomOut, iconSize: IconSize.smallButton) { step(-1) }
            Menu {
                Button(DesignWords.fit.string) { zoom = nil }
                ForEach(Self.steps, id: \.self) { value in
                    Button(Self.percent(value)) { zoom = value }
                }
            } label: {
                Text(zoom.map(Self.percent) ?? DesignWords.fit.string)
            }
            .menuStyle(.button)
            .buttonStyle(BarValueButtonStyle())
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(Text(DesignWords.zoom))
            BarButton(.plus, .zoomIn, iconSize: IconSize.smallButton) { step(1) }
        } folded: {
            Text(zoom.map(Self.percent) ?? DesignWords.fit.string).textStyle(.body)
        }
    }

    private func step(_ direction: Int) {
        let current = zoom ?? 1
        let next =
            direction > 0
            ? Self.steps.first(where: { $0 > current + 0.001 }) : Self.steps.last(where: { $0 < current - 0.001 })
        if let next { zoom = next }
    }

    static func percent(_ value: Double) -> String { value.formatted(.percent.precision(.fractionLength(0))) }
}

/// What a viewer says when it cannot show the file.
struct ViewerProblem: View {
    var title = ItemWords.cantShowFile
    var hint: String? = ItemWords.cantShowFileHint

    var body: some View {
        EmptyState(Text(verbatim: title), detail: hint.map { Text(verbatim: $0) })
    }
}

// MARK: PDF

/// What a PDF page shows and asks of the system's PDF view.
@MainActor
@Observable
final class PDFControl {
    private(set) var page = 1
    private(set) var pageCount = 0
    private(set) var zoom: Double = 1
    private(set) var isFitted = true
    @ObservationIgnored weak var view: PDFView?

    func attach(_ view: PDFView) {
        self.view = view
        refresh()
    }

    func refresh() {
        guard let view, let document = view.document else { return }
        pageCount = document.pageCount
        if let current = view.currentPage { page = document.index(for: current) + 1 }
        zoom = Double(view.scaleFactor)
        isFitted = view.autoScales
    }

    func next() { view?.goToNextPage(nil) }
    func previous() { view?.goToPreviousPage(nil) }
    func zoomIn() { view?.zoomIn(nil) }
    func zoomOut() { view?.zoomOut(nil) }
    func fit() {
        view?.autoScales = true
        refresh()
    }
    func setZoom(_ value: Double) {
        view?.autoScales = false
        view?.scaleFactor = CGFloat(value)
        refresh()
    }
}

/// The system's PDF view, which SwiftUI has no view for.
struct PDFPageView: NSViewRepresentable {
    let url: URL
    let control: PDFControl

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.document = PDFDocument(url: url)
        control.attach(view)
        context.coordinator.observe(view, control)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
            control.attach(view)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator {
        private var tokens: [any NSObjectProtocol] = []

        func observe(_ view: PDFView, _ control: PDFControl) {
            for name in [Notification.Name.PDFViewPageChanged, .PDFViewScaleChanged] {
                tokens.append(
                    NotificationCenter.default.addObserver(forName: name, object: view, queue: .main) { _ in
                        MainActor.assumeIsolated { control.refresh() }
                    })
            }
        }

        isolated deinit {
            tokens.forEach { NotificationCenter.default.removeObserver($0) }
        }
    }
}

/// A PDF, with the bottom bar's page and zoom.
///
/// The page count is passed on again when the file changes, even to the same count.
struct PDFViewer: View {
    let url: URL
    /// Told the page count of the file, which the viewer already read to show it.
    let facts: ItemFileFactsModel
    @State private var control = PDFControl()
    @State private var isFolded = false

    private struct PagesKey: Equatable {
        let url: URL
        let count: Int
    }

    var body: some View {
        PDFPageView(url: url, control: control)
            .onChange(of: PagesKey(url: url, count: control.pageCount), initial: true) { _, key in
                facts.setPages(key.count)
            }
            .bottomBar {
                BottomBar(isFolded: $isFolded) {
                    BarButton(.chevronUp, .previousPage, iconSize: IconSize.smallButton) { control.previous() }
                        .disabled(control.page <= 1)
                    BarValue(Text(DesignWords.page(control.page, of: max(control.pageCount, 1))), .page) {}
                    BarButton(.chevronDown, .nextPage, iconSize: IconSize.smallButton) { control.next() }
                        .disabled(control.page >= control.pageCount)
                    BarGap()
                    BarButton(.minus, .zoomOut, iconSize: IconSize.smallButton) { control.zoomOut() }
                    Menu {
                        Button(DesignWords.fit.string) { control.fit() }
                        ForEach([0.5, 0.75, 1, 1.5, 2], id: \.self) { value in
                            Button(ZoomBar.percent(value)) { control.setZoom(value) }
                        }
                    } label: {
                        Text(control.isFitted ? DesignWords.fit.string : ZoomBar.percent(control.zoom))
                    }
                    .menuStyle(.button)
                    .buttonStyle(BarValueButtonStyle())
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel(Text(DesignWords.zoom))
                    BarButton(.plus, .zoomIn, iconSize: IconSize.smallButton) { control.zoomIn() }
                } folded: {
                    BarValue(Text(DesignWords.page(control.page, of: max(control.pageCount, 1))), .page) {}
                }
            }
    }
}

// MARK: Web page

/// Lets a saved page show itself and nothing else: a link goes to the default browser.
struct SavedPageNavigation: WebPage.NavigationDeciding {
    let file: URL

    func decidePolicy(
        for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences
    ) async -> WKNavigationActionPolicy {
        guard let target = action.request.url else { return .cancel }
        if Self.isSame(target, file) { return .allow }
        if action.navigationType == .linkActivated, ["http", "https", "mailto"].contains(target.scheme?.lowercased()) {
            NSWorkspace.shared.open(target)
        }
        return .cancel
    }

    /// Whether `target` is the saved file itself, ignoring a fragment.
    static func isSame(_ target: URL, _ file: URL) -> Bool {
        target.isFileURL && target.standardizedFileURL.path == file.standardizedFileURL.path
    }
}

/// A saved web page, read without running its scripts, loading nothing from the network and keeping no page data,
/// with the bottom bar's zoom.
///
/// The one exception is its pictures from websites, as Settings > General > Load pictures from websites says: Always
/// loads them, Never doesn't, and Ask shows a notice whose Load Pictures loads them for this page while it shows. A
/// change of the setting applies to the page at once, which loads again.
struct WebPageViewer: View {
    let url: URL
    let pictures: WebPictureLoading
    @State private var page: WebPage?
    /// The page's zoom, where Fit is the page at its own size, which already fits the width.
    @State private var zoom: Double? = 1
    /// Whether the person chose Load Pictures on this page's notice.
    @State private var picturesChosen = false
    /// Whether the loaded page shows pictures from websites, which the notice offers to load.
    @State private var hasWebPictures = false
    @State private var noticeDismissed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the zoom follows: the zoom chosen, and each load, which draws the page again at its own size.
    private struct ZoomKey: Hashable {
        let zoom: Double?
        let isLoading: Bool
    }

    /// What makes the page again: the file, and whether its pictures from websites may load.
    private struct LoadKey: Hashable {
        let url: URL
        let loadsWebPictures: Bool
    }

    private var loadsWebPictures: Bool {
        switch pictures {
        case .always: true
        case .never: false
        case .ask: picturesChosen
        }
    }

    private var showsNotice: Bool {
        pictures == .ask && !picturesChosen && hasWebPictures && !noticeDismissed
    }

    /// Blocks every load, then lets through only files in the folder that holds the saved page's own copy, and, with
    /// `webPictures`, pictures from websites.
    static func rules(for file: URL, webPictures: Bool = false) -> String {
        let folder = file.deletingLastPathComponent().absoluteString
        var rules: [[String: Any]] = [
            ["trigger": ["url-filter": ".*"], "action": ["type": "block"]],
            [
                "trigger": ["url-filter": "^" + NSRegularExpression.escapedPattern(for: folder)],
                "action": ["type": "ignore-previous-rules"],
            ],
        ]
        if webPictures {
            rules.append([
                "trigger": ["url-filter": "^https?://", "resource-type": ["image"]],
                "action": ["type": "ignore-previous-rules"],
            ])
        }
        let data = (try? JSONSerialization.data(withJSONObject: rules)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// Says whether the page shows a picture from a website.
    ///
    /// It counts an image, a picture's source, a video's poster, an image button, an SVG image, and a background, list
    /// marker or border image from any style the page applies, at an `http` or `https` address. A style sheet on a
    /// website never loads, so the pictures it names are not counted.
    static let findsWebPictures = """
        const web = (value) => /(^|[\\s,("'])https?:\\/\\//i.test(value || '')
        const resolved = (value) => { try { return new URL(value, document.baseURI).href } catch { return '' } }
        const styled = (element, pseudo) => {
          const style = getComputedStyle(element, pseudo)
          return web(style.backgroundImage) || web(style.listStyleImage) || web(style.borderImageSource)
        }
        return Array.from(document.images).some((image) => web(image.src) || web(image.getAttribute('srcset')))
          || Array.from(document.querySelectorAll('picture source[srcset]')).some((source) => web(source.getAttribute('srcset')))
          || Array.from(document.querySelectorAll('video[poster], input[type=image][src]')).some((element) => web(element.poster || element.src))
          || Array.from(document.querySelectorAll('image')).some((image) => web(resolved(image.getAttribute('href') || image.getAttribute('xlink:href'))))
          || Array.from(document.querySelectorAll('*')).some((element) => styled(element, null) || styled(element, '::before') || styled(element, '::after'))
        """

    var body: some View {
        Group {
            if let page {
                WebView(page)
                    .bottomBar { ZoomBar(zoom: $zoom) }
                    .task(id: ZoomKey(zoom: zoom, isLoading: page.isLoading)) { await apply(zoom, to: page) }
                    .task(id: page.isLoading) { await readPictures(of: page) }
                    .overlay(alignment: .top) { notice }
                    .animation(Motion.animation(reduceMotion: reduceMotion), value: showsNotice)
            } else {
                LoadingSpinner(Text(verbatim: ItemWords.readingFile))
            }
        }
        .onChange(of: url) {
            page = nil
            picturesChosen = false
            hasWebPictures = false
            noticeDismissed = false
        }
        .task(id: LoadKey(url: url, loadsWebPictures: loadsWebPictures)) {
            // A cancelled load makes no page, and leaves the page the next load makes.
            if let made = await Self.makePage(for: url, webPictures: loadsWebPictures) { page = made }
        }
    }

    @ViewBuilder private var notice: some View {
        if showsNotice {
            FloatingNotice(
                Text(verbatim: ItemWords.webPicturesNotLoaded),
                actions: [.init(Text(verbatim: ItemWords.loadPictures)) { picturesChosen = true }], edge: .top,
                onDismiss: { noticeDismissed = true }
            )
            .padding(.horizontal, Spacing.step16)
            .padding(.top, Spacing.step16)
        }
    }

    private static func makePage(for url: URL, webPictures: Bool) async -> WebPage? {
        let settings = await Self.configuration(for: url, webPictures: webPictures)
        guard !Task.isCancelled else { return nil }
        let made = WebPage(configuration: settings, navigationDecider: SavedPageNavigation(file: url))
        _ = made.load(URLRequest(url: url))
        return made
    }

    /// The configuration a saved page's `WebPage` is made with: no scripts, no stored website data, and only the loads
    /// `rules(for:webPictures:)` allows, or no loads beyond the page itself when the rules cannot be compiled.
    static func configuration(for url: URL, webPictures: Bool) async -> WebPage.Configuration {
        var configuration = WebPage.Configuration()
        configuration.defaultNavigationPreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        // Compiled into the copy's own folder, which goes when the viewer removes its copy.
        let store = WKContentRuleListStore(
            url: url.deletingLastPathComponent().appending(path: "Rules", directoryHint: .isDirectory))
        if let list = try? await store?.compileContentRuleList(
            forIdentifier: webPictures ? "saved-page-web-pictures" : "saved-page",
            encodedContentRuleList: rules(for: url, webPictures: webPictures))
        {
            configuration.userContentController.add(list)
        } else {
            configuration.loadsSubresources = false
        }
        return configuration
    }

    /// Reads whether the loaded page shows pictures from websites, from the app's own script world, since the page's
    /// own scripts do not run.
    private func readPictures(of page: WebPage) async {
        guard !page.isLoading else { return }
        let found = try? await page.callJavaScript(Self.findsWebPictures, contentWorld: .defaultClient) as? Bool
        guard !Task.isCancelled else { return }
        hasWebPictures = found ?? false
    }

    /// Sets the page's CSS zoom from the app's own script world, since the page's own scripts do not run.
    private func apply(_ zoom: Double?, to page: WebPage) async {
        _ = try? await page.callJavaScript(
            "document.documentElement.style.zoom = String(zoom)", arguments: ["zoom": zoom ?? 1],
            contentWorld: .defaultClient)
    }
}

// MARK: Sound and video

/// Plays one file and says how far it has got.
@MainActor
@Observable
final class Playback {
    private(set) var isPlaying = false
    private(set) var time: Double = 0
    private(set) var duration: Double = 0
    private(set) var failed = false
    /// The width of the picture over its height, once the file says it, or `nil` for a recording.
    private(set) var aspect: Double?
    let player: AVPlayer
    /// Called with the time at each tick, for what follows the recording without reading ``time`` in a view.
    @ObservationIgnored var onTick: (@MainActor (Double) -> Void)?
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var status: NSKeyValueObservation?
    @ObservationIgnored private var size: NSKeyValueObservation?
    @ObservationIgnored private var ended: (any NSObjectProtocol)?

    init(url: URL) {
        let item = AVPlayerItem(url: url)
        player = AVPlayer(playerItem: item)
        observer = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main
        ) {
            [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        status = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            let didFail = item.status == .failed
            let seconds = item.duration.seconds
            Task { @MainActor in
                guard let self else { return }
                if didFail { self.failed = true }
                if seconds.isFinite { self.duration = seconds }
            }
        }
        size = item.observe(\.presentationSize, options: [.initial, .new]) { [weak self] item, _ in
            let size = item.presentationSize
            Task { @MainActor in
                self?.aspect = size.width > 0 && size.height > 0 ? Double(size.width / size.height) : nil
            }
        }
        ended = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isPlaying = false
                self?.player.seek(to: .zero)
            }
        }
    }

    isolated deinit {
        if let observer { player.removeTimeObserver(observer) }
        if let ended { NotificationCenter.default.removeObserver(ended) }
        player.pause()
    }

    private func tick(_ cmTime: CMTime) {
        time = cmTime.seconds.isFinite ? cmTime.seconds : 0
        onTick?(time)
        if let seconds = player.currentItem?.duration.seconds, seconds.isFinite { duration = seconds }
    }

    func toggle() {
        if isPlaying {
            player.pause()
        } else {
            player.play()
        }
        isPlaying.toggle()
    }

    func skip(_ seconds: Double) { seek(to: time + seconds) }

    /// Moves to `seconds`, kept within the recording.
    func seek(to seconds: Double) {
        let target = min(max(seconds, 0), duration > 0 ? duration : .greatestFiniteMagnitude)
        time = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }

    var speed: Float = 1 {
        didSet { if isPlaying { player.rate = speed } }
    }

    func setSpeed(_ value: Float) {
        speed = value
        player.defaultRate = value
        if isPlaying { player.rate = value }
    }

    /// `1.5×`.
    static func speedLabel(_ speed: Float) -> String { speed.formatted() + "×" }

    /// `1:54` or `1:02:07`.
    nonisolated static func clock(_ seconds: Double) -> String {
        let total = seconds.isFinite ? Int(min(max(seconds, 0), 359_999)) : 0
        let (hours, minutes, rest) = (total / 3600, total % 3600 / 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
    }
}

/// The bottom bar of a recording: skip back, play, skip forward, the time, the length and the speed.
struct PlayBar: View {
    let playback: Playback
    let levels: [Float]
    @Binding var isFolded: Bool
    @State private var scrubbed: Double?
    @State private var isDragging = false
    private static let speeds: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 2]

    var body: some View {
        BottomBar(isFolded: $isFolded) {
            BarButton(.skipBack, .skipBack) { playback.skip(-15) }
            BarButton(
                playback.isPlaying ? .pause : .play, playback.isPlaying ? .pause : .play, role: .main,
                iconSize: IconSize.glyph
            ) { playback.toggle() }
            BarButton(.skipForward, .skipForward) { playback.skip(15) }
            BarReading(Text(verbatim: Playback.clock(scrubbed ?? playback.time)))
            if levels.isEmpty {
                scrubber
            } else {
                waveformScrubber
            }
            BarReading(Text(verbatim: Playback.clock(playback.duration)))
            Menu {
                ForEach(Self.speeds, id: \.self) { value in
                    Button(Playback.speedLabel(value)) { playback.setSpeed(value) }
                }
            } label: {
                Text(verbatim: Playback.speedLabel(playback.speed))
            }
            .menuStyle(.button)
            .buttonStyle(BarValueButtonStyle())
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(Text(DesignWords.speed))
        } folded: {
            Button(action: playback.toggle) {
                ZStack {
                    Circle().stroke(DesignColor.controlFillStrong, lineWidth: 2)
                    Circle().trim(from: 0, to: played)
                        .stroke(DesignColor.textSecondary, lineWidth: 2)
                        .rotationEffect(.degrees(-90))
                    SymbolIcon(playback.isPlaying ? .pause : .play, size: IconSize.crumbChevron)
                }
                .frame(width: 22, height: 22)
            }
            .buttonStyle(BarIconButtonStyle())
            .help(Text(playback.isPlaying ? DesignWords.pause : .play))
            .accessibilityLabel(Text(playback.isPlaying ? DesignWords.pause : .play))
        }
    }

    private var played: Double {
        guard playback.duration > 0 else { return 0 }
        return min(max((scrubbed ?? playback.time) / playback.duration, 0), 1)
    }

    private var waveformScrubber: some View {
        GeometryReader { geometry in
            Waveform(levels: levels, played: played, inBar: true)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { scrubbed = position(at: $0.location.x, width: geometry.size.width) }
                        .onEnded {
                            playback.seek(to: position(at: $0.location.x, width: geometry.size.width))
                            scrubbed = nil
                        })
        }
        .frame(width: 240, height: PartSize.bottomBarButton)
        .focusable()
        .onKeyPress(.leftArrow) {
            playback.skip(-1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            playback.skip(1)
            return .handled
        }
        .accessibilityRepresentation { scrubber }
        .disabled(playback.duration <= 0)
    }

    private func position(at x: CGFloat, width: CGFloat) -> Double {
        min(max(x / max(width, 1), 0), 1) * playback.duration
    }

    /// The system's slider, which seeks when a drag is let go or at once on a key press, and shows the time it is held at while it is dragged.
    private var scrubber: some View {
        Slider(
            value: Binding(
                get: { scrubbed ?? playback.time },
                set: { value in
                    // A change with no drag under it, such as an arrow key, seeks at once.
                    if isDragging {
                        scrubbed = value
                    } else {
                        scrubbed = nil
                        playback.seek(to: value)
                    }
                }),
            in: 0...max(playback.duration, 1)
        ) { isEditing in
            isDragging = isEditing
            if !isEditing, let target = scrubbed {
                playback.seek(to: target)
                scrubbed = nil
            }
        }
        .controlSize(.small)
        .tint(DesignColor.textSecondary)
        .frame(width: PartSize.scrubber)
        .disabled(playback.duration <= 0)
        .accessibilityLabel(Text(DesignWords.position))
    }
}

/// A sound file: its name and when it was recorded, its waveform and its transcript, with the bottom bar's controls.
struct AudioViewer: View {
    let url: URL
    let title: String
    /// When it was recorded, such as "Recorded yesterday at 11:48".
    let recorded: String?
    let itemID: String
    let reader: any ItemReading
    let files: any ItemFileAccess
    @State private var playback: Playback?
    @State private var levels: [Float] = []
    @State private var isFolded = false
    @State private var transcript = TranscriptModel()

    var body: some View {
        Group {
            if let playback {
                if playback.failed {
                    ViewerProblem(title: ItemWords.playbackProblem, hint: nil)
                } else {
                    PageContainer(.sound, top: .item, hasBottomBar: true) {
                        ItemHeading(Text(verbatim: title), line: recorded.map { Text(verbatim: $0) })
                        if !levels.isEmpty {
                            PlayedWaveform(levels: levels, playback: playback)
                                .padding(.top, Spacing.step32)
                        }
                        TranscriptList(transcript: transcript)
                    }
                    .bottomBar { PlayBar(playback: playback, levels: levels, isFolded: $isFolded) }
                }
            } else {
                LoadingSpinner(Text(verbatim: ItemWords.readingFile))
            }
        }
        .task(id: url) {
            let made = Playback(url: url)
            made.onTick = { [transcript] time in transcript.follow(time) }
            playback = made
        }
        .task(id: url) {
            levels = []
            let measured = await WaveformLevels.read(url)
            if !Task.isCancelled { levels = measured ?? [] }
        }
        .task(id: itemID) { await transcript.load(itemID, reader: reader, files: files) }
    }
}

/// The waveform, with the part played so far.
///
/// It alone reads the playback's time, so a tick draws only the waveform.
private struct PlayedWaveform: View {
    let levels: [Float]
    let playback: Playback

    var body: some View {
        Waveform(levels: levels, played: playback.duration > 0 ? playback.time / playback.duration : 0)
    }
}

/// The lines of a recording's transcript, with the one being played as a filled row.
///
/// The list reads only the cues, so it is drawn again when they arrive and not at each tick of the recording.
struct TranscriptList: View {
    let transcript: TranscriptModel

    var body: some View {
        let cues = transcript.cues
        if !cues.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: ItemWords.transcript)
                    .textStyle(.headline)
                    .padding(.top, Spacing.step24)
                    .padding(.bottom, Spacing.step8)
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(cues) { cue in
                        TranscriptRow(cue: cue, transcript: transcript)
                    }
                }
            }
            .padding(.bottom, Spacing.step24)
        }
    }
}

/// One line of the transcript.
///
/// It is the only view that reads which cue is current, so a new cue draws the rows again and not the list around them.
struct TranscriptRow: View {
    let cue: TranscriptCue
    let transcript: TranscriptModel

    var body: some View {
        let isCurrent = transcript.current == cue.id
        HStack(alignment: .firstTextBaseline, spacing: Spacing.step12) {
            Text(verbatim: Playback.clock(cue.start))
                .textStyle(.callout)
                .monospacedDigit()
                .foregroundStyle(DesignColor.textSecondary)
                .scaledFrame(width: ColumnWidth.clock, alignment: .leading)
            Text(verbatim: cue.text)
                .textStyle(.body)
                .foregroundStyle(DesignColor.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, Spacing.step8)
        .padding(.horizontal, Spacing.textEdge)
        .rowFill(isCurrent ? .current : .none, isHovered: false, radius: RowSize.list.radius)
        .padding(.horizontal, -Spacing.textEdge)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// A video, in the system's player with its own controls, in a rounded inset the shape of the picture.
struct VideoViewer: View {
    let url: URL
    @State private var playback: Playback?

    var body: some View {
        Group {
            if let playback {
                if playback.failed {
                    ViewerProblem(title: ItemWords.playbackProblem, hint: nil)
                } else {
                    VideoPlayer(player: playback.player)
                        .aspectRatio(playback.aspect ?? PartSize.videoRatio, contentMode: .fit)
                        .clipShape(.rect(cornerRadius: Radius.row))
                        .padding(.horizontal, Spacing.step48)
                        .padding(.vertical, Spacing.step24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                LoadingSpinner(Text(verbatim: ItemWords.readingFile))
            }
        }
        .task(id: url) { playback = Playback(url: url) }
    }
}
