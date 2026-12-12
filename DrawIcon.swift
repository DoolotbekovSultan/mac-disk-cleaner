import AppKit

let size = 1024
guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
    fatalError("Cannot create icon canvas")
}

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
}

func rectangle(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: radius, yRadius: radius)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context

let tile = rectangle(88, 88, 848, 848, 196)
let indigo = color(0.09, 0.15, 0.30)
let blue = color(0.24, 0.38, 0.71)
NSGradient(starting: indigo, ending: blue)?.draw(in: tile, angle: 48)

let container = rectangle(238, 312, 548, 400, 76)
color(0.91, 0.96, 1).setFill()
container.fill()
color(0.72, 0.80, 0.94).setFill()
rectangle(238, 312, 548, 99, 49).fill()
color(0.25, 0.43, 0.79).setFill()
rectangle(304, 350, 72, 27, 13).fill()

let arc = NSBezierPath()
arc.appendArc(withCenter: NSPoint(x: 512, y: 543), radius: 104, startAngle: 35, endAngle: 320)
arc.lineWidth = 31
arc.lineCapStyle = .round
blue.setStroke()
arc.stroke()

let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 575, y: 452))
arrow.line(to: NSPoint(x: 601, y: 475))
arrow.line(to: NSPoint(x: 606, y: 441))
arrow.lineWidth = 26
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.stroke()

NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
