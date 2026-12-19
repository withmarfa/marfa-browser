import Testing

@testable import BrowserCore

struct ThisMacBridgeTests {
    @Test func theBridgeIsOnFromItsStartUntilItIsTurnedOff() {
        let on: [ThisMacBridgeState] = [
            .starting, .running(port: 47219), .portInUse(port: 47219, byBridge: false), .failed("x"), .notRunning,
        ]
        let off: [ThisMacBridgeState] = [
            .reading, .notCarried, .notInApplications, .off, .turnedOffInLoginItems, .carriedByAnother,
        ]
        #expect(on.allSatisfy { $0.isOn })
        #expect(!off.contains { $0.isOn })
    }

    @Test func theFirstReadNeedOffIsTheOneToSetUpAndANeedNotKnownIsNotOff() {
        let standing = { (grants: [ThisMacBridgeGrant: ThisMacGrantState]) in
            ThisMacBridgeStanding(
                app: "Reminders", keySetting: "key", portSetting: "port", defaultPort: 47219, readOnlySetting: nil,
                readNeeds: [.fullDiskAccess, .appAccess], changeNeeds: [.appControl], grants: grants,
                approval: .notApproved, answer: nil)
        }
        #expect(standing([:]).readNeedOff == nil)
        #expect(standing([.fullDiskAccess: .unknown, .appAccess: .on]).readNeedOff == nil)
        #expect(standing([.fullDiskAccess: .on, .appAccess: .addOnly]).readNeedOff == .appAccess)
        #expect(standing([.fullDiskAccess: .off, .appAccess: .notSetUp]).readNeedOff == .fullDiskAccess)
        #expect(standing([.appControl: .restricted]).changeNeedsOff == [.appControl])
    }
}
