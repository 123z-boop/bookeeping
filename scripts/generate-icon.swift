import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Prepare the image-generated artwork for the iOS asset catalog; never redraw the logo.
let source = URL(fileURLWithPath: "Design/AppIcon.png")
let destination = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
      let artwork = CGImageSourceCreateImageAtIndex(imageSource, 0, nil), artwork.width == artwork.height else { fatalError("Missing or invalid square icon artwork") }
guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 4096,
                              space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { fatalError("Icon bitmap context unavailable") }
context.interpolationQuality = .high
context.draw(artwork, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
guard let prepared = context.makeImage(),
      let output = CGImageDestinationCreateWithURL(URL(fileURLWithPath: destination) as CFURL, UTType.png.identifier as CFString, 1, nil) else { fatalError("Icon preparation failed") }
CGImageDestinationAddImage(output, prepared, nil)
guard CGImageDestinationFinalize(output) else { fatalError("Icon PNG export failed") }
print("Prepared opaque 1024x1024 app icon from image-generated artwork")
