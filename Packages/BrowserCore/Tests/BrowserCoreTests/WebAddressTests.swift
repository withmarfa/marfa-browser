import BrowserCore
import Foundation
import Testing

struct WebAddressTests {
    @Test func aBareDomainIsReadAsHTTPS() throws {
        let address = try #require(WebAddress(typed: "example.com"))
        #expect(address.url.absoluteString == "https://example.com")
        #expect(address.name == "example.com")
    }

    @Test func theSchemeAndHostAreLowercaseAndThePathIsKept() throws {
        let address = try #require(WebAddress(typed: "  HTTPS://Example.COM/Read/Me \n"))
        #expect(address.url.absoluteString == "https://example.com/Read/Me")
    }

    @Test func aPortAPathAndAQueryAreKept() throws {
        let address = try #require(WebAddress(typed: "example.com:8080/a/b?q=1#top"))
        #expect(address.url.absoluteString == "https://example.com:8080/a/b?q=1#top")
        #expect(address.name == "example.com")
    }

    @Test func anIDNHostIsSavedInPunycodeAndNamedInUnicode() throws {
        let address = try #require(WebAddress(typed: "Bücher.de/neu"))
        #expect(address.url.absoluteString == "https://xn--bcher-kva.de/neu")
        #expect(address.name == "bücher.de")
    }

    @Test func aHostIsNamedWithoutItsWWW() throws {
        let address = try #require(WebAddress(typed: "http://www.timeout.com/lisbon"))
        #expect(address.url.absoluteString == "http://www.timeout.com/lisbon")
        #expect(address.name == "timeout.com")
    }

    @Test func whatIsNotAWebAddressIsRefused() {
        for text in [
            "", "   ", "hello", "not a link", "ftp://example.com", "https://", "https:///path", "mailto:a@b.example",
            "javascript:alert(1)", "user@example.com",
        ] {
            #expect(WebAddress(typed: text) == nil, "\(text) was taken")
        }
    }

    @Test func theSpellingsOfOneAddressDifferOnlyBySchemeAndAFinalSlash() throws {
        let bare = try #require(WebAddress(typed: "example.com"))
        #expect(
            Set(bare.spellings) == [
                "https://example.com", "https://example.com/", "http://example.com", "http://example.com/",
            ])
        let path = try #require(WebAddress(typed: "http://example.com/a/?q=1"))
        #expect(
            Set(path.spellings) == [
                "https://example.com/a?q=1", "https://example.com/a/?q=1", "http://example.com/a?q=1",
                "http://example.com/a/?q=1",
            ])
        #expect(try #require(WebAddress(typed: "https://example.com/")).spellings.count == 4)
    }

    @Test func aTypeCanBeMadeHereOnlyWhenMarfaOffersItAndEveryRequiredFieldHasAControl() {
        #expect(TypeEntry(id: "core.note", label: "Note", plural: "Notes").makeable)
        #expect(!TypeEntry(id: "core.file.image", label: "Image", plural: "Images", unsettable: ["File"]).makeable)
        #expect(!TypeEntry(id: "acme.thing", label: "Thing", plural: "Things", creatable: false).makeable)
    }
}
