import SwiftUI

enum Theme {
    static let night = Alpine.ink
    static let accent = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Alpine.lime) : UIColor(Alpine.pine) })
    static let snow = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Alpine.ink) : UIColor(red: 0.94, green: 0.96, blue: 0.93, alpha: 1) })
    static let card = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(Alpine.pine) : .white })
}
extension UIColor {
    static let skiTrace = UIColor(red: 0.94, green: 0.31, blue: 0.07, alpha: 1)
}
extension View {
    func snowBackground() -> some View {
        scrollContentBackground(.hidden).background(Theme.snow.ignoresSafeArea())
    }
}
