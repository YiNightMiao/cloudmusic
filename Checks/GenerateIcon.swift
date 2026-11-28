import AppKit
import UniformTypeIdentifiers
import ImageIO

let destination = CommandLine.arguments[1]
let size = 1024
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    CGColor(red: 0.98, green: 0.28, blue: 0.37, alpha: 1),
    CGColor(red: 0.86, green: 0.08, blue: 0.27, alpha: 1)
] as CFArray, locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 150, y: 1024), end: CGPoint(x: 900, y: 0), options: [])
context.setFillColor(CGColor(gray: 1, alpha: 1))
let heights: [CGFloat] = [170, 320, 460, 320, 170]
for (index, height) in heights.enumerated() {
    let rect = CGRect(x: 258 + CGFloat(index) * 108, y: (1024 - height) / 2, width: 76, height: height)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: 38, cornerHeight: 38, transform: nil))
    context.fillPath()
}
let image = context.makeImage()!
let output = CGImageDestinationCreateWithURL(URL(fileURLWithPath: destination) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(output, image, nil)
assert(CGImageDestinationFinalize(output))
