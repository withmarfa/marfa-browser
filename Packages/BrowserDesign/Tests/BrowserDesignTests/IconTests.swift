import AppKit
import Testing

@testable import BrowserDesign

@Suite struct IconTests {
    @Test func everySymbolIsOneTheMacHas() {
        for symbol in Symbol.allCases {
            #expect(
                NSImage(systemSymbolName: symbol.rawValue, accessibilityDescription: nil) != nil,
                "\(symbol.rawValue) is not an SF Symbol on this Mac")
        }
    }

    @Test func theLucideSetIsThePinnedRelease() {
        #expect(Lucide.version == "1.2.153")
        #expect(Lucide.count == 2046)
        #expect(Lucide.iconSet.aliases.count == 240)
    }

    @Test func anIconIDGivesItsName() {
        #expect(Lucide.name(for: "lucide:sticky-note") == "sticky-note")
        #expect(Lucide.name(for: "sticky-note") == "sticky-note")
    }

    @Test func anotherNameForAnIconGivesTheIconsOwnName() {
        #expect(Lucide.name(for: "lucide:activity-square") == "square-activity")
    }

    @Test func anIconFromAnotherSetOrWithAnUnknownNameHasNoName() {
        #expect(Lucide.name(for: "simple-icons:github") == nil)
        #expect(Lucide.name(for: "lucide:not-an-icon") == nil)
        #expect(Lucide.name(for: "") == nil)
        #expect(Lucide.image(for: "simple-icons:github") == nil)
    }

    @Test(arguments: [
        "lucide:bookmark", "lucide:layers", "lucide:messages-square", "lucide:shapes", "lucide:user", "lucide:map-pin",
        "lucide:calendar", "lucide:file-music", "lucide:file-image", "lucide:file", "lucide:file-video-camera",
        "lucide:globe", "lucide:highlighter", "lucide:disc-3", "lucide:newspaper", "lucide:book-open",
        "lucide:circle-play", "lucide:film", "lucide:gamepad-2", "lucide:library-big", "lucide:tv",
        "lucide:audio-lines", "lucide:message-square", "lucide:sticky-note", "lucide:table",
        "lucide:square-check-big",
    ])
    func everyTypeMarfaShipsHasItsIcon(icon: String) throws {
        let image = try #require(Lucide.image(for: icon))
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 24, height: 24))
    }

    @Test func everyDrawingInTheSetMakesAnImage() {
        for body in Lucide.iconSet.icons.values {
            #expect(NSImage(data: Data(Lucide.document(body).utf8))?.isValid == true)
        }
    }

    @Test func anIconIsDrawnWithTheDesignsStroke() throws {
        let body = try #require(Lucide.iconSet.icons["sticky-note"])
        let document = Lucide.document(body)
        #expect(document.contains("stroke-width=\"1.75\""))
        #expect(!document.contains("currentColor"))
    }

    @Test func theLicenseNoticeIsCarried() {
        #expect(Lucide.license.contains("ISC License"))
        #expect(Lucide.license.contains("Lucide Icons and Contributors"))
        #expect(Lucide.license.contains("Cole Bemis"))
    }
}

@Suite struct TypeFamilyTests {
    @Test(arguments: [
        ("core.note", TypeFamily.gold), ("core.highlight", .gold), ("core.media.book", .gold),
        ("core.bookmark", .clay), ("core.event", .clay), ("core.entity.place", .clay),
        ("core.task", .leaf), ("core.table", .leaf),
        ("core.entity.person", .teal), ("core.conversation", .teal), ("core.message", .teal),
        ("core.file.image", .sky), ("core.collection", .sky), ("core.file.webpage", .sky),
        ("core.file.audio", .violet), ("core.file.video", .violet), ("core.media", .violet),
        ("core.file", .slate), ("core.entity", .slate), ("core.media.article", .slate),
    ])
    func aShippedTypeHasItsOwnFamily(id: String, family: TypeFamily) {
        #expect(TypeFamily.of(type: id) == family)
    }

    @Test(arguments: [
        "core.media.song", "core.media.film", "core.media.album", "core.media.episode", "core.media.game",
    ])
    func aShippedSubtypeTakesItsParentsFamily(id: String) {
        #expect(TypeFamily.of(type: id) == .violet)
    }

    @Test func aTypeTakesTheFamilyOfItsNearestShippedAncestor() {
        #expect(TypeFamily.of(type: "todoist.task", ancestors: ["core.task"], isFromPlugin: true) == .leaf)
        #expect(TypeFamily.of(type: "acme.receipt", ancestors: ["acme.paper", "core.file"]) == .slate)
        #expect(TypeFamily.of(type: "acme.snap", ancestors: ["core.file.image", "core.file"]) == .sky)
    }

    @Test func aTypeWithNoShippedAncestorIsPinkFromAPluginAndSlateOtherwise() {
        #expect(TypeFamily.of(type: "github.repository", isFromPlugin: true) == .pink)
        #expect(TypeFamily.of(type: "mine.recipe") == .slate)
    }

    @Test func aTypeThatOnlyLooksShippedIsNotGivenAShippedParent() {
        #expect(TypeFamily.of(type: "acme.core.task") == .slate)
    }
}
