// Prints an HTML export with WebKit, Safari's engine, with printing of backgrounds off, and checks that a color is there:
//   swift print-html.swift IN.html OUT.pdf x,y=#rrggbb…   (places as shares of the first page)
import AppKit
import PDFKit
import WebKit

@MainActor final class Printer: NSObject, WKNavigationDelegate {
    let view: WKWebView, window: NSWindow, out: URL, want: [String]
    init(_ out: URL, _ want: [String]) {
        let c = WKWebViewConfiguration()
        c.preferences.shouldPrintBackgrounds = false
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 794, height: 1123), configuration: c)
        window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        (self.out, self.want) = (out, want)
        super.init()
        view.navigationDelegate = self
    }
    func webView(_ v: WKWebView, didFinish n: WKNavigation!) {
        let info = NSPrintInfo()
        info.paperSize = NSSize(width: 595.28, height: 841.89)
        (info.topMargin, info.bottomMargin, info.leftMargin, info.rightMargin) = (0, 0, 0, 0)
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = out
        let op = v.printOperation(with: info)
        (op.showsPrintPanel, op.showsProgressPanel) = (false, false)
        op.view?.frame = NSRect(origin: .zero, size: info.paperSize)
        op.runModal(for: window, delegate: self, didRun: #selector(done(_:ok:context:)), contextInfo: nil)
    }
    @objc func done(_ op: NSPrintOperation, ok: Bool, context: UnsafeMutableRawPointer?) {
        guard let page = PDFDocument(url: out)?.page(at: 0) else { print("No PDF was printed"); exit(1) }
        let box = page.bounds(for: .mediaBox), w = 600, h = Int(600 * box.height / box.width)
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: Double(w) / box.width, y: Double(w) / box.width)
        page.draw(with: .mediaBox, to: ctx)
        let px = ctx.data!.assumingMemoryBound(to: UInt8.self)
        var bad = 0
        for w1 in want {
            let p = w1.split(separator: "="), at = p[0].split(separator: ",").map { Double($0)! }, i = (Int(at[1] * Double(h)) * w + Int(at[0] * Double(w))) * 4
            let hex = Int(p[1].dropFirst(), radix: 16)!, got = (0..<3).map { Int(px[i + $0]) }, ok = zip(got, [hex >> 16, hex >> 8 & 255, hex & 255]).allSatisfy { abs($0 - $1) < 14 }
            print(ok ? "ok" : "WRONG", w1, got)
            if !ok { bad += 1 }
        }
        print("printed \(PDFDocument(url: out)!.pageCount) pages with WebKit, backgrounds off")
        exit(bad == 0 ? 0 : 1)
    }
}
MainActor.assumeIsolated {
    let args = CommandLine.arguments
    NSApplication.shared.setActivationPolicy(.accessory)
    let printer = Printer(URL(fileURLWithPath: args[2]), Array(args.dropFirst(3)))
    let page = URL(fileURLWithPath: args[1])
    printer.view.loadFileURL(page, allowingReadAccessTo: page)
    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { print("Printing took too long"); exit(1) }
    NSApplication.shared.run()
}
