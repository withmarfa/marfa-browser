import Foundation
import TestSupport
import Testing

@testable import ItemLinks

/// A workspace the test controls, which keeps the default it was given and can refuse a change.
@MainActor
final class FakeWorkspace: LinkWorkspace {
    var ownApp = URL(filePath: "/Applications/Marfa Browser.app")
    var registered: [URL] = []
    var current: URL?
    var names: [URL: LinkApp.Candidate] = [:]
    /// What `setDefault` does: take the app, ignore it (the person declined macOS's question) or throw.
    enum Behaviour { case takes, declined, fails }
    var behaviour = Behaviour.takes
    private(set) var setCalls: [URL] = []

    func appsOpeningLinks() -> [URL] { registered }
    func defaultApp() -> URL? { current }

    func setDefault(_ app: URL) async throws {
        setCalls.append(app)
        switch behaviour {
        case .takes: current = app
        case .declined: break
        case .fails: throw CocoaError(.fileWriteNoPermission)
        }
    }

    func candidate(for app: URL) -> LinkApp.Candidate {
        names[app]
            ?? LinkApp.Candidate(
                url: app, name: app.deletingPathExtension().lastPathComponent, version: nil,
                folder: app.deletingLastPathComponent().lastPathComponent,
                path: app.deletingLastPathComponent().path)
    }
}

let browser = URL(filePath: "/Applications/Marfa Browser.app")
let mac = URL(filePath: "/Applications/Marfa.app")
let editor = URL(filePath: "/Applications/Other Editor.app")

@MainActor
struct OpenLinksModelTests {
    @Test func listsTheRegisteredAppsAndTheDefault() {
        let workspace = FakeWorkspace()
        workspace.registered = [browser, editor]
        workspace.current = browser
        let model = OpenLinksModel(workspace: workspace)
        model.refresh()
        #expect(model.apps.map(\.name) == ["Marfa Browser", "Other Editor"])
        #expect(model.current == browser)
    }

    @Test func theDefaultIsListedEvenWhenMacOSLeavesItOutOfTheRegisteredApps() {
        let workspace = FakeWorkspace()
        workspace.registered = [editor]
        workspace.current = browser
        let model = OpenLinksModel(workspace: workspace)
        model.refresh()
        #expect(model.apps.map(\.url) == [editor, browser])
    }

    @Test func choosingAnAppShowsWhatMacOSNowHolds() async {
        let workspace = FakeWorkspace()
        workspace.registered = [browser, editor]
        workspace.current = editor
        let model = OpenLinksModel(workspace: workspace)
        model.refresh()
        await model.choose(browser)
        #expect(model.current == browser)
        #expect(model.refusal == nil)
        #expect(!model.isChanging)
    }

    @Test func decliningMacOSsQuestionKeepsTheOldDefaultAndSaysSo() async {
        let workspace = FakeWorkspace()
        workspace.registered = [browser, editor]
        workspace.current = editor
        workspace.behaviour = .declined
        let model = OpenLinksModel(workspace: workspace)
        model.refresh()
        await model.choose(browser)
        #expect(model.current == editor)
        #expect(model.refusal == OpenLinksModel.Refusal(keptTitle: "Other Editor"))
    }

    @Test func aFailedChangeKeepsTheOldDefaultAndSaysSo() async {
        let workspace = FakeWorkspace()
        workspace.registered = [browser, editor]
        workspace.current = editor
        workspace.behaviour = .fails
        let model = OpenLinksModel(workspace: workspace)
        model.refresh()
        await model.choose(browser)
        #expect(model.current == editor)
        #expect(model.refusal != nil)
    }

    @Test func choosingTheCurrentDefaultAsksNothing() async {
        let workspace = FakeWorkspace()
        workspace.registered = [browser]
        workspace.current = browser
        let model = OpenLinksModel(workspace: workspace)
        model.refresh()
        await model.choose(browser)
        #expect(workspace.setCalls.isEmpty)
    }

    @Test func aRefreshClearsTheNoteAboutTheLastRefusal() async {
        let workspace = FakeWorkspace()
        workspace.registered = [browser, editor]
        workspace.current = editor
        workspace.behaviour = .declined
        let model = OpenLinksModel(workspace: workspace)
        model.refresh()
        await model.choose(browser)
        model.refresh()
        #expect(model.refusal == nil)
    }

    @Test func twoBuildsOfOneAppAreToldApartByVersionAndFolder() {
        let first = LinkApp.Candidate(
            url: browser, name: "Marfa", version: "1.0", folder: "Applications", path: "/Applications")
        let second = LinkApp.Candidate(
            url: mac, name: "Marfa", version: "0.9", folder: "Builds", path: "~/Builds")
        let other = LinkApp.Candidate(url: editor, name: "Editor", version: nil, folder: "Applications", path: "/")
        let titles = LinkApp.titles(for: [first, second, other])
        #expect(titles == ["Marfa (1.0) in Applications", "Marfa (0.9) in Builds", "Editor"])
    }

    @Test func twoBuildsInFoldersOfOneNameAreToldApartByThePath() {
        let first = LinkApp.Candidate(url: browser, name: "Marfa", version: "1.0", folder: "Build", path: "~/a/Build")
        let second = LinkApp.Candidate(url: mac, name: "Marfa", version: "1.0", folder: "Build", path: "~/b/Build")
        #expect(LinkApp.titles(for: [first, second]) == ["Marfa (1.0) in ~/a/Build", "Marfa (1.0) in ~/b/Build"])
    }
}

@MainActor
struct DefaultLinkOfferTests {
    private func makeOffer(default current: URL?) throws -> (DefaultLinkOffer, FakeWorkspace, UserDefaults) {
        let workspace = FakeWorkspace()
        workspace.current = current
        let defaults = try ScratchDefaults.make()
        return (DefaultLinkOffer(workspace: workspace, defaults: defaults), workspace, defaults)
    }

    @Test func anotherAppHoldingLinksMakesOneOfferOnTheFirstLaunch() throws {
        let (offer, workspace, _) = try makeOffer(default: editor)
        offer.offerOnFirstLaunch()
        #expect(offer.pending == DefaultLinkOffer.Pending(otherApp: "Other Editor"))
        #expect(workspace.setCalls.isEmpty)
    }

    @Test func theOfferIsNeverMadeASecondTime() throws {
        let (offer, workspace, defaults) = try makeOffer(default: editor)
        offer.offerOnFirstLaunch()
        offer.decline()
        let later = DefaultLinkOffer(workspace: workspace, defaults: defaults)
        later.offerOnFirstLaunch()
        #expect(later.pending == nil)
    }

    @Test func theOfferIsRememberedEvenWhenNoneWasNeeded() throws {
        let (offer, workspace, defaults) = try makeOffer(default: browser)
        offer.offerOnFirstLaunch()
        #expect(offer.pending == nil)
        workspace.current = editor
        DefaultLinkOffer(workspace: workspace, defaults: defaults).offerOnFirstLaunch()
        #expect(offer.pending == nil)
    }

    @Test func noDefaultAtAllMakesNoOffer() throws {
        let (offer, _, _) = try makeOffer(default: nil)
        offer.offerOnFirstLaunch()
        #expect(offer.pending == nil)
    }

    @Test func acceptingAsksMacOSAndDecliningNeverSetsAnything() async throws {
        let (offer, workspace, _) = try makeOffer(default: editor)
        offer.offerOnFirstLaunch()
        offer.decline()
        #expect(workspace.setCalls.isEmpty)
        #expect(workspace.current == editor)

        let (second, other, _) = try makeOffer(default: editor)
        second.offerOnFirstLaunch()
        await second.accept()
        #expect(other.setCalls == [other.ownApp])
        #expect(second.pending == nil)
    }
}
