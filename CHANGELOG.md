# Changelog

## 2.0.0

Local-first JSON collections with optional AES-GCM encryption, actor and Combine wrappers, and single-value storage. While `loadError` is set, collection writes return without changing memory or disk until `reload()` or `removeFile()`.

- Collection services: `Service`, `PublishedService`, `ActorService`, `SingleValueService`, `BlobService`.
- `Storable.migrationDefaults` supplies default values for missing JSON keys on load.
- `loadError`, `lastError`, `CollectionLoadState`, coalesced persist, backups, lazy `unload()`, O(1) `fetch(id:)` index.
- Writes blocked when the backing file failed to load; recover via `reload()` or `removeFile()`.
- Keychain-backed encryption keys; `Encryption.migrateKeyStringToKeychain` on Apple platforms.
- `ActorService` exposes persist failures via `lastError` (no silent `try?` on disk write).
- `collectionDidChange()` on `Service` runs after collection changes, successful persist, and persist failures (not after blocked writes).
- Duplicate ids in one JSON file collapse last-wins; load logs the count of dropped duplicates.

### Breaking

- `ActorService.init` does not throw.
- `Destination.cloud` removed; use `.iCloud`.
- `SingleValueService`: use `load()` only; missing file returns `nil`, corrupt file throws.

## 1.0.0

Initial public API: file-backed collections, encryption, destinations, and migration defaults for evolving models.