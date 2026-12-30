import MarfaAPI

/// The control a setting is drawn with, from its wire name.
///
/// A setting this list does not type is shown read-only.
enum SettingControl {
    case bool(ConfigKey<Bool>)
    case int(ConfigKey<Int>)
    case string(ConfigKey<String>)
    case readOnly
}

/// The unit a whole number is shown with, from the end of its wire name.
enum SettingUnit: Hashable {
    case days, hours, seconds, bytes
}

/// The sections of the Settings page, in the order they are shown.
enum SettingGroup: CaseIterable {
    case general, retention, reading, access, other
}

/// Maps the server's settings to typed controls.
///
/// The server lists settings by name, and marfa-swift builds a typed key only from its own statics, so each name is
/// listed here once.
enum SettingKeys {
    static func control(for name: String) -> SettingControl {
        switch name {
        case "allow_private_addresses": .bool(.allowPrivateAddresses)
        case "blob_cleanup_enabled": .bool(.blobCleanupEnabled)
        case "enrichment_enabled": .bool(.enrichmentEnabled)
        case "enrichment_ocr_enabled": .bool(.enrichmentOcrEnabled)
        case "error_reporting_enabled": .bool(.errorReportingEnabled)
        case "file_fetch_enabled": .bool(.fileFetchEnabled)
        case "heartbeat_enabled": .bool(.heartbeatEnabled)
        case "object_store_path_style": .bool(.objectStorePathStyle)
        case "rate_limit_enabled": .bool(.rateLimitEnabled)
        case "telemetry_enabled": .bool(.telemetryEnabled)
        case "update_check_enabled": .bool(.updateCheckEnabled)
        case "audit_retention_days": .int(.auditRetentionDays)
        case "backup_interval_seconds": .int(.backupIntervalSeconds)
        case "blob_cleanup_grace_seconds": .int(.blobCleanupGraceSeconds)
        case "blob_min_copies": .int(.blobMinCopies)
        case "disk_reserve_bytes": .int(.diskReserveBytes)
        case "enrichment_max_attempts": .int(.enrichmentMaxAttempts)
        case "enrichment_max_blob_bytes": .int(.enrichmentMaxBlobBytes)
        case "enrichment_max_inflated_bytes": .int(.enrichmentMaxInflatedBytes)
        case "enrichment_max_memory_bytes": .int(.enrichmentMaxMemoryBytes)
        case "enrichment_max_text_chars": .int(.enrichmentMaxTextChars)
        case "event_log_retention_days": .int(.eventLogRetentionDays)
        case "event_stream_max_viewers": .int(.eventStreamMaxViewers)
        case "file_fetch_max_bytes": .int(.fileFetchMaxBytes)
        case "file_fetch_timeout_seconds": .int(.fileFetchTimeoutSeconds)
        case "grant_inactivity_days": .int(.grantInactivityDays)
        case "inbound_backlog_bytes": .int(.inboundBacklogBytes)
        case "inbound_backlog_deliveries": .int(.inboundBacklogDeliveries)
        case "inbound_handled_retention_days": .int(.inboundHandledRetentionDays)
        case "inbound_in_flight_bytes": .int(.inboundInFlightBytes)
        case "inbound_max_bytes": .int(.inboundMaxBytes)
        case "inbound_pending_retention_days": .int(.inboundPendingRetentionDays)
        case "inbound_retained_bytes": .int(.inboundRetainedBytes)
        case "inbound_retained_deliveries": .int(.inboundRetainedDeliveries)
        case "max_bulk_request_bytes": .int(.maxBulkRequestBytes)
        case "max_request_bytes": .int(.maxRequestBytes)
        case "rate_limit_inbound_requests": .int(.rateLimitInboundRequests)
        case "rate_limit_keys_requests": .int(.rateLimitKeysRequests)
        case "rate_limit_requests": .int(.rateLimitRequests)
        case "rate_limit_window_seconds": .int(.rateLimitWindowSeconds)
        case "revoked_grant_retention_days": .int(.revokedGrantRetentionDays)
        case "row_log_retention_days": .int(.rowLogRetentionDays)
        case "trash_retention_days": .int(.trashRetentionDays)
        case "unapproved_app_retention_hours": .int(.unapprovedAppRetentionHours)
        case "version_daily_snapshot_days": .int(.versionDailySnapshotDays)
        case "version_max_versions": .int(.versionMaxVersions)
        case "version_recent_days": .int(.versionRecentDays)
        case "version_weekly_snapshot_days": .int(.versionWeeklySnapshotDays)
        case "webhook_backlog_bytes": .int(.webhookBacklogBytes)
        case "webhook_backlog_deliveries": .int(.webhookBacklogDeliveries)
        case "backup_path": .string(.backupPath)
        case "heartbeat_url": .string(.heartbeatUrl)
        case "name": .string(.name)
        case "object_store_access_key_id": .string(.objectStoreAccessKeyId)
        case "object_store_bucket": .string(.objectStoreBucket)
        case "object_store_endpoint": .string(.objectStoreEndpoint)
        case "object_store_prefix": .string(.objectStorePrefix)
        case "object_store_region": .string(.objectStoreRegion)
        case "object_store_secret_access_key": .string(.objectStoreSecretAccessKey)
        case "otel_exporter_otlp_endpoint": .string(.otelExporterOtlpEndpoint)
        case "otel_exporter_otlp_headers": .string(.otelExporterOtlpHeaders)
        case "otel_exporter_otlp_logs_endpoint": .string(.otelExporterOtlpLogsEndpoint)
        case "otel_exporter_otlp_logs_headers": .string(.otelExporterOtlpLogsHeaders)
        case "otel_exporter_otlp_metrics_endpoint": .string(.otelExporterOtlpMetricsEndpoint)
        case "otel_exporter_otlp_metrics_headers": .string(.otelExporterOtlpMetricsHeaders)
        case "otel_exporter_otlp_traces_endpoint": .string(.otelExporterOtlpTracesEndpoint)
        case "otel_exporter_otlp_traces_headers": .string(.otelExporterOtlpTracesHeaders)
        case "otel_resource_attributes": .string(.otelResourceAttributes)
        case "otel_service_name": .string(.otelServiceName)
        case "sign_in_address": .string(.signInAddress)
        default: .readOnly
        }
    }

    /// The unit a whole number is shown with, from the end of its wire name.
    static func unit(for name: String) -> SettingUnit? {
        if name.hasSuffix("_days") { return .days }
        if name.hasSuffix("_hours") { return .hours }
        if name.hasSuffix("_seconds") { return .seconds }
        if name.hasSuffix("_bytes") { return .bytes }
        return nil
    }

    /// The section a setting is shown in.
    ///
    /// A name not listed in a section is in ``SettingGroup/other``.
    static func group(for name: String) -> SettingGroup {
        if general.contains(name) { return .general }
        if retention.contains(name) { return .retention }
        if reading.contains(name) { return .reading }
        if access.contains(name) { return .access }
        return .other
    }

    private static let general: Set<String> = ["name"]

    private static let retention: Set<String> = [
        "trash_retention_days", "audit_retention_days", "event_log_retention_days", "row_log_retention_days",
        "version_recent_days", "version_daily_snapshot_days", "version_weekly_snapshot_days", "version_max_versions",
        "revoked_grant_retention_days", "grant_inactivity_days", "inbound_handled_retention_days",
        "inbound_pending_retention_days", "unapproved_app_retention_hours",
    ]

    private static let reading: Set<String> = [
        "enrichment_enabled", "enrichment_ocr_enabled", "enrichment_max_attempts", "enrichment_max_blob_bytes",
        "enrichment_max_inflated_bytes", "enrichment_max_memory_bytes", "enrichment_max_text_chars",
    ]

    private static let access: Set<String> = [
        "sign_in_address", "allow_private_addresses", "addresses", "cors_origins", "file_fetch_enabled",
        "file_fetch_max_bytes", "file_fetch_timeout_seconds",
    ]
}
