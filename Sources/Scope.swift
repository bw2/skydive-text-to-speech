import Foundation

/// Source gates run before any pixels or text values are requested.
enum Scope {
    static let bundle = "com.openai.sky.dive"
    static let minimumOCRWidth = 48
    static let minimumOCRHeight = 20

    static func window(owner: String?, visible: Bool, layer: Int, title: @autoclosure () -> String?, size: CGSize) -> Bool {
        owner == bundle && visible && layer >= 0 && (layer > 0 || title()?.isEmpty != false) &&
            size.width >= CGFloat(minimumOCRWidth) && size.height >= CGFloat(minimumOCRHeight)
    }
}
