// Renders SVG files to PNG with WebKit, so filters (the soft shadows) come out as in a
// browser. swift svg_to_png.swift <scale> file.svg...   (writes file.png beside each)
import AppKit
import WebKit

let scale = CGFloat(Double(CommandLine.arguments[1])!)
let files = Array(CommandLine.arguments.dropFirst(2))

/// The first `name="123"` attribute in the SVG.
func number(_ svg: String, _ name: String) -> Double {
    let start = svg.range(of: "\(name)=\"")!.upperBound
    let end = svg[start...].firstIndex(of: "\"")!
    return Double(svg[start..<end])!
}

final class Renderer: NSObject, WKNavigationDelegate {
    var queue: [String]
    let web: WKWebView
    init(_ files: [String]) {
        queue = files
        web = WKWebView(frame: .zero)
        super.init()
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
    }
    func next() {
        guard let file = queue.first else { exit(0) }
        let svg = try! String(contentsOfFile: file, encoding: .utf8)
        let w = number(svg, "width"), h = number(svg, "height")
        web.frame = NSRect(x: 0, y: 0, width: w, height: h)
        let html = "<html><body style='margin:0;background:transparent'>\(svg)</body></html>"
        web.loadHTMLString(html, baseURL: nil)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let file = queue.removeFirst()
        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: Double(webView.frame.width * scale))
        config.afterScreenUpdates = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            webView.takeSnapshot(with: config) { image, _ in
                guard let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
                let out = (file as NSString).deletingPathExtension + ".png"
                try! png.write(to: URL(fileURLWithPath: out))
                print(out)
                self.next()
            }
        }
    }
}

let app = NSApplication.shared
let r = Renderer(files)
r.next()
app.run()
