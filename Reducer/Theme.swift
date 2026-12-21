import SwiftUI

typealias Theme = ReducerColors

extension Medicine {
    var timerColor: Color { Theme.medicine(isMotrin: self == .ibuprofen) }
}

extension EarTemperatureBand {
    var color: Color {
        switch self {
        case .normal: Theme.green
        case .elevated: Color(hex: 0xf7c26d)
        case .high: Color(hex: 0xff697c)
        }
    }
}

extension View {
    func tile(radius: CGFloat = 25) -> some View {
        background(Theme.surface, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.line))
    }

    func feverListRow(top: CGFloat = 0, bottom: CGFloat = 21) -> some View {
        frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
            .listRowInsets(EdgeInsets(top: top, leading: 20, bottom: bottom, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    func storeErrors(_ store: FeverStore, enabled: Bool = true) -> some View {
        alert("Couldn’t save", isPresented: Binding(
            get: { enabled && store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK") { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
    }
}

struct SectionLabel: View {
    var title: String
    var color = Theme.muted

    var body: some View {
        Text(title)
            .font(.system(.caption, design: .monospaced, weight: .semibold))
            .tracking(1.4)
            .foregroundStyle(color)
    }
}
