import Foundation
import ImageIO
import CoreGraphics

let file = URL(fileURLWithPath: "examples/FeedPager/App/Media/9701049.jpg")
let data = try Data(contentsOf: file)
print("JPEG bytes", data.count)

func decode(maxPixel: Int?) -> CGImage {
    let options = [kCGImageSourceShouldCache: false] as CFDictionary
    let source = CGImageSourceCreateWithData(data as CFData, options)!
    guard let maxPixel else {
        return CGImageSourceCreateImageAtIndex(source, 0,
            [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)!
    }
    let settings: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixel
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, settings as CFDictionary)!
}

func cost(_ image: CGImage) -> Int {
    image.bytesPerRow * image.height
}

// A single local asset with a fixed orientation. Cache only the decoded variant.
struct Key: Hashable {
    let source: URL
    let pixels: Int
}
var cache: [Key: CGImage] = [:]
func variant(_ pixels: Int) -> CGImage {
    let key = Key(source: file, pixels: pixels)
    if let hit = cache[key] { return hit }
    let image = decode(maxPixel: pixels)
    cache[key] = image
    return image
}

let full = decode(maxPixel: nil)
let card = variant(480)
let naive = variant(144)
let target = 48 * 3
// Aspect fill requires both sides to cover the target square before cropping.
let needed = Int(ceil(Double(target * full.height) / Double(full.width)))
let avatar = variant(needed)
precondition(naive.width < target && avatar.width >= target)
precondition(avatar === variant(needed) && card !== avatar && cache.count == 3)
precondition(cost(card) < cost(full) && cost(avatar) < cost(card))
for image in [full, card, naive, avatar] {
    print(image.width, image.height, "stride", image.bytesPerRow, "bytes", cost(image))
}
let urlOnly = [file: naive]
precondition(urlOnly[file]!.height < card.height)
print("PASS: URL-only hit is undersized, size-specific cache preserves the variant")
