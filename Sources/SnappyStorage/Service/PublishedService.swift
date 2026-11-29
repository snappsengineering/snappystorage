#if canImport(Combine)
import Combine
import Foundation

open class PublishedService<T: Storable>: Service<T>, ObservableObject {

    // MARK: - Properties

    @Published public var published: Set<T> = []

    // MARK: - Lifecycle

    public override init(
        destination: Destination = .local(.applicationSupportDirectory),
        fileName: String? = nil,
        fileExtension: String = "json",
        jsonEncoder: JSONEncoder = JSONEncoder(),
        jsonDecoder: JSONDecoder = JSONDecoder(),
        encryption: Encryption? = nil,
        configuration: ServiceConfiguration = ServiceConfiguration()
    ) {
        super.init(
            destination: destination,
            fileName: fileName,
            fileExtension: fileExtension,
            jsonEncoder: jsonEncoder,
            jsonDecoder: jsonDecoder,
            encryption: encryption,
            configuration: configuration
        )
        published = collection
    }

    // MARK: - Collection

    open override func collectionDidChange() {
        let refresh = { [self] in
            objectWillChange.send()
            published = collection
        }
        if Thread.isMainThread {
            refresh()
        } else {
            DispatchQueue.main.async(execute: refresh)
        }
    }
}
#endif
