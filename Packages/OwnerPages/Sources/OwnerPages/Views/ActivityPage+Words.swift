import Marfa
import MarfaAPI

/// The words for the audit log's entries: each action as a plain verb, and the thing it was made to by its kind.
///
/// The actions are those of the contract's two tables of audit actions (`conformance/spec/events.md`, "The audit
/// log"), and the others the server writes, such as a passkey's or a plugin's.
extension ActivityPage {
    /// The thing the change was made to, never by its identifier.
    ///
    /// An item shows its title once read, a set of items its count or, when it holds one item, that item's title, an
    /// edge its type's label, and anything else its kind, with its name where the entry holds one.
    static func what(_ entry: AuditEntry, in log: AuditLogModel) -> String {
        switch entry.resourceType {
        case "item", "items.bulk", "items.trash", "items.trash_named":
            if let id = AuditLogModel.item(of: entry) { return title(of: id, in: log) }
            let count = itemCount(of: entry)
            return count == 1 ? Words.activityItem.string : Words.activityItems(count)
        case "edge":
            return entry.details["edge_type"]?.string.flatMap { log.edgeLabels[$0] } ?? Words.activityWhatEdge.string
        case "edges.bulk":
            let count = entry.resourceID == nil ? entry.details["total"]?.integer.map(Int.init) ?? 1 : 1
            return count == 1 ? Words.activityWhatEdge.string : Words.activityEdges(count)
        default:
            let kind = whatWords[entry.resourceType]?.string ?? words(entry.resourceType)
            let name = namedByID.contains(entry.resourceType) ? entry.resourceID : entry.details["name"]?.string
            return [kind, name].compactMap { $0 }.joined(separator: " ")
        }
    }

    private static func title(of id: String, in log: AuditLogModel) -> String {
        if let title = log.itemTitles[id] { return title.isEmpty ? Words.activityItemUntitled.string : title }
        return (log.goneItems.contains(id) ? Words.activityItemNotHeld : Words.activityItem).string
    }

    /// How many items an entry for a set of items counts: those it lists, or the number it gives.
    private static func itemCount(of entry: AuditEntry) -> Int {
        if let ids = AuditLogModel.itemIDs(of: entry) { return ids.count }
        let given = ["total", "moved", "deleted"].lazy.compactMap { entry.details[$0]?.integer }.first
        return given.map(Int.init) ?? 1
    }

    /// What was done, as a plain verb, such as Created for `item.create`.
    ///
    /// An action the app has no words for is written out from its name, as `connector.hold` is "Connector hold".
    static func verb(of action: String) -> String {
        let word =
            verbWords[action]
            ?? action.split(separator: ".").last.flatMap { verbEndings[String($0)] }
        return word?.string ?? words(action)
    }

    /// A name such as `connector.rewrite_request` as words: "Connector rewrite request".
    private static func words(_ name: String) -> String {
        let spaced = name.replacing(/[._]/, with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    /// The kinds whose identifier is a name a person knows, such as `core.note` for a type.
    private static let namedByID: Set<String> = ["type", "edge_type", "plugin", "source"]

    /// The kinds of the resources the server records, other than items and edges.
    private static let whatWords: [String: Words] = [
        "type": .activityWhatType, "edge_type": .activityWhatEdgeType,
        "source": .activityWhatSource, "key": .activityWhatKey, "config": .sectionSettings,
        "webhook": .activityWhatWebhook, "webhook_delivery": .activityWhatWebhookDelivery,
        "connector": .activityWhatConnector, "connector_host": .activityWhatHost, "plugin": .activityWhatPlugin,
        "passkey": .activityWhatPasskey, "owner": .activityWhatOwner, "instance": .activityServer,
        "oauth_client": .activityWhatApp, "oauth_grant": .activityWhatSignIn, "sign_in": .activityWhatSignIn,
        "cloud_link": .activityWhatCloudLink, "blob": .activityWhatFile, "transfer": .activityWhatTransfer,
        "items.bulk_action": .activityWhatBulkChange, "url": .activityWhatWebAddress, "export": .activityWhatExport,
        "restore_archive": .activityWhatArchive, "inbound_endpoint": .activityWhatInboundAddress,
        "app_vendor": .activityWhatAppMaker, "store": .activityWhatFileStore,
    ]

    private static let verbWords: [String: Words] = [
        "item.update": .activityEdited, "item.tag": .activityTagged, "item.untag": .activityUntagged,
        "item.tags.replace": .activityRetagged, "item.transition": .activityMoved,
        "item.delete": .activityMovedToBin, "items.trash": .activityMovedToBin,
        "items.trash_named": .activityMovedToBin,
        "item.restore": .activityRestored, "item.purge": .activityDeletedForGood,
        "items.trash_purged": .activityDeletedForGood, "items.bulk": .activityChangedInBatch,
        "items.tombstones": .activityDeletionsSettled, "extension.set": .activityExtensionChanged,
        "extension.delete": .activityExtensionRemoved, "edges.bulk": .activityChangedInBatch,
        "rows.write": .activityRowsChanged, "rows.undo": .activityRowsUndone, "type.icon.set": .activityIconChanged,
        "type.icon.clear": .activityIconRemoved, "export.run": .activityExported,
        "restore_archive": .activityRestoredArchive, "blob.upload": .activityUploaded,
        // `blob.fetch` was `mcp.file_fetch` before Marfa 0.0.184, and earlier entries keep that name.
        "blob.fetch": .activityFetched, "mcp.file_fetch": .activityFetched, "items.bulk_action": .activityQueued,
        "items.bulk_action.chunk": .activityPartDone, "items.bulk_action.cancel": .activityCancelled,
        "owner.claimed": .activityClaimed, "instance.update.started": .activityUpdateStarted,
        "instance.clock.confirmed": .activityClockConfirmed, "webhook.secret.replace": .activitySecretReplaced,
        "webhook.delivery.redeliver": .activitySentAgain, "connector.rewrite_request": .activityRewriteRequested,
        "connector.rewrite_done": .activityRewriteFinished, "backup_folder.adopt": .activityAdopted,
        "cloud.link_start": .activityLinkingStarted, "cloud.linked": .activityLinked,
        "cloud.link_failed": .activityLinkingFailed, "cloud.unlink": .activityUnlinked,
        "cloud.sign_in_address_move": .activitySignInAddressChanged, "items.feed_expired": .activityExpiredFromFeed,
        "item.versions_thinned": .activityOldVersionsRemoved, "item.enrich": .activityDetailsFilledIn,
        "blob.copy_struck": .activityLostCopyRemoved, "blob.copy_dropped": .activityCopyRemoved,
        "blob.copy_replicated": .activityCopyMade, "auth.grant.retired": .activityEndedUnused,
        "auth.sign_in.success": .activitySignedIn, "auth.sign_in.failed": .activitySignInFailed,
        "auth.sign_in.ended": .activitySignedOut, "auth.device_code.issued": .activityCodeIssued,
        "auth.code.issued": .activityCodeIssued, "auth.scopes.narrowed": .activityAccessNarrowed,
        "auth.grant.narrowed": .activityAccessNarrowed, "auth.grant.reused": .activityAllowedAgain,
        "auth.token.issued": .activityTokenIssued, "auth.refresh.replayed": .activityUsedTokenSentAgain,
        "owner.password.changed": .activityPasswordChanged, "owner.password.recovered": .activityPasswordReset,
        "instance.setup_code.issued": .activitySetupCodeIssued,
        "instance.setup_code.exchanged": .activitySetupCodeUsed,
        "owner.recovery_code.issued": .activityRecoveryCodeIssued,
        "owner.recovery_code.exchanged": .activityRecoveryCodeUsed,
        "instance.setup_ticket.issued": .activitySetupCodeIssued, "auth.code.replayed": .activitySignInCodeUsedAgain,
        "plugin.install": .activityInstalled, "plugin.connector_assign": .activityAssigned,
        "connector.pause": .activityPaused, "connector.resume": .activityResumed,
        "connector.run_request": .activityRunRequested, "connector.interval": .activityScheduleChanged,
        "connector.interval_clear": .activityScheduleRemoved, "app_vendor.move": .activityMoved,
    ]

    /// The verb for an action by the last part of its name, such as `webhook.delete`.
    private static let verbEndings: [String: Words] = [
        "create": .activityCreated, "created": .activityCreated, "update": .activityChanged,
        "replace": .activityChanged, "set": .activityChanged, "mapping_change": .activityChanged,
        "settings_change": .activityChanged, "changed": .activityChanged, "delete": .activityDeleted,
        "retire": .activityDeleted, "register": .activityAdded, "added": .activityAdded,
        "clear": .activityRemoved, "remove": .activityRemoved, "removed": .activityRemoved,
        "purge": .activityRemoved, "purged": .activityRemoved, "revoke": .activityRevoked,
        "revoked": .activityRevoked, "renamed": .activityRenamed,
    ]
}
