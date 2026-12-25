import SwiftUI

/// The phone app's colours (remote/app/switch.css, the dark look), for the app, its widgets and the Share Sheet.
enum Ink {
    static let text = Color(red: 0.933, green: 0.945, blue: 0.925)
    static let muted = Color(red: 0.612, green: 0.659, blue: 0.667)
    static let accent = Color(red: 0.718, green: 0.843, blue: 0.761)
    static let onAccent = Color(red: 0.07, green: 0.12, blue: 0.09)
    static let warn = Color(red: 0.918, green: 0.718, blue: 0.396)
    static let glass = Color(hue: 0.555, saturation: 0.12, brightness: 0.14).opacity(0.86)
}
