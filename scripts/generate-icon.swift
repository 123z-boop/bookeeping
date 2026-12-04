import AppKit

// Prepare the image-generated artwork for the iOS asset catalog; never redraw the logo.
let source = URL(fileURLWithPath: "Design/AppIcon.png")
let destination = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
guard let artwork = NSImage(contentsOf: source), artwork.size.width == artwork.size.height,
      let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024,
                                    bitsPerSample: 8, samplesPerPixel: 3, hasAlpha: false,
                                    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Missing or invalid square icon artwork") }
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context
context.imageInterpolation = .high
artwork.draw(in: NSRect(x: 0, y: 0, width: 1024, height: 1024), from: .zero, operation: .copy, fraction: 1)
NSGraphicsContext.restoreGraphicsState()
guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Icon preparation failed") }
try png.write(to: URL(fileURLWithPath: destination), options: .atomic)
print("Prepared opaque 1024x1024 app icon from image-generated artwork")
