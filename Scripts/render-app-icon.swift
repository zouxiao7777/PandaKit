import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Finder masks the full square. The transparent artwork remains the in-app logo.
let input = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
      let artwork = CGImageSourceCreateImageAtIndex(source, 0, nil),
      artwork.width == artwork.height,
      let canvas = CGContext(data: nil, width: artwork.width, height: artwork.height,
                             bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("Cannot read square PandaKit artwork at \(input.path)")
}
let bounds = CGRect(x: 0, y: 0, width: artwork.width, height: artwork.height)
// Match the apricot at the artwork's edge (#FAD4AA).
canvas.setFillColor(red: 250.0 / 255, green: 212.0 / 255, blue: 170.0 / 255, alpha: 1)
canvas.fill(bounds)
canvas.draw(artwork, in: bounds)
guard let image = canvas.makeImage(),
      let writer = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("Cannot create app icon at \(output.path)")
}
CGImageDestinationAddImage(writer, image, nil)
guard CGImageDestinationFinalize(writer) else { fatalError("Cannot write app icon at \(output.path)") }
