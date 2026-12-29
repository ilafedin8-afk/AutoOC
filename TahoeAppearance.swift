import SwiftUI
import AppKit
struct TahoeGlassHeader: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.padding(10).glassEffect(.regular, in: .rect(cornerRadius: 16))
        } else {
            content.padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius:16))
        }
    }
}
