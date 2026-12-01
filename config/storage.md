## Persistent storage

The organization selects a storage provider and its non-secret properties in `storage.json`. The initial provider is rclone with a restricted Google Drive remote. Credentials are supplied by the consumer's trusted workflow, never by configuration. No billing account or public sharing is required.

The namespace is `<root>/<repository>/<key>`, with repository identity taken from GitHub. Objects are immutable; keys include their content SHA-256 and run identity where applicable. No synchronization, purge, or automatic deletion is enabled. Retention days are an advisory threshold for review, not a deletion schedule. The maximum object size is a per-object guardrail, not a reservation or hard cap on total Drive usage.

GitHub artifacts remain the short-lived inter-job transport; persistent copies supplement them. Existing GitHub release assets and publication receipts stay in GitHub. The shared OAuth credential can access the application-managed Drive files; repository prefixes organize data but do not enforce authorization isolation.

Use the organization's trusted configuration at one Git revision per operation. Merge this policy before enabling a production consumer. Switching providers requires a compatible adapter and explicit data migration.
