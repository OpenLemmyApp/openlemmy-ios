// Turns a line of text into an SVG path with Inter, so the logo does not depend on
// the font being installed.
// swift text_to_path.swift <font.ttf> <weight> <size> <tracking> <text>
// Prints JSON: {"d": path, "width": advance, "ascent": capHeight-ish, "descent": ...}
import CoreText
import Foundation

let args = CommandLine.arguments
let url = URL(fileURLWithPath: args[1]) as CFURL
let weight = Double(args[2])!, size = CGFloat(Double(args[3])!), tracking = CGFloat(Double(args[4])!)
let text = args[5]

let descs = CTFontManagerCreateFontDescriptorsFromURL(url) as! [CTFontDescriptor]
let wght = 0x77676874 // 'wght'
let opsz = 0x6F70737A // 'opsz'
let varied = CTFontDescriptorCreateCopyWithAttributes(descs[0], [
    kCTFontVariationAttribute: [wght: weight, opsz: 32]
] as CFDictionary)
let font = CTFontCreateWithFontDescriptor(varied, size, nil)

let attr = NSAttributedString(string: text, attributes: [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
    NSAttributedString.Key(kCTKernAttributeName as String): tracking,
])
let line = CTLineCreateWithAttributedString(attr)
let path = CGMutablePath()
var width: CGFloat = 0
for run in CTLineGetGlyphRuns(line) as! [CTRun] {
    let count = CTRunGetGlyphCount(run)
    var glyphs = [CGGlyph](repeating: 0, count: count)
    var positions = [CGPoint](repeating: .zero, count: count)
    CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
    CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
    for (g, p) in zip(glyphs, positions) {
        guard let gp = CTFontCreatePathForGlyph(font, g, nil) else { continue }
        // Flip y: SVG grows downward. Baseline at y = 0.
        let t = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: p.x, ty: 0)
        path.addPath(gp, transform: t)
    }
}
width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)) - tracking
let box = path.boundingBoxOfPath

var d = ""
func f(_ v: CGFloat) -> String { String(format: "%.2f", v) }
path.applyWithBlock { el in
    let p = el.pointee.points
    switch el.pointee.type {
    case .moveToPoint: d += "M\(f(p[0].x)) \(f(p[0].y))"
    case .addLineToPoint: d += "L\(f(p[0].x)) \(f(p[0].y))"
    case .addQuadCurveToPoint: d += "Q\(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y))"
    case .addCurveToPoint: d += "C\(f(p[0].x)) \(f(p[0].y)) \(f(p[1].x)) \(f(p[1].y)) \(f(p[2].x)) \(f(p[2].y))"
    case .closeSubpath: d += "Z"
    @unknown default: break
    }
}
let out: [String: Any] = ["d": d, "width": Double(width), "minX": Double(box.minX), "maxX": Double(box.maxX),
                          "top": Double(box.minY), "bottom": Double(box.maxY)]
print(String(data: try! JSONSerialization.data(withJSONObject: out), encoding: .utf8)!)
