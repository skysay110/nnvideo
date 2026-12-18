import UIKit

enum Theme {
    static let bg = UIColor(red: 0.047, green: 0.047, blue: 0.067, alpha: 1)
    static let card = UIColor(red: 0.090, green: 0.090, blue: 0.121, alpha: 1)
    static let line = UIColor(red: 0.149, green: 0.149, blue: 0.184, alpha: 1)
    static let txt = UIColor(red: 0.949, green: 0.949, blue: 0.960, alpha: 1)
    static let dim = UIColor(red: 0.545, green: 0.545, blue: 0.600, alpha: 1)
    static let accent = UIColor(red: 1.0, green: 0.231, blue: 0.360, alpha: 1)
    static let gold = UIColor(red: 1.0, green: 0.706, blue: 0.0, alpha: 1)
    static let body = UIColor(white: 0.760, alpha: 1)

    static func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
        return UIFont.systemFont(ofSize: size, weight: weight)
    }
}
