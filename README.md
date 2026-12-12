# SnappyStorage

Small, typed, on-device storage for Swift. Codable models in a JSON file per type, single values, and raw files, optionally encrypted.

```swift
struct Note: Storable {
    var id = UUID()
    var title: String

    static var defaultSort: [KeyPathComparator<Note>] { [KeyPathComparator(\Note.title)] }
}

let notes = Service<Note>()
try await notes.load()
try await notes.save(Note(title: "Hello"))
notes.storedObjects
notes.fetch(where: { $0.title.hasPrefix("H") })
```

- Files live in Application Support by default (`Location.local`), or any folder with `.directory(url)`. A Mac app outside the sandbox shares Application Support with every other such app, so there the folder is `Application Support/<bundle id>/SnappyStorage`.
- Keep one `Service` per type and reuse it; it owns its file. `save` and `delete` load the file first if `load()` hasn't run yet. `fetch` and `storedObjects` return what's loaded.
- A file that can't be read throws (`SnappyError.corrupted`, `SnappyError.unsupportedSchema`, or the underlying file error), and `save`/`delete` won't write over a file they haven't read successfully. Duplicate ids count as corrupted. Match with `catch SnappyError.corrupted`; `SnappyError` is a struct, so new errors in later versions won't break your code.
- `Service<Note>(backupEnabled: true)` keeps a copy of the file as it was before the last write (`Note.json.backup`). The new file is written first and the backup updated after, so a failed or interrupted write never loses the current file; at worst the backup is one write behind. The rewrite when encryption is switched on or off counts as a write too. `restoreBackup()` puts it back, only if it can be read. Nothing is restored automatically. `reset()` keeps the backup until the next write, which removes it because there was no file before that write.
- `reset()` deletes the stored file and starts empty. Nothing is deleted unless you call it: offer it, or `restoreBackup()`, for `corrupted`, `keyNotFound` or `decryptionFailed`. For `unsupportedSchema` (`error.schema` has the number) and `newerVersion` ask the user to update the app instead. `migrationFailed` isn't a reason to reset either: the file is intact and the next `load` tries again.
- `Service<Note>(encryptionEnabled: true)` encrypts the file with AES-256-GCM. The key is created on first use and kept in the Keychain as `SnappyStorage.<storageName>`, one per type, readable after first unlock. On a Mac app outside the sandbox the key's account includes the bundle id, so other apps never share it. It moves with encrypted device backups, but not unencrypted ones. Turning encryption on or off converts the existing file on the next load or write. A missing key throws `SnappyError.keyNotFound`, a wrong key `SnappyError.decryptionFailed`, and the file is kept.
- `Service` is `open`: subclass it to add your own queries or side effects.

### Migrations

```swift
struct Note: Storable {
    var id = UUID()
    var body: String
    var pinned: Bool

    static var version: Int { 3 }

    // One step at a time, from version to version + 1; throw to stop
    static func migrate(_ object: inout [String: Any], from version: Int) throws {
        switch version {
        case 1: object["body"] = object.removeValue(forKey: "text")
        case 2: object["pinned"] = false
        default: break
        }
    }
}
```

- Bump `version` when the stored JSON shape changes; SnappyStorage won't infer it. A model that never set it is version 1. Both members have defaults, so a model that never changes needs neither.
- On `load`, an older file runs every step from its version up to the current one, each object at a time, in memory. A user several releases behind gets all the steps in one go and one write.
- The file is written only after every step ran and the result decodes as the current model. Otherwise `load` throws `SnappyError.migrationFailed` (`error.version` is the file's version, the description includes your step's error), nothing on disk changes, and `save`/`delete` stay blocked. Ship a fixed step and the next `load` finishes the upgrade.
- A file with a newer `version` than the model throws `SnappyError.newerVersion` and is never written over.
- Before the migrated file is written, the old bytes are kept as `Note.json.premigration`, still encrypted if they were, whatever `backupEnabled` says. Only the latest is kept. `restoreMigrationCopy()` puts it back and migrates it again; saves made since that migration are lost. Without a snapshot it throws `SnappyError.backupNotFound`, like `restoreBackup()`. `reset()` keeps it. `restoreBackup()` is the last ordinary save, which can be newer than the migration.
- `default: break` does nothing, so a forgotten case still loads if the model has defaults for the new fields. Test each step: write an old file into `.directory(tempURL)`, call `load()`, and check the result.
- `SingleValueService` uses the same `version` and `migrate` when its type conforms to `Versioned`; the steps run only when the stored value is a JSON object. Blobs have no version.

### One value

```swift
let settings = SingleValueService<Settings>()
let current = try await settings.load() ?? Settings()
try await settings.save(current)
settings.storedValue
```

- Stored as `<name>.json` next to the collections; `name` defaults to the type name. Give each value its own name, different from your types' `storageName`s.
- `load()` returns `nil` until a value is saved; `delete()` removes the file. `save` and `delete` won't replace a file they couldn't read (a newer schema included), so an older app version can't overwrite it. Encryption, `backupEnabled`, `restoreBackup()` and `reset()` work as for `Service`, and with a backup `restoreBackup()` undoes `delete()` too.

### Files

```swift
let recordings = BlobService(folder: "Recordings")
try await recordings.save(data, named: "take1.m4a")
try await recordings.load(named: "take1.m4a")
try await recordings.names()
try await recordings.delete(named: "take1.m4a")
```

- Raw bytes, one file per name in their own folder. Names are plain file names (no `/`, not starting with `.`, not ending in `.backup`), otherwise `SnappyError.invalidName`.
- `save` replaces the file without reading it first. Encryption and backups work as above, per file; `restoreBackup(named:)` undoes the last `save` or `delete`. `reset()` deletes the whole folder, backups included.
- Each call reads or writes the whole file in memory, and encrypting means an encrypted copy is held too.
- Locally, a file starting with `SNAPPYAES1` is taken as encrypted, even with encryption off, so it can be converted back. Don't save data that starts with those bytes.
- `BlobService(folder: "Recordings", iCloud: .visibleInFiles)` keeps the files in the app's iCloud container, in Documents so they show in the Files app under the app's name; `.hidden` syncs them outside Documents where only the app sees them. iCloud files are stored as they are, never encrypted (the key stays on the device), and have no backups. The app needs the iCloud Documents capability; without iCloud the calls throw `SnappyError.iCloudUnavailable`. `.visibleInFiles` also needs `NSUbiquitousContainerIsDocumentScopePublic` set to `true` for the container under `NSUbiquitousContainers` in Info.plist, otherwise `SnappyError.iCloudNotPublic`. Reads and writes go through `NSFileCoordinator`, and `load` downloads a file that isn't on the device yet. The first call looks up the container, which can take a moment; it is looked up again when the iCloud account changes, and a signed-out user gets `iCloudUnavailable`.
- iOS 18 / macOS 15 / tvOS 18 / watchOS 11 / visionOS 2, Swift 6.
- Add via Swift Package Manager: `https://github.com/snappsengineering/snappystorage`

Example: `Examples/SnappyNotes`.
