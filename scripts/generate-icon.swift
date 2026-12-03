import AppKit

let destination = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
NSColor(calibratedRed: 0.965, green: 0.953, blue: 0.918, alpha: 1).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1024, height: 1024)).fill()
NSColor(calibratedRed: 0.17, green: 0.25, blue: 0.20, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 208, y: 190, width: 608, height: 644), xRadius: 108, yRadius: 108).fill()
NSColor(calibratedRed: 0.79, green: 0.84, blue: 0.67, alpha: 1).setStroke()
let page = NSBezierPath(); page.lineWidth = 24; page.lineCapStyle = .round
page.move(to: NSPoint(x: 326, y: 385)); page.line(to: NSPoint(x: 698, y: 385))
page.move(to: NSPoint(x: 326, y: 473)); page.line(to: NSPoint(x: 590, y: 473)); page.stroke()
NSColor(calibratedRed: 0.79, green: 0.84, blue: 0.67, alpha: 1).setFill()
let leaf = NSBezierPath(); leaf.move(to: NSPoint(x: 508, y: 585)); leaf.curve(to: NSPoint(x: 680, y: 745), controlPoint1: NSPoint(x: 477, y: 711), controlPoint2: NSPoint(x: 569, y: 763)); leaf.curve(to: NSPoint(x: 508, y: 585), controlPoint1: NSPoint(x: 700, y: 620), controlPoint2: NSPoint(x: 616, y: 553)); leaf.fill()
image.unlockFocus()
guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff), let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Icon generation failed") }
try png.write(to: URL(fileURLWithPath: destination))
print("Created \(destination)")
