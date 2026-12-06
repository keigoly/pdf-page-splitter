import CoreGraphics
import CoreText
import Foundation

/// 試験用の PDF を作る (自己テストとテストで使う)。ページごとに大きさと本文が違う。
public enum SamplePdf {
    /// i ページ目 (1 始まり) の大きさ。
    public static func size(ofPage i: Int) -> CGSize { CGSize(width: 200 + 10 * (i % 50), height: 300 + i % 7) }

    /// i ページ目の本文。
    public static func text(ofPage i: Int) -> String { String(format: "PAGE %d MARK-%04d", i, i) }

    /// pages ページの PDF を作る。userPassword を渡すと、開くのにパスワードが要る PDF になる。
    @discardableResult
    public static func make(at url: URL, pages: Int, userPassword: String? = nil, ownerPassword: String? = nil) -> Bool {
        var info: [CFString: Any] = [:]
        if let userPassword { info[kCGPDFContextUserPassword] = userPassword }
        if let ownerPassword { info[kCGPDFContextOwnerPassword] = ownerPassword }
        var box = CGRect(origin: .zero, size: size(ofPage: 1))
        guard let context = CGContext(url as CFURL, mediaBox: &box, info as CFDictionary) else { return false }
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        for i in 1...max(1, pages) {
            var pageBox = CGRect(origin: .zero, size: size(ofPage: i))
            let boxData = Data(bytes: &pageBox, count: MemoryLayout<CGRect>.size)
            context.beginPDFPage([kCGPDFContextMediaBox: boxData] as CFDictionary)
            context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
            context.fill(CGRect(x: 20, y: 20, width: 20 + CGFloat(i % 40), height: 30))
            let line = CTLineCreateWithAttributedString(
                NSAttributedString(string: text(ofPage: i), attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                ]))
            context.textPosition = CGPoint(x: 20, y: pageBox.height - 60)
            CTLineDraw(line, context)
            context.endPDFPage()
        }
        context.closePDF()
        return true
    }
}
