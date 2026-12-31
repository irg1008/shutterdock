import SwiftUI

extension View {
    /// Asks for a name. Only the button that goes on is orange, so that it can't be taken for Cancel.
    func nameAlert(
        _ title: LocalizedStringKey, isPresented: Binding<Bool>, name: Binding<String>, button: LocalizedStringKey,
        cancel: @escaping () -> Void = {}, action: @escaping () -> Void
    ) -> some View {
        // Behind the view, since the tint is that of the whole alert, and the view keeps its own.
        background {
            Color.clear
                .alert(title, isPresented: isPresented) {
                    TextField("Name", text: name)
                    Button("Cancel", role: .cancel, action: cancel)
                    Button(button, action: action).keyboardShortcut(.defaultAction)
                }
                .tint(.primary)
        }
    }
}
