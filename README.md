# SnappyStorage

[![Swift](https://img.shields.io/badge/Swift-6.0-orange.svg)](https://swift.org)
[![Platforms](https://img.shields.io/badge/platforms-iOS%2016%20%7C%20macOS%2013%20%7C%20tvOS%2016%20%7C%20watchOS%209-lightgrey.svg)](#requirements)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Local-first persistence for Swift apps. File-backed JSON storage with optional AES-GCM encryption.

## Requirements

Swift 6.0+, iOS 16 / macOS 13 / tvOS 16 / watchOS 9.

## Installation

```swift
.package(url: "https://github.com/snappsengineering/snappystorage.git", from: "2.0.0")
```

## Development

`swift test --enable-code-coverage` and `./scripts/coverage-gate.sh` require **100% line coverage** on `Sources/SnappyStorage`.

## Services

| Service | Use for |
|---|---|
| `Service<T>` | Synchronous `Set<T>` collection, one JSON file per collection |
| `PublishedService<T>` | Same, with `@Published` for SwiftUI / Combine |
| `ActorService<T>` | Actor-isolated async API with `AsyncStream` updates (`T: Sendable`) |
| `SingleValueService<T>` | Any single `Codable` value (replaces `UserDefaults`) |
| `BlobService` | Raw `Data` (PDFs, images) that isn't `Storable` |

`Service`, `PublishedService`, and `SingleValueService` are not thread-safe on their own. Call from one queue (e.g. `@MainActor`) or use `ActorService`.

## Quick start

Models conform to `Storable` (`id: String`, `Codable`, `Hashable`; equality and hashing use `id`). Default `generateHexID()` uses 12 uppercase hex characters.

```swift
struct Note: Storable {
    var id: String = Note.generateHexID()
    var title: String
    var body: String
}
```

When you add properties, declare defaults so older JSON still decodes:

```swift
struct Note: Storable {
    var id: String
    var title: String
    var color: String

    static var migrationDefaults: [String: Any] { ["color": "gray"] }
}
```

### Collections

```swift
let notes = Service<Note>()

notes.save(note)
notes.delete(note)
notes.replace([a, b])
notes.batch { $0.insert(c); $0.remove(a) }
let all = notes.fetchAll()
let one = notes.fetch(id: "abc123")
```

`count` and `fetch(id:)` are O(1). `unload()` drops the in-memory copy; the next access reloads from disk.

### Failed load

A corrupt or undecryptable file loads as an empty in-memory collection with `loadError` set. While `loadError` is set, `save`, `delete`, `replace`, `batch`, `setExactlyOne`, and `setDefaultItem` return immediately: the in-memory collection stays as after the failed load, disk is unchanged, and `loadError` is copied into `lastError`.

| Exit | When | Effect |
|---|---|---|
| `reload()` | Underlying issue fixed | Re-read disk; refresh `loadError` / `lastError` |
| `removeFile()` | User accepts reset | Delete file; clear errors; empty collection; writes persist again |

```swift
if notes.loadState == .failed, let error = notes.loadError {
    print("load failed: \(error)")
}
if let error = notes.lastError { print("blocked or persist failure: \(error)") }

try? notes.removeFile()
notes.reload()
```

Read `loadError` and `lastError` after a blocked call; collection observers are not notified when a blocked write leaves the collection unchanged.

### Model evolution

Add optional properties or `decodeIfPresent` with defaults. Use `Storable.migrationDefaults` for keys missing from older JSON.

### Threading and iCloud

`Service` serializes collection state, `loadError`, `lastError`, and coalesced persist scheduling behind an internal lock; treat it as single-queue usage for mutations. Use `ActorService` for concurrent access. `.iCloud` is last-writer-wins with no conflict coordination.

### Single value

`load()` is the only read API: `nil` if the file is missing, **throws** if corrupt.

```swift
let config = SingleValueService<AppConfig>(fileName: "AppConfig")
try config.save(AppConfig(theme: "dark", fontSize: 16))
let value = try config.load()
```

### Encryption

```swift
let service = Service<Note>(encryption: Encryption(key: Encryption.generateKey()))
let store = KeychainKeyStore.forApp(bundleIdentifier: "com.example.app")
let keyed = Service<Note>(encryption: try Encryption(keychain: store))
```

### Async

```swift
let service = ActorService<Note>()
await service.save(note)
let all = await service.fetchAll()
for await update in service.updates { print("\(update.count) items") }
```

### Combine

```swift
let service = PublishedService<Note>()
```

### Blobs

```swift
let blob = BlobService(destination: .local(.applicationSupportDirectory),
                       fileName: "receipt-1", fileExtension: "pdf")
try blob.storeData(pdfData)
let data = try blob.fetchData()
try blob.remove()
```

## Destinations

```swift
Service<Note>(destination: .local(.applicationSupportDirectory))
Service<Note>(destination: .local(.documentDirectory))
Service<Note>(destination: .iCloud)
Service<Note>(destination: .custom("/absolute/path"))
```

## Example app

`Example/SnappyStorageDemo.xcodeproj` — sync, Combine, async, and encrypted storage.

## Limitations

- A file written without encryption cannot be read after encryption is enabled. Load sets `loadError` and writes stay blocked; migrate in the app by reading the file as plaintext, then saving with encryption enabled.
- One element that fails to decode fails the whole file (`loadError`, writes blocked). Version types or repair the file in the app.
- `migrationDefaults` fills missing top-level keys only; nested shapes or renamed fields need custom `Codable` in the app.
- Ids must be unique. Duplicate ids in a file collapse to the last entry on load (a warning logs how many duplicates were dropped), and the next save writes that collapsed set.

## License

MIT