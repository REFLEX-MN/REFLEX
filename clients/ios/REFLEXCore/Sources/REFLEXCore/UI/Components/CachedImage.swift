import SwiftUI
import Kingfisher

/// Cached image view using Kingfisher for memory + disk caching.
///
/// `placeholderURL` is a smaller copy of the same photo (the list thumbnail,
/// usually already cached), shown at once while the sharp image loads.
public struct CachedImage: View {
    public let url: URL?
    public var contentMode: SwiftUI.ContentMode = .fill
    public var highResolution: Bool = false
    public var placeholderURL: URL? = nil

    // Max pixel sizes. Catalog photos arrive CDN-sized (600 / 1200 wide), so
    // these pass them through untouched and only shrink legacy originals.
    // Kingfisher caches per processor, so `prefetch` must use the same ones.
    nonisolated static let thumbnailProcessor = DownsamplingImageProcessor(size: CGSize(width: 900, height: 900))
    nonisolated static let highResolutionProcessor = DownsamplingImageProcessor(size: CGSize(width: 1800, height: 1800))

    public var body: some View {
        if let url {
            if highResolution {
                KFImage(url)
                    .placeholder { placeholder }
                    .onFailure { _ in }
                    .fade(duration: 0.15)
                    .setProcessor(Self.highResolutionProcessor)
                    .backgroundDecode()
                    .cacheOriginalImage()
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                KFImage(url)
                    .placeholder { placeholder }
                    .onFailure { _ in }
                    .fade(duration: 0.12)
                    .setProcessor(Self.thumbnailProcessor)
                    .backgroundDecode()
                    .cancelOnDisappear(true)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            }
        } else {
            surface
        }
    }

    @ViewBuilder
    private var placeholder: some View {
        if let placeholderURL, placeholderURL != url {
            KFImage(placeholderURL)
                .placeholder { surface }
                .setProcessor(Self.thumbnailProcessor)
                .backgroundDecode()
                .resizable()
                .aspectRatio(contentMode: contentMode)
        } else {
            surface
        }
    }

    // Flat surface, no spinner: photos land fast enough that a spinner only flickers.
    private var surface: some View {
        Color.backgroundSecondary
    }
}

public extension CachedImage {
    /// Convenience init from optional String URLs
    init(
        urlString: String?,
        contentMode: SwiftUI.ContentMode = .fill,
        highResolution: Bool = false,
        placeholderURLString: String? = nil
    ) {
        self.url = urlString.flatMap { URL(string: $0) }
        self.contentMode = contentMode
        self.highResolution = highResolution
        self.placeholderURL = placeholderURLString.flatMap { URL(string: $0) }
    }

    /// Starts downloading photos before their views appear, into the same
    /// cache entries `CachedImage` reads, so scrolling and covers show at once.
    /// Call off the main thread: the first touch of Kingfisher's disk cache
    /// can take a while.
    nonisolated static func prefetch(thumbnails: [String], highResolution: [String] = []) {
        let thumbnailURLs = thumbnails.compactMap(URL.init(string:))
        let highResolutionURLs = highResolution.compactMap(URL.init(string:))
        if !highResolutionURLs.isEmpty {
            ImagePrefetcher(
                urls: highResolutionURLs,
                options: [.processor(highResolutionProcessor), .backgroundDecode, .cacheOriginalImage]
            ).start()
        }
        if !thumbnailURLs.isEmpty {
            ImagePrefetcher(
                urls: thumbnailURLs,
                options: [.processor(thumbnailProcessor), .backgroundDecode]
            ).start()
        }
    }
}

#Preview {
    VStack(spacing: 20) {
        CachedImage(urlString: "https://picsum.photos/200")
            .frame(width: 150, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 12))

        CachedImage(url: nil)
            .frame(width: 150, height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
