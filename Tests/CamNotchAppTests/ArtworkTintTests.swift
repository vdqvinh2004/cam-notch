import CoreGraphics
import Testing
@testable import CamNotch

private func solid(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGImage {
    let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
    return context.makeImage()!
}

@Test func artworkTintIsTheVividColourBrightenedAndGreyBecomesWhite() throws {
    let red = try #require(ArtworkThumbnail.accentColor(solid(0.4, 0.1, 0.1))?.components)
    #expect(red[0] > 0.95 && red[1] < 0.4 && red[2] < 0.4)
    // A mostly grey cover with a small saturated patch still gives that patch's hue.
    let context = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
    context.setFillColor(CGColor(srgbRed: 0.1, green: 0.2, blue: 0.8, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
    let blue = try #require(ArtworkThumbnail.accentColor(context.makeImage()!)?.components)
    #expect(blue[2] > 0.95 && blue[0] < 0.5)
    let grey = try #require(ArtworkThumbnail.accentColor(solid(0.3, 0.3, 0.3))?.components)
    #expect(grey.allSatisfy { $0 > 0.99 })
}
