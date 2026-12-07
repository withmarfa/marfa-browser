import BrowserCore
import Foundation
import Testing

@testable import BrowserShell

@MainActor
struct CardExcerptsTests {
    private func row(_ id: String, updated: Date = Date(timeIntervalSince1970: 1_000_000)) -> ItemRow {
        .make(id, updated: updated)
    }

    @Test func cardsThatAppearTogetherAreReadInOneRead() async {
        let backend = FakeBackend()
        backend.excerptList = ["a": "Alpha.", "b": "Beta."]
        let excerpts = CardExcerpts(settle: .zero, gather: .milliseconds(30))
        async let a = excerpts.excerpt(for: row("a"), from: backend)
        async let b = excerpts.excerpt(for: row("b"), from: backend)
        let (first, second) = await (a, b)
        #expect(first == "Alpha.")
        #expect(second == "Beta.")
        #expect(backend.excerptsAsked.count == 1)
        #expect(Set(backend.excerptsAsked[0]) == ["a", "b"])
    }

    @Test func aCardThatLeavesBeforeItSettlesReadsNothing() async {
        let backend = FakeBackend()
        backend.excerptList = ["a": "Alpha."]
        let excerpts = CardExcerpts(settle: .milliseconds(150))
        let task = Task { await excerpts.excerpt(for: row("a"), from: backend) }
        task.cancel()
        #expect(await task.value == nil)
        #expect(backend.excerptsAsked.isEmpty)
    }

    @Test func aReadExcerptIsNotReadAgainNorAnItemThatHasNoText() async {
        let backend = FakeBackend()
        backend.excerptList = ["a": "Alpha."]
        let excerpts = CardExcerpts(settle: .zero, gather: .zero)
        #expect(await excerpts.excerpt(for: row("a"), from: backend) == "Alpha.")
        #expect(await excerpts.excerpt(for: row("a"), from: backend) == "Alpha.")
        #expect(await excerpts.excerpt(for: row("empty"), from: backend) == nil)
        #expect(await excerpts.excerpt(for: row("empty"), from: backend) == nil)
        #expect(backend.excerptsAsked.count == 2)
        #expect(excerpts.cached(for: row("a")) == "Alpha.")
        #expect(excerpts.isKnown(row("empty")))
    }

    @Test func anItemThatChangedIsReadAgain() async {
        let backend = FakeBackend()
        backend.excerptList = ["a": "Alpha."]
        let excerpts = CardExcerpts(settle: .zero, gather: .zero)
        _ = await excerpts.excerpt(for: row("a"), from: backend)
        backend.excerptList = ["a": "Changed."]
        let later = row("a", updated: Date(timeIntervalSince1970: 2_000_000))
        #expect(await excerpts.excerpt(for: later, from: backend) == "Changed.")
    }

    @Test func aFailedReadShowsNothingAndIsAskedAgainNextTime() async {
        let backend = FakeBackend()
        backend.excerptList = ["a": "Alpha."]
        backend.excerptsFail = true
        let excerpts = CardExcerpts(settle: .zero, gather: .zero)
        #expect(await excerpts.excerpt(for: row("a"), from: backend) == nil)
        #expect(!excerpts.isKnown(row("a")))
        backend.excerptsFail = false
        #expect(await excerpts.excerpt(for: row("a"), from: backend) == "Alpha.")
    }

    @Test func aLongRunOfCardsIsReadInBatchesOfAtMostTheLimit() async {
        let backend = FakeBackend()
        let ids = (0..<(CardExcerpts.batch * 2 + 5)).map { "i\($0)" }
        for id in ids { backend.excerptList[id] = id }
        let excerpts = CardExcerpts(settle: .zero, gather: .milliseconds(30))
        let tasks = ids.map { id in
            let card = row(id)
            return Task { await excerpts.excerpt(for: card, from: backend) }
        }
        for task in tasks { _ = await task.value }
        #expect(backend.excerptsAsked.count == 3)
        #expect(backend.excerptsAsked.allSatisfy { $0.count <= CardExcerpts.batch })
        #expect(Set(backend.excerptsAsked.flatMap { $0 }) == Set(ids))
    }
}
