import AppKit
import Kit
import SwiftUI

/// An image of the app's asset catalog, by its name.
nonisolated struct BrandAsset: Hashable, Sendable {
    let rawValue: String

    static let qotaFolioGlyph = BrandAsset(rawValue: "QotaFolioGlyph")

    /// A provider's mark, by the name its `provider.json` gives it.
    static func mark(of provider: Provider) -> BrandAsset {
        BrandAsset(rawValue: provider.mark)
    }
}

/// Finds an image of the asset catalog. The app's bundle alone holds the catalog. A tool that draws the app's views, such as
/// `tools/views`, is no bundle, and takes it from the app that its own build put beside the framework.
@MainActor enum BrandAssetLoader {
    private final class BundleToken: NSObject {}

    private static var holders: [BrandAsset: Bundle] = [:]

    static func image(_ asset: BrandAsset) -> Image {
        Image(asset.rawValue, bundle: bundle(holding: asset))
    }

    private static func bundle(holding asset: BrandAsset) -> Bundle {
        if let known = holders[asset] { return known }

        let beside = Bundle(for: BundleToken.self).bundleURL.deletingLastPathComponent().appending(path: "QotaFolio.app")
        let places = [Bundle.main, Bundle(url: beside)].compactMap(\.self)
        guard let bundle = places.first(where: { $0.image(forResource: asset.rawValue) != nil }) else {
            fatalError("The image \(asset.rawValue) is in neither \(Bundle.main.bundleURL.path) nor \(beside.path).")
        }
        holders[asset] = bundle
        return bundle
    }
}
