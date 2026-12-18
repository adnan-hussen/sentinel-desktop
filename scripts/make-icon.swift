import AppKit
let path = CommandLine.arguments[1]
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
NSColor(calibratedRed: 0.09, green: 0.43, blue: 0.35, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 16, y: 16, width: 992, height: 992), xRadius: 220, yRadius: 220).fill()
let shield = NSBezierPath()
shield.move(to: NSPoint(x: 512, y: 804))
shield.line(to: NSPoint(x: 769, y: 703))
shield.line(to: NSPoint(x: 747, y: 447))
shield.curve(to: NSPoint(x: 512, y: 218), controlPoint1: NSPoint(x: 727, y: 340), controlPoint2: NSPoint(x: 624, y: 256))
shield.curve(to: NSPoint(x: 277, y: 447), controlPoint1: NSPoint(x: 400, y: 256), controlPoint2: NSPoint(x: 297, y: 340))
shield.line(to: NSPoint(x: 255, y: 703)); shield.close()
NSColor(calibratedRed: 0.89, green: 0.96, blue: 0.92, alpha: 1).setFill(); shield.fill()
let check = NSBezierPath(); check.move(to: NSPoint(x: 375, y: 519)); check.line(to: NSPoint(x: 472, y: 426)); check.line(to: NSPoint(x: 654, y: 621))
check.lineWidth = 45; check.lineCapStyle = .round; check.lineJoinStyle = .round
NSColor(calibratedRed: 0.09, green: 0.43, blue: 0.35, alpha: 1).setStroke(); check.stroke()
image.unlockFocus()
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
let png = bitmap.representation(using: .png, properties: [:])!
var icns = Data("icns".utf8)
var length = UInt32(8 + 8 + png.count).bigEndian
icns.append(Data(bytes: &length, count: 4)); icns.append(Data("ic10".utf8))
var entryLength = UInt32(8 + png.count).bigEndian
icns.append(Data(bytes: &entryLength, count: 4)); icns.append(png)
try icns.write(to: URL(fileURLWithPath: path))
