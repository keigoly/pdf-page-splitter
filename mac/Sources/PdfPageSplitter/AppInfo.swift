import AppKit
import Foundation

/// アプリの名前・版・配布元・ライセンス。
enum AppInfo {
    static let name = "PDF ページ分割"
    static let home = "https://github.com/keigoly/pdf-page-splitter"

    /// 版。アプリの包み (Info.plist) から読む。包みの外で動かしたとき (開発中) は "dev"。
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev"
    }

    /// ライセンスの文面 (アプリの包みに入れた LICENSE)。
    static var license: String {
        guard let url = Bundle.main.url(forResource: "LICENSE", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "MIT License\nCopyright (c) 2026 keigoly\n\n" + home
        }
        return text
    }
}
