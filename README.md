# SnappyStorage

Local storage for Swift. Saves `Codable` models as JSON files on the device.

> [!NOTE]
> This is the original, small version. Further local storage work happens in [snappyDB](https://github.com/snappsengineering/snappydb), its successor. Use snappyDB for new projects.

## Why

Most apps start with simple data: a list of notes, workouts or settings. `UserDefaults` isn't built for lists of models, and Core Data, SwiftData or SQLite bring setup you don't need yet. SnappyStorage fills the gap, so you can save your models in a few lines.

## Design and trade-offs

- **One JSON file per type**, in Application Support by default, or in iCloud.
- **Whole collection in memory.** Reads are instant; each save rewrites the file.
- **No ordering, queries or relationships.** Sort and filter in Swift.
- **iCloud is last-write-wins.** There's no conflict merging.

## Requirements

Swift 6, iOS 16, macOS 13, tvOS 16, watchOS 9, visionOS 1.

## Install

```swift
.package(url: "https://github.com/snappsengineering/snappystorage.git", from: "1.0.0")
```

## Usage

```swift
struct Note: Storable {
    var id: String = Note.generateHexID()
    var title: String
}

let notes = Service<Note>()
let note = Note(title: "Hello")
notes.save(note)
let all = notes.fetchAll()   // unordered; sort where you display
notes.delete(note)
```

One value, such as settings:

```swift
let settings = SingleValueService<Settings>(fileName: "Settings")
try settings.save(Settings(darkMode: true))
let saved = try settings.load()
```

iCloud (needs the iCloud Documents capability):

```swift
let notes = Service<Note>(destination: .iCloud)
```

Files that earlier versions saved in Documents move to Application Support on first use.

## Example

![Example](docs/images/example.gif)

Open `Example/SnappyStorageDemo.xcodeproj` and run it. The Notes tab uses `Service`, the Settings tab uses `UserDefaults` and `SingleValueService`, and the Storage tab shows the raw files on disk.

## License

MIT
