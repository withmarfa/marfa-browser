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
        #expect(Lucide.set.version == "1.2.153")
        #expect(Lucide.set.icons.count == 2046)
        #expect(Lucide.set.aliases.count == 240)
    }

    @Test func theSimpleIconsSetIsThePinnedRelease() {
        #expect(SimpleIcons.set.version == "1.2.102")
        #expect(SimpleIcons.set.icons.count == 3470)
        #expect(SimpleIcons.set.aliases.count == 10)
    }

    @Test func anIconIDGivesItsName() {
        #expect(Lucide.set.name(for: "lucide:sticky-note") == "sticky-note")
    }

    @Test func anotherNameForAnIconGivesTheIconsOwnName() {
        #expect(Lucide.set.name(for: "lucide:activity-square") == "square-activity")
        #expect(SimpleIcons.set.name(for: "simple-icons:airbrakedotio") == "airbrake")
    }

    @Test func anIconFromAnotherSetOrWithAnUnknownNameHasNoName() {
        #expect(Lucide.set.name(for: "simple-icons:github") == nil)
        #expect(Lucide.set.name(for: "lucide:not-an-icon") == nil)
        #expect(Lucide.set.name(for: "lucide:") == nil)
        #expect(Lucide.set.image(for: "simple-icons:github") == nil)
    }

    @Test func aBareNameStaysLucide() {
        #expect(MarfaIcon.set(for: "sticky-note")?.prefix == "lucide")
        #expect(MarfaIcon.image(for: "sticky-note") != nil)
        #expect(MarfaIcon.image(for: "github") == nil)
    }

    @Test func anUnknownPrefixGivesNoSetAndNoImage() {
        #expect(MarfaIcon.set(for: "emoji:smile") == nil)
        #expect(MarfaIcon.image(for: "emoji:smile") == nil)
        #expect(MarfaIcon.image(for: "") == nil)
    }

    @Test func simpleIconsGithubResolvesToAnImage() throws {
        let image = try #require(MarfaIcon.image(for: "simple-icons:github"))
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 24, height: 24))
    }

    @Test func anAliasResolvesToItsIcon() throws {
        let alias = try #require(MarfaIcon.image(for: "simple-icons:airbrakedotio"))
        #expect(alias.isTemplate)
    }

    @Test func thePluginMarksResolve() {
        let marks = [
            "simple-icons:apple", "simple-icons:github", "simple-icons:googlecalendar", "simple-icons:rss",
            "simple-icons:todoist",
        ]
        for mark in marks {
            #expect(MarfaIcon.image(for: mark) != nil, "\(mark) does not resolve")
        }
    }

    @Test func aBrandMarkIsFilledAndALucideIconIsStroked() {
        let brand = SimpleIcons.set.document(SimpleIcons.set.icons["github"] ?? "")
        #expect(brand.contains("fill=\"#000\""))
        #expect(!brand.contains("stroke"))
        #expect(!brand.contains("currentColor"))
        let line = Lucide.set.document(Lucide.set.icons["sticky-note"] ?? "")
        #expect(line.contains("stroke-width=\"1.75\""))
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
        let image = try #require(MarfaIcon.image(for: icon))
        #expect(image.isTemplate)
        #expect(image.size == NSSize(width: 24, height: 24))
    }

    @Test func everyDrawingInEachSetMakesAnImage() {
        for set in MarfaIcon.sets {
            for body in set.icons.values {
                #expect(NSImage(data: Data(set.document(body).utf8))?.isValid == true)
            }
        }
    }

    @Test func theLicenseNoticesAreCarried() throws {
        let lucide = try licenseNotice("Lucide-LICENSE")
        #expect(lucide.contains("ISC License"))
        #expect(lucide.contains("Lucide Icons and Contributors"))
        #expect(lucide.contains("Cole Bemis"))
        let simple = try licenseNotice("SimpleIcons-LICENSE")
        #expect(simple.contains("CC0 1.0 Universal"))
    }

    private func licenseNotice(_ name: String) throws -> String {
        let url = try #require(DesignResources.bundle.url(forResource: name, withExtension: "txt"))
        return try String(contentsOf: url, encoding: .utf8)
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
