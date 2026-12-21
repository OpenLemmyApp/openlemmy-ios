// Renders SVG files to vector PDF with WebKit (writes file.pdf beside each), keeping the
// background transparent. swift svg_to_pdf.swift file.svg...
import AppKit
import WebKit

let files = Array(CommandLine.arguments.dropFirst())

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
        let html = "<html><body style='margin:0;background:transparent;overflow:hidden'>\(svg)</body></html>"
        web.loadHTMLString(html, baseURL: nil)
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let file = queue.removeFirst()
        let config = WKPDFConfiguration()
        config.rect = webView.bounds
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            webView.createPDF(configuration: config) { result in
                guard case let .success(data) = result else { exit(1) }
                let out = (file as NSString).deletingPathExtension + ".pdf"
                try! data.write(to: URL(fileURLWithPath: out))
                self.next()
            }
        }
    }
}

let app = NSApplication.shared
let r = Renderer(files)
r.next()
app.run()
