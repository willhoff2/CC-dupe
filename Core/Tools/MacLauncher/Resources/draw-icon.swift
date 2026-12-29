// Draws the launcher's icon, which uses none of the games' artwork.
//     swift draw-icon.swift <output.iconset>
import AppKit

let iconset = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func draw(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                  bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let side = CGFloat(pixels)
    let tile = NSRect(x: side * 0.1, y: side * 0.1, width: side * 0.8, height: side * 0.8)
    let shape = NSBezierPath(roundedRect: tile, xRadius: side * 0.18, yRadius: side * 0.18)
    NSGradient(starting: NSColor(red: 0.36, green: 0.42, blue: 0.24, alpha: 1),
               ending: NSColor(red: 0.15, green: 0.19, blue: 0.11, alpha: 1))!
        .draw(in: shape, angle: -90)
    NSColor(red: 0.93, green: 0.80, blue: 0.42, alpha: 1).setStroke()
    for offset in [0.30, 0.43, 0.56] {
        let chevron = NSBezierPath()
        chevron.move(to: NSPoint(x: side * 0.28, y: side * offset))
        chevron.line(to: NSPoint(x: side * 0.50, y: side * (offset + 0.16)))
        chevron.line(to: NSPoint(x: side * 0.72, y: side * offset))
        chevron.lineWidth = side * 0.065
        chevron.stroke()
    }
    return bitmap.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    try draw(pixels: points).write(to: iconset.appending(path: "icon_\(points)x\(points).png"))
    try draw(pixels: points * 2)
        .write(to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
}
