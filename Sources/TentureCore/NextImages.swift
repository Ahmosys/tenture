import CoreGraphics
import Foundation

/// Chooses the images of `random` and `next`, and those to prepare for the change after that.
package struct NextImages {
    /// Work that decodes the image of a later change.
    package struct Preparation: Equatable, Sendable {
        /// Image to decode.
        let path: String
        /// Collection, folder or order it was chosen from.
        let collection: String?
        /// Area to fill.
        let size: CGSize
        /// Where to save the pixels.
        let file: URL

        /// Decode and save the image. A failure only makes the next change slower.
        package func run() { try? PreparedImage.save(path, collection: collection, filling: size, to: file) }
    }

    /// Image chosen for each display.
    package private(set) var destinations = Snapshot()
    /// Images to prepare, one per group.
    package private(set) var preparations = [Preparation]()
    /// Images decoded in advance, by path, with the group they are large enough for.
    private var prepared = [String: (image: PreparedImage, group: DisplayGroup)]()
    /// Folder that had no image, to explain why nothing was chosen.
    private var emptyFolder: String?

    /// Displays to change.
    private let targets: [Display]
    /// Wallpapers on screen.
    private let current: Snapshot
    /// Folder of the prepared images.
    private let caches: URL

    /// Start with no image chosen.
    package init(for targets: [Display], current: Snapshot, caches: URL) {
        self.targets = targets
        self.current = current
        self.caches = caches
    }

    /// Choose the image of a group. A group without another image to show keeps its own.
    ///
    /// - Parameters:
    ///   - group: Group with at least one display to change.
    ///   - collection: Collection given by the user. `nil` uses the folder of the group.
    ///   - sorting: Order in which the images are drawn.
    ///   - history: Progress of the random draws, updated.
    package mutating func choose(for group: DisplayGroup, collection: String? = nil, sorting: Sorting,
                                 history: inout History) {
        let targets = targets.filter { group.ids.contains($0.id) }
        let files = group.settings.images(collection: collection), size = pixelSize(group.displays)
        guard !files.isEmpty else {
            let root = group.settings.root
            emptyFolder = emptyFolder ?? (collection.map(root.appendingPathComponent) ?? root).path
            return
        }
        // No folder has such a name, so a random draw never takes a sorted image for its own.
        let source = sorting == .random ? collection ?? group.collection : "/" + sorting.rawValue
        let cache = PreparedImage.file(for: group, in: caches)
        let ready = PreparedImage(from: cache, collection: source, filling: size)
        let displayed = current.merging(destinations) { $1 }

        let file: URL?, next: String?
        if sorting == .random {
            file = history.draw(files, collection: source, current: displayed, preferring: ready?.image.path)
            // Drawn on a copy: the real draw happens at the next change, which can still refuse this image.
            var upcoming = history
            next = file.flatMap { file in
                let after = displayed.merging(targets.map { ($0.id, file.path) }) { $1 }
                return upcoming.draw(files, collection: source, current: after)?.path
            }
        } else {
            file = sorting.file(after: targets.first.flatMap { current[$0.id] }, in: files)
            next = sorting.file(after: file?.path, in: files)?.path
        }
        guard let file, targets.contains(where: { current[$0.id] != file.path }) else { return }
        for target in targets { destinations[target.id] = file.path }
        if let ready, ready.image.path == file.path { prepared[file.path] = (ready, group) }
        if let next { preparations.append(Preparation(path: next, collection: source, size: size, file: cache)) }
    }

    /// Throw the reason when no group has an image to show.
    package func validate() throws(TentureError) {
        guard destinations.isEmpty else { return }
        throw emptyFolder.map { .noImages(directory: $0) } ?? .noDifferentWallpaper
    }

    /// Take an image decoded in advance, when it is large enough for these displays.
    ///
    /// Its file becomes the one of the wallpaper on screen, so call this before running the preparations, once the
    /// change is certain.
    package mutating func take(_ path: String, for displays: [Display]) -> DecodedImage? {
        guard let ready = prepared[path], ready.group.ids.isSuperset(of: displays.map(\.id)) else { return nil }
        prepared[path] = nil
        return ready.image.moved(to: PreparedImage.file(.shown, for: ready.group, in: caches))
    }
}
