import SwiftUI

/// The sign-in's sheet on Settings' window, shown while its binding says so.
///
/// SwiftUI orders a sheet onto the screen by itself, so there is no call of AppKit's to hand to `tools/signin-places`. The
/// tool sets `signInSheet` in the environment, through `SettingsMac`, and is then told each change of the binding, and no
/// sheet is attached to the window.
struct SignInSheet: ViewModifier {
    let isPresented: Binding<Bool>
    let addFlow: any AddFlowPresenting
    @Environment(\.signInSheet) private var instead

    func body(content: Content) -> some View {
        if let instead {
            content.onChange(of: isPresented.wrappedValue, initial: true) { was, now in
                if was || now { instead.changes(isPresented) }
            }
        } else {
            content.sheet(isPresented: isPresented) {
                SettingsAddFlowSheet(addFlow: addFlow)
            }
        }
    }
}

extension EnvironmentValues {
    /// What is told the sheet's binding each time that what it says has changed, and at the start when the sheet is asked
    /// for at once, in place of SwiftUI. None in the app.
    @Entry var signInSheet: Instead<Binding<Bool>>?
}
