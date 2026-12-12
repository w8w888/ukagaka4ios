import SwiftUI
import UIKit
import Translation

/// Copy, Translate and Share for something a ghost said, on a long press: in the Conversation Log and on the stage's
/// balloons. Translate shows Apple's translation over the screen (any language, without changing the ghost's
/// translation); Share hands the words to another app (DeepL, Notes, …).
struct LineActions: ViewModifier {
    let text: String
    @State private var translating = false

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if !text.isEmpty {
                    Button { UIPasteboard.general.string = text } label: { Label("Copy", systemImage: "doc.on.doc") }
                    Button { translating = true } label: { Label("Translate", systemImage: "translate") }
                    ShareLink(item: text) { Label("Share…", systemImage: "square.and.arrow.up") }
                }
            }
            .translationPresentation(isPresented: $translating, text: text)
    }
}

extension View {
    /// Copy, Translate and Share for `text` on a long press (`LineActions`)
    func lineActions(_ text: String) -> some View { modifier(LineActions(text: text)) }
}
