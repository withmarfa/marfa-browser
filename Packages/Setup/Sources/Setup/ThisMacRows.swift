import Foundation
import MarfaInstall

/// What This Mac needs from the rest of the app, which the app gives it, so this package depends on no other feature
/// package.
public struct ThisMacContext {
    /// The Marfa open in the window, or `nil` when none is.
    public var control: (any MarfaControl)?
    /// Closes the Marfa open in the window, saving its text first: `nil` once it closed, or why it did not.
    public var closeOpenMarfa: @MainActor () async -> String?
    /// The app's name, as the page's words say it.
    public var appName: String
    /// The name a new connector host takes in the Marfa: this Mac's name.
    public var hostName: String

    public init(
        control: (any MarfaControl)?, closeOpenMarfa: @escaping @MainActor () async -> String?, appName: String,
        hostName: String
    ) {
        self.control = control
        self.closeOpenMarfa = closeOpenMarfa
        self.appName = appName
        self.hostName = hostName
    }
}

/// A line under a row's name.
struct RowLine: Hashable {
    let words: String
    /// Whether it needs the person: orange, with a dot.
    var needsYou = false
}

/// What a row's button does.
enum RowAction: Hashable {
    case start
    case stop
    case update
    case showMarfaLog
    case install
    /// Installs nothing, after the release's proof of who made it could not be downloaded.
    case declineInstall
    case showHostLog
    case tryAgain
    case checkForUpdates
    case updateHost
    case retryUnlisting
    case settleHost
}

/// A button at a row's end.
struct RowButton: Hashable {
    let action: RowAction
    /// Whether it is the row's one main action, in the accent.
    var isMain = false
    var isEnabled = true
}

/// What sits at a row's end: its buttons, or the work under way.
enum RowEnd: Hashable {
    case buttons([RowButton])
    case working(String)
}

/// A program's row: its name, what is true of it, and what it offers.
struct ProgramRow: Hashable {
    let name: String
    let line: RowLine?
    let end: RowEnd
}

/// What This Mac shows, worked out from the programs' state and the open Marfa, so the page only draws it.
@MainActor
struct ThisMacRows {
    let programs: LocalPrograms
    let context: ThisMacContext
    var now = Date()
    var calendar = Calendar.current
    var locale = Locale.current

    // MARK: Marfa

    /// Marfa's row, or `nil` when no Marfa is installed on this Mac and the page leaves its section out.
    var marfa: ProgramRow? {
        let status: ServerStatus?
        var task: MarfaTask?
        switch programs.thisMacMarfa {
        case .unknown, .notInstalled: return nil
        case .removed:
            return ProgramRow(
                name: Words.marfaName.string, line: RowLine(words: Words.marfaKept.string), end: .buttons([]))
        case .missing:
            return ProgramRow(
                name: Words.marfaName.string, line: RowLine(words: Words.marfaFolderMissing.string, needsYou: true),
                end: .buttons([]))
        case .unreadable(let failure, _):
            return ProgramRow(
                name: Words.marfaName.string, line: RowLine(words: Words.unreadable(failure.summary), needsYou: true),
                end: .buttons([]))
        case .installed(_, let read): status = read
        case .working(_, let read, let work):
            status = read
            task = work
        }
        let name = status?.release.map { Words.marfaNamed($0) } ?? Words.marfaName.string
        if let task {
            let line = status.map { RowLine(words: stateSentence($0)) }
            return ProgramRow(name: name, line: line, end: .working(words(for: task)))
        }
        guard let status else { return nil }
        if let problem = programs.marfaProblem {
            var buttons: [RowButton] = []
            if problem.hasLog, programs.marfaLog != nil { buttons.append(RowButton(action: .showMarfaLog)) }
            buttons += lifecycleButtons(status)
            return ProgramRow(
                name: name, line: RowLine(words: Self.words(for: problem), needsYou: true), end: .buttons(buttons))
        }
        let words =
            offersUpdate(status)
            ? Words.marfaRunningAvailable(programs.serverUpdate?.newest ?? "") : marfaLine(status)
        return ProgramRow(name: name, line: RowLine(words: words), end: .buttons(lifecycleButtons(status)))
    }

    /// Whether the Marfa open in the window is this Mac's own: when This Mac can't read its own, any Marfa open on this
    /// Mac's loopback is taken to be.
    var isOpenMarfaThisMacs: Bool {
        guard let address = context.control?.address else { return false }
        switch programs.thisMacMarfa {
        case .installed(_, let status), .working(_, let status?, _):
            return SameMarfa.isThisMacs(status, open: address)
        case .unreadable, .working(_, nil, _): return SameMarfa.isLoopback(address)
        case .unknown, .notInstalled, .removed, .missing: return false
        }
    }

    /// Whether Remove is offered for Marfa: it is installed and nothing else is under way on it.
    var canRemoveMarfa: Bool {
        guard !programs.isWorkingOnMarfa, !programs.isInstalling else { return false }
        switch programs.thisMacMarfa {
        case .installed, .unreadable(_, .some): return true
        default: return false
        }
    }

    /// Whether there is a Marfa to remove, rather than only the folder of one.
    var showsRemoveMarfa: Bool { if case .removed = programs.thisMacMarfa { false } else { true } }

    /// Whether Marfa's folder can be shown in the Finder.
    var canShowMarfaFiles: Bool { if case .missing = programs.thisMacMarfa { false } else { true } }

    /// Whether Homebrew updates and removes this Mac's Marfa.
    var isMarfaFromHomebrew: Bool { programs.thisMacMarfa.found?.isFromHomebrew == true }

    /// Where Marfa's files are, in words.
    var marfaFiles: String? { programs.thisMacMarfa.folder.map { Self.files(in: $0, home: programs.marfaHome) } }

    /// Where `folder` is, in words.
    static func files(in folder: URL, home: URL?) -> String {
        let home = home?.standardizedFileURL.path(percentEncoded: false)
        let parent = folder.standardizedFileURL.deletingLastPathComponent().path(percentEncoded: false)
        if let home, home.trimmingCharacters(in: ["/"]) == parent.trimmingCharacters(in: ["/"]) {
            return Words.filesInHome(folder.lastPathComponent)
        }
        return Words.filesAt((folder.path(percentEncoded: false) as NSString).abbreviatingWithTildeInPath)
    }

    private func offersUpdate(_ status: ServerStatus) -> Bool {
        guard status.running, status.answering, isOpenMarfaThisMacs, let update = programs.serverUpdate else {
            return false
        }
        return update.isAvailable && (update.updatesItself || isMarfaFromHomebrew) && !update.isMoving
    }

    private func lifecycleButtons(_ status: ServerStatus) -> [RowButton] {
        var buttons = [RowButton(action: status.running ? .stop : .start)]
        if offersUpdate(status) || programs.startNeedsUpdate {
            buttons.append(RowButton(action: .update, isMain: true))
        }
        return buttons
    }

    private func stateSentence(_ status: ServerStatus) -> String {
        guard status.running else { return Words.marfaStopped.string }
        return status.answering ? Words.marfaRunning.string : Words.marfaNotAnswering.string
    }

    private func marfaLine(_ status: ServerStatus) -> String {
        let state: Words.MarfaState = !status.running ? .stopped : status.answering ? .running : .notAnswering
        return Words.marfaLine(
            state, startsAtLogin: status.autostart == "on",
            otherDevicesAt: status.access == "local" ? nil : Self.shown(status.address))
    }

    private func words(for task: MarfaTask) -> String {
        switch task {
        case .starting: Words.workStarting.string
        case .stopping: Words.workStopping.string
        case .removing: Words.workRemoving.string
        case .updating(let release?): Words.workUpdatingTo(release)
        case .updating(nil): Words.workUpdating.string
        }
    }

    static func words(for problem: MarfaProblem) -> String {
        switch problem {
        case .notStarted(let failure): Words.notStarted(failure.summary)
        case .startNeedsUpdate: Words.startNeedsUpdate.string
        case .notStopped(let failure): Words.notStopped(failure.summary)
        case .notRemoved(let failure): Words.notRemoved(failure.summary)
        case .notClosed(let reason): Words.notRemoved(reason)
        case .updateRefused(let reason): Words.notUpdated(reason)
        case .updateFailed(let release, _): Words.updateFailed(release)
        case .rolledBack(let release, let back, _): Words.rolledBack(release, back: back)
        case .updateUnknown: Words.marfaUpdateUnknown.string
        }
    }

    // MARK: The connector host

    /// The connector host's row, which always shows.
    var host: ProgramRow {
        let name = Words.hostName.string
        switch programs.shownHost(open: context.control?.address) {
        case .unknown:
            return ProgramRow(name: name, line: RowLine(words: Words.hostWhat.string), end: .buttons([]))
        case .notInstalled:
            guard programs.canInstallHost else {
                return ProgramRow(
                    name: name, line: RowLine(words: Words.hostNotThisBuild.string),
                    end: .buttons([RowButton(action: .install, isEnabled: false)]))
            }
            let line =
                programs.hostProblem == .removedListingUnknown
                ? RowLine(words: Words.hostRemovedListingUnknown.string, needsYou: true)
                : RowLine(words: Words.hostNotInstalled.string)
            return ProgramRow(
                name: name, line: line,
                end: .buttons([RowButton(action: .install, isEnabled: context.control != nil)]))
        case .installing:
            return ProgramRow(
                name: name, line: RowLine(words: Words.hostWhat.string),
                end: .working(Words.workInstalling.string))
        case .failed:
            return ProgramRow(
                name: name,
                line: RowLine(
                    words: programs.hostProblem.map { words(for: $0) } ?? Words.hostFailed.string, needsYou: true),
                end: .buttons([
                    RowButton(action: .showHostLog), RowButton(action: .tryAgain, isEnabled: context.control != nil),
                ]))
        case .proofUnavailable:
            return ProgramRow(
                name: name, line: RowLine(words: Words.hostProofUnavailable.string, needsYou: true),
                end: .buttons([
                    RowButton(action: .declineInstall), RowButton(action: .tryAgain, isEnabled: context.control != nil),
                ]))
        case .unconfirmed(let why):
            return ProgramRow(
                name: name, line: RowLine(words: Words.hostUnconfirmed(why).string, needsYou: true),
                end: .buttons([
                    RowButton(action: .declineInstall), RowButton(action: .tryAgain, isEnabled: context.control != nil),
                ]))
        case .proofFailed:
            return ProgramRow(
                name: name, line: RowLine(words: Words.hostProofFailed(context.appName), needsYou: true),
                end: .buttons([RowButton(action: .showHostLog)]))
        case .proofOutdated:
            return ProgramRow(
                name: name, line: RowLine(words: Words.hostProofOutdated(context.appName), needsYou: true),
                end: .buttons([RowButton(action: .showHostLog)]))
        case .unreadable(let failure):
            let words = programs.hostProblem.map { words(for: $0) } ?? Words.unreadable(failure.summary)
            return ProgramRow(name: name, line: RowLine(words: words, needsYou: true), end: .buttons([]))
        case .installed(let status):
            return installedHost(status)
        case .updating(let status, let release):
            return ProgramRow(
                name: hostName(status), line: RowLine(words: link(status)),
                end: .working(release.map { Words.workUpdatingTo($0) } ?? Words.workUpdating.string))
        case .removing(let status):
            return ProgramRow(
                name: status.map(hostName) ?? name, line: RowLine(words: status.map(link) ?? Words.hostWhat.string),
                end: .working(Words.workRemoving.string))
        case .stillListed(let listed):
            let canRetry = SameMarfa.matches(listed.origin, context.control?.address)
            let words =
                canRetry
                ? Words.hostStillListed.string : Words.hostStillListedElsewhere(Self.shown(listed.origin ?? ""))
            let buttons =
                canRetry
                ? [RowButton(action: .retryUnlisting, isMain: true)]
                : programs.canInstallHost && context.control != nil ? [RowButton(action: .install)] : []
            return ProgramRow(name: name, line: RowLine(words: words, needsYou: true), end: .buttons(buttons))
        case .unlisting:
            return ProgramRow(
                name: name, line: RowLine(words: Words.hostStillListed.string),
                end: .working(Words.workRemoving.string))
        case .mayBeListed(let listed):
            let canSettle = SameMarfa.matches(listed.origin, context.control?.address)
            let words =
                canSettle
                ? Words.hostMayBeListed.string : Words.hostMayBeListedElsewhere(Self.shown(listed.origin ?? ""))
            let buttons =
                canSettle ? [RowButton(action: .settleHost, isMain: true, isEnabled: !programs.isWorkingOnHost)] : []
            return ProgramRow(name: name, line: RowLine(words: words, needsYou: true), end: .buttons(buttons))
        }
    }

    /// Whether the host's own rows show: Update automatically and Remove, with the caption.
    var showsHostControls: Bool {
        switch programs.connectorHost {
        case .installed, .updating, .removing, .unreadable: true
        default: false
        }
    }

    /// Whether the daily check can be changed now.
    var canChangeDailyUpdates: Bool {
        guard case .installed = programs.connectorHost else { return false }
        return !programs.isWorkingOnHost
    }

    /// Whether the host checks daily, or is being set to.
    var dailyUpdates: Bool {
        if let change = programs.dailyUpdatesChange { return change }
        switch programs.connectorHost {
        case .installed(let status), .updating(let status, _), .removing(let status?): return status.dailyUpdates
        default: return false
        }
    }

    /// Whether Remove is offered for the host.
    var canRemoveHost: Bool {
        guard !programs.isWorkingOnHost else { return false }
        switch programs.connectorHost {
        case .installed, .unreadable: return true
        default: return false
        }
    }

    private func installedHost(_ status: ConnectorHostStatus) -> ProgramRow {
        let check = programs.hostCheck
        let available = check?.update.available == true
        var buttons = [RowButton(action: .checkForUpdates, isEnabled: !programs.isCheckingHost)]
        if available {
            buttons.append(
                RowButton(
                    action: .updateHost, isMain: true,
                    isEnabled: !programs.isCheckingHost && !programs.isWorkingOnHost))
        }
        if let problem = programs.hostProblem {
            return ProgramRow(
                name: hostName(status), line: RowLine(words: words(for: problem), needsYou: true),
                end: .buttons(buttons))
        }
        let found: Words.HostCheck =
            check.map { available ? .available($0.update.newest) : checked($0.checkedAt) } ?? .notChecked
        let words = Words.hostLine(
            hostLink(status), notRunning: status.isStopped && !programs.isStartingHost, check: found)
        return ProgramRow(name: hostName(status), line: RowLine(words: words), end: .buttons(buttons))
    }

    private func hostName(_ status: ConnectorHostStatus) -> String {
        status.release.map { Words.hostNamed($0) } ?? Words.hostName.string
    }

    private func link(_ status: ConnectorHostStatus) -> String {
        Words.hostLine(hostLink(status))
    }

    private func hostLink(_ status: ConnectorHostStatus) -> Words.HostLink {
        guard status.linked else { return .notLinked }
        if SameMarfa.matches(status.origin, context.control?.address) { return .linked }
        return .linkedTo(Self.shown(status.origin ?? ""))
    }

    private func checked(_ date: Date) -> Words.HostCheck {
        if calendar.isDate(date, inSameDayAs: now) {
            return .checkedToday(Self.time(date, calendar: calendar, locale: locale))
        }
        let style = Date.FormatStyle(
            date: .abbreviated, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return .checked(date.formatted(style))
    }

    /// A time of day as this Mac writes it.
    static func time(_ date: Date, calendar: Calendar, locale: Locale) -> String {
        date.formatted(
            Date.FormatStyle(
                date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    private func words(for problem: HostProblem) -> String {
        switch problem {
        case .notChecked(let failure): Words.notChecked(failure.summary)
        case .notUpdated(let failure): Words.notUpdated(failure.summary)
        case .dailyUpdatesNotChanged(let failure): Words.dailyNotChanged(failure.summary)
        case .notRemoved(let failure): Words.notRemoved(failure.summary)
        case .personsHostRuns: Words.hostPersonsHostRuns.string
        case .removedListingUnknown: Words.hostRemovedListingUnknown.string
        case .notForgotten(let reason): Words.hostNotForgotten(reason)
        }
    }

    /// An address as a person reads it: its host and port, without the scheme.
    static func shown(_ address: String) -> String {
        guard let url = URL(string: address), let host = url.host(percentEncoded: false) else { return address }
        return url.port.map { "\(host):\($0)" } ?? host
    }
}

extension MarfaProblem {
    /// Whether Marfa's log says more about it.
    var hasLog: Bool {
        switch self {
        case .notStarted, .updateFailed, .rolledBack: true
        default: false
        }
    }
}
