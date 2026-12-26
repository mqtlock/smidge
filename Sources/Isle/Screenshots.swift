import Foundation

/// Puts each new screenshot on the shelf. Spotlight reports them as they are saved, wherever that is,
/// so there is nothing to poll and no folder to watch.
final class Screenshots: NSObject {
    static let shared = Screenshots()
    private let query = NSMetadataQuery()

    func start() {
        query.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1 AND kMDItemContentTypeTree == 'public.image'")
        query.searchScopes = [NSMetadataQueryLocalComputerScope]
        NotificationCenter.default.addObserver(self, selector: #selector(updated), name: .NSMetadataQueryDidUpdate, object: query)
        query.start()
    }

    @objc private func updated(_ note: Notification) {
        let added = note.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [NSMetadataItem] ?? []
        let new = added.compactMap { item -> URL? in
            // Older screenshots also show up here when they are moved or re-indexed.
            guard let created = item.value(forAttribute: NSMetadataItemFSCreationDateKey) as? Date, created.timeIntervalSinceNow > -60,
                  let path = item.value(forAttribute: NSMetadataItemPathKey) as? String else { return nil }
            return URL(filePath: path)
        }
        if !new.isEmpty { Shelf.shared.add(new, screenshots: true) }
    }
}
