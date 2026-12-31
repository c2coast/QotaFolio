import SwiftUI

public typealias OpenSettings = @MainActor () -> Void
/// Quits QotaFolio. The app hands in its own, `requestApplicationTermination`, because the framework quits nothing.
public typealias QuitApp = @MainActor () -> Void

private struct OpenQotaFolioSettingsKey: EnvironmentKey {
    static let defaultValue: OpenSettings = {}
}

private struct QuitQotaFolioKey: EnvironmentKey {
    static let defaultValue: QuitApp = {}
}

public extension EnvironmentValues {
    var openQotaFolioSettings: OpenSettings {
        get { self[OpenQotaFolioSettingsKey.self] }
        set { self[OpenQotaFolioSettingsKey.self] = newValue }
    }

    var quitQotaFolio: QuitApp {
        get { self[QuitQotaFolioKey.self] }
        set { self[QuitQotaFolioKey.self] = newValue }
    }
}

public struct PanelRoot<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    private let catalog: any AccountCataloging
    private let store: any AccountsStoring
    private let addFlow: any AddFlowPresenting
    private let accountPrompt: AccountPromptState
    private let heardStep: HeardStep?
    private let cardDensity: CardDensityChoice
    private let ceiling: SlabCeiling
    private let openSettingsAction: OpenSettings
    private let quitAction: QuitApp
    /// Where the pointer is, which the list asks.
    private let pointer: @MainActor () -> CGPoint
    /// The flow's other surface, looked up on every render rather than captured once.
    ///
    /// A closure, because this root is a struct built before the composition root has a Settings
    /// window to hand it, and because the answer has to be read inside `body` for SwiftUI to
    /// observe it. The default is the honest answer for a build with no Settings window.
    private let settingsAddFlowSurface: @MainActor () -> (any SettingsAddFlowPresenting)?
    private let content: @MainActor (
        any AccountCataloging,
        any AccountsStoring,
        any AddFlowPresenting
    ) -> Content

    public init(
        catalog: any AccountCataloging,
        store: any AccountsStoring,
        addFlow: any AddFlowPresenting,
        accountPrompt: AccountPromptState,
        heardStep: HeardStep? = nil,
        cardDensity: CardDensityChoice,
        ceiling: SlabCeiling,
        openSettings: @escaping OpenSettings,
        quit: @escaping QuitApp,
        pointer: @escaping @MainActor () -> CGPoint,
        settingsAddFlowSurface: @escaping @MainActor () -> (any SettingsAddFlowPresenting)? = { nil },
        @ViewBuilder content: @escaping @MainActor (
            any AccountCataloging,
            any AccountsStoring,
            any AddFlowPresenting
        ) -> Content
    ) {
        self.catalog = catalog
        self.store = store
        self.addFlow = addFlow
        self.accountPrompt = accountPrompt
        self.heardStep = heardStep
        self.cardDensity = cardDensity
        self.ceiling = ceiling
        self.openSettingsAction = openSettings
        self.quitAction = quit
        self.pointer = pointer
        self.settingsAddFlowSurface = settingsAddFlowSurface
        self.content = content
    }

    public var body: some View {
        // One slab of Liquid Glass is the panel, and the cards are plates lying on it. No
        // second material anywhere inside it: a material in here takes its own blurred copy of
        // the desktop without seeing this glass, and the wallpaper then shows through twice.
        // Reduce Transparency makes the glass opaque by itself and Increase Contrast borders
        // it, so the root draws no fallback of its own; the plates answer for themselves.
        content(catalog, store, addFlow)
            .frame(width: PanelLayout.width)
            // No higher than the window was made for, whatever is shown. What scrolls gives way first. Where the content is still
            // too high, its end stays, which is where the footer and a question's buttons are, and its top is cut.
            .frame(maxHeight: ceiling.height, alignment: .bottom)
            .fixedSize(horizontal: false, vertical: true)
            .coordinateSpace(.panelSlab)
            // The panel is the surface that outlives its window: this hosting controller is
            // built once and never torn down, so its subtree keeps rendering after `orderOut`.
            // That is why the panel has to answer, and the store's own visibility flag is the
            // answer.
            .environment(\.surfaceIsOnScreen, store.isPanelVisible)
            // Read here, inside `body`, so the panel is drawn again when Settings takes the sign-in or gives it back.
            .environment(\.signInPlace, .having(addFlow, beside: settingsAddFlowSurface()))
            .environment(\.heardStep, heardStep)
            .environment(\.openQotaFolioSettings, openSettingsAction)
            .environment(\.quitQotaFolio, quitAction)
            .environment(\.pointerOnScreen, pointer)
            // The panel's own prompt, handed to the whole subtree from the object that owns the
            // panel's lifetime. Nothing below has to carry it, and nothing below outlives it.
            .environment(accountPrompt)
            // How tall the cards are: the list lays them out by it, and the footer's menu sets it.
            .environment(cardDensity)
            // How high the slab may be: the list shows an opened card within it.
            .environment(ceiling)
            // Everything the panel draws is cut to the slab's outline, so a card scrolled to
            // the top edge is cut by the glass's curve rather than poking a square corner out
            // past it. The clip is on the content, not on the window's layer: the material
            // needs to reach past the shape it draws, and a mask on the layer takes that away.
            .clipShape(RoundedRectangle(cornerRadius: PanelLayout.cornerRadius, style: .continuous))
            // The slab, tinted to the panel's own neutral. Untinted, Regular glass passes far
            // more of the desktop than the glass Apple's own panels are cut from, so a
            // wallpaper's colour arrives inside the panel and the numbers sit on a picture
            // instead of a surface. A neutral tint is the public control for that: it keeps
            // every adaptive behaviour of the material, and spends them on a surface.
            .glassEffect(.regular.tint(PanelSlab.tint(scheme)), in: .rect(cornerRadius: PanelLayout.cornerRadius, style: .continuous))
            // No shadow is drawn here. The material carries one — glass in a panel is given the
            // window server's shadow for a window of this kind at twice the blur — and it is the
            // shadow Apple adapts: it deepens over text, lightens over a light background, and
            // answers Reduce Transparency and Increase Contrast without being asked. A second
            // one drawn on top of it nearly doubled the density at the slab's edge.
            //
            // The room the material's shadow falls into. The slab keeps its own width; the
            // window is wider by this on each side, so the slab lands where it always did. The
            // room below the slab is whatever the window has left, which is never less than
            // `shadowRoom.bottom` — see `layoutPanel`.
            .padding(.horizontal, PanelLayout.shadowRoom.side)
            .padding(.top, PanelLayout.shadowRoom.top)
            // Pinned to the top of the window, which is taller than the glass whenever the
            // fleet does not fill the panel: the slab sits where it belongs, under the status
            // item, and clear air is below it. The unbounded maximum is load-bearing for that:
            // an `NSHostingController` publishes its content's maximum size as the window's
            // `contentMaxSize`, and a finite one here would clamp the window back down to the
            // content on the next layout pass, which would put the window back on the same
            // clock as the motion.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("QotaFolio")
            .accessibilityIdentifier(AXIdentifiers.panel)
    }
}
