import SwiftUI

enum ReducerColors {
    static let canvas = Color(hex: 0x151517)
    static let surface = Color(hex: 0x202024)
    static let raised = Color(hex: 0x29292e)
    static let line = Color(hex: 0x39393f)
    static let ink = Color(hex: 0xf4f3f5)
    static let muted = Color(hex: 0xb3b1ba)
    static let red = Color(hex: 0xff7d83)
    static let orange = Color(hex: 0xffad6c)
    static let green = Color(hex: 0x7cdda1)

    static func medicine(isMotrin: Bool) -> Color {
        isMotrin ? orange : red
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 255) / 255,
            green: Double((hex >> 8) & 255) / 255,
            blue: Double(hex & 255) / 255
        )
    }
}
