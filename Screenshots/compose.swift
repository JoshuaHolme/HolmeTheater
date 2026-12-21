// Makes captioned App Store screenshots: a gradient in the app icon's blue, a headline, and the screenshot below it with
// rounded corners and a soft shadow.
//
// Run from this folder:  swift compose.swift
// It reads the raw captures in iPhone/, iPad/ and AppleTV/ and writes the results to AppStore/ at the same pixel sizes.

import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// The app icon's fill (AppIcon.icon: sRGB 0, 0.329, 0.575, i.e. #005493), with a lighter and a darker take on it for
/// the gradient, as the icon's automatic gradient does.
let brand = (r: 0.0, g: 0.3285, b: 0.5749)
let gradientTop = CGColor(srgbRed: 0.10, green: 0.45, blue: 0.72, alpha: 1)
let gradientBottom = CGColor(srgbRed: brand.r * 0.55, green: brand.g * 0.55, blue: brand.b * 0.55, alpha: 1)

/// How each device's screenshots are laid out, in pixels of the output.
struct Layout {
    let folder: String
    /// Headline size, the top of its text block, and how wide it may run, as a fraction of the canvas width.
    let fontSize: CGFloat
    let headlineTop: CGFloat
    let headlineWidth: CGFloat
    /// The screenshot's width as a fraction of the canvas width, where its top sits, and its corner radius.
    let shotScale: CGFloat
    let shotTop: CGFloat
    let cornerRadius: CGFloat
}

let layouts: [String: Layout] = [
    "iPhone": Layout(folder: "iPhone", fontSize: 112, headlineTop: 150, headlineWidth: 0.86,
                     shotScale: 0.80, shotTop: 640, cornerRadius: 120),
    "iPad": Layout(folder: "iPad", fontSize: 124, headlineTop: 130, headlineWidth: 0.84,
                   shotScale: 0.80, shotTop: 560, cornerRadius: 56),
    "AppleTV": Layout(folder: "AppleTV", fontSize: 128, headlineTop: 90, headlineWidth: 0.9,
                      shotScale: 0.80, shotTop: 330, cornerRadius: 36)
]

/// Which captures to use, in App Store order, and each one's headline. `\n` sets where a headline breaks on iPhone and
/// iPad; on Apple TV, which is wide enough, headlines stay on one line.
let plan: [(device: String, file: String, headline: String)] = [
    ("iPhone", "01-home.png", "Your Jellyfin library,\nbeautifully native"),
    ("iPhone", "03-show-detail.png", "Pick up right\nwhere you left off"),
    ("iPhone", "02-home-shelves.png", "Home, arranged\nyour way"),
    ("iPhone", "04-movie-detail.png", "Free. Open source.\nNo subscriptions."),
    ("iPhone", "07-search-genres.png", "Find anything\nin seconds"),
    ("iPhone", "06-episodes.png", "Every episode,\nat a glance"),
    ("iPhone", "05-library.png", "Your whole collection,\nin one place"),

    ("iPad", "01-home.png", "Your Jellyfin library,\nbeautifully native"),
    ("iPad", "04-movie-detail.png", "Free. Open source.\nNo subscriptions."),
    ("iPad", "03-show-detail.png", "Pick up right\nwhere you left off"),
    ("iPad", "05-episodes.png", "Every episode,\nat a glance"),
    ("iPad", "02-home-shelves.png", "Home, arranged\nyour way"),

    ("AppleTV", "01-home.png", "Your Jellyfin library, on the big screen"),
    ("AppleTV", "05-movie-detail.png", "Free. Open source.\nNo subscriptions."),
    ("AppleTV", "04-show-episodes.png", "Every episode,\nat a glance"),
    ("AppleTV", "03-show-detail.png", "Pick up right\nwhere you left off"),
    ("AppleTV", "06-library.png", "Your whole collection,\nin one place")
]

func loadImage(_ url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

func compose(_ shot: CGImage, headline: String, layout: Layout) -> CGImage? {
    let width = shot.width, height = shot.height
    let w = CGFloat(width), h = CGFloat(height)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // No alpha channel: App Store Connect rejects screenshots with transparency.
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }

    // Background: lighter at the top, like the icon. CoreGraphics' origin is bottom-left.
    if let gradient = CGGradient(colorsSpace: space, colors: [gradientTop, gradientBottom] as CFArray, locations: [0, 1]) {
        context.drawLinearGradient(gradient, start: CGPoint(x: w / 2, y: h), end: CGPoint(x: w / 2, y: 0), options: [])
    }

    // The screenshot, scaled and centered, with rounded corners and a shadow. It may run off the bottom edge.
    let shotWidth = w * layout.shotScale, shotHeight = h * layout.shotScale
    let shotRect = CGRect(x: (w - shotWidth) / 2, y: h - layout.shotTop - shotHeight, width: shotWidth, height: shotHeight)
    let path = CGPath(roundedRect: shotRect, cornerWidth: layout.cornerRadius, cornerHeight: layout.cornerRadius, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -w * 0.01), blur: w * 0.04, color: CGColor(gray: 0, alpha: 0.45))
    context.addPath(path)
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(path)
    context.clip()
    context.interpolationQuality = .high
    context.draw(shot, in: shotRect)
    context.restoreGState()

    // The headline, centered and wrapped, in white.
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    paragraph.lineBreakMode = .byWordWrapping
    paragraph.lineHeightMultiple = 0.95
    let text = NSAttributedString(string: headline, attributes: [
        .font: NSFont.systemFont(ofSize: layout.fontSize, weight: .bold),
        .foregroundColor: NSColor.white,
        .paragraphStyle: paragraph
    ])
    let textWidth = w * layout.headlineWidth
    let available = layout.shotTop - layout.headlineTop - layout.fontSize * 0.4
    let measured = text.boundingRect(with: CGSize(width: textWidth, height: .greatestFiniteMagnitude),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading])
    // Centered in the space above the screenshot.
    let textTop = layout.headlineTop + max(0, (available - measured.height) / 2)
    let textRect = CGRect(x: (w - textWidth) / 2, y: h - textTop - measured.height, width: textWidth, height: measured.height)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    text.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    NSGraphicsContext.restoreGraphicsState()

    return context.makeImage()
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
var counters: [String: Int] = [:]
for entry in plan {
    guard let layout = layouts[entry.device] else { continue }
    let input = root.appending(path: layout.folder).appending(path: entry.file)
    let headline = entry.device == "AppleTV" ? entry.headline.replacingOccurrences(of: "\n", with: " ") : entry.headline
    guard let shot = loadImage(input), let result = compose(shot, headline: headline, layout: layout) else {
        print("skipped", entry.device, entry.file)
        continue
    }
    let index = (counters[entry.device] ?? 0) + 1
    counters[entry.device] = index
    let outputDir = root.appending(path: "AppStore").appending(path: layout.folder)
    try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
    let name = String(format: "%02d-", index) + entry.file.split(separator: "-").dropFirst().joined(separator: "-")
    guard let destination = CGImageDestinationCreateWithURL(outputDir.appending(path: name) as CFURL,
                                                            UTType.png.identifier as CFString, 1, nil) else { continue }
    CGImageDestinationAddImage(destination, result, nil)
    CGImageDestinationFinalize(destination)
    print("wrote", "AppStore/\(layout.folder)/\(name)", "\(result.width)x\(result.height)")
}
