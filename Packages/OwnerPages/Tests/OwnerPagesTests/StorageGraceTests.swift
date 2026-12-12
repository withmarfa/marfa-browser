import Testing

@testable import OwnerPages

@Suite
struct StorageGraceTests {
    @Test(arguments: [0, 1, 86_399])
    func anyGraceUnderADayIsUnderOneDay(seconds: Int) {
        #expect(StorageGrace.words(seconds: seconds) == Words.storageUnderOneDay.string)
    }

    @Test func aWholeDayIsOneDay() {
        #expect(StorageGrace.words(seconds: 86_400) == Words.storageDayOne.string)
    }

    /// A part of a day is dropped, so 36 hours reads as one day.
    @Test func aPartOfADayRoundsDown() {
        #expect(StorageGrace.words(seconds: 129_600) == Words.storageDayOne.string)
        #expect(StorageGrace.words(seconds: 172_799) == Words.storageDayOne.string)
    }

    @Test func wholeDaysCountUp() {
        #expect(StorageGrace.words(seconds: 172_800) == Words.days(2))
        #expect(StorageGrace.words(seconds: 30 * 86_400) == Words.days(30))
    }
}
