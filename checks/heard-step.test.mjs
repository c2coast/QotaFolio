// What the sign-in's view has said of a failure reaches the two presses that ask it. The batteries clear a failed sign-in in
// the panel only once he has heard it (app/views/signin/place/PanelLeaving.swift). When he opens the panel while a failure
// that he has not heard waits on Settings, Settings comes forward (app/views/signin/place/SignInMoves.swift). The view knows
// what was said, and the panel's controller answers both presses. The step goes from the one to the other through two
// objects of one type, HeardStep: the controller's own for the panel, and the presenter's for Settings' sheet.
//
// The Swift tests hold what each end does with it. No test draws the view, because a view at a failed step speaks through
// the person's VoiceOver, and none makes the controller or the presenter, which own windows. With a wire cut every one of
// them passes, and the batteries clear no failure ever again, or Settings comes forward at each opening. So this rule reads
// the wires where they are laid. tools/signin-places shows them at work, and no landing runs that by itself.
import { wiring } from "./wiring.mjs";

const VIEW = "app/views/signin/steps/AddFlowView.swift";
const ROOT = "Sources/QotaFolioKit/Panel/PanelEnvironment.swift";
const PRESENTER = "Sources/QotaFolioKit/Settings/SettingsWindowPresenter.swift";
const CONTROLLER = "Sources/QotaFolioKit/Panel/MenuBarPanelController.swift";

wiring({
  name: "the panel knows which failure he has heard",
  rule: "checks/heard-step.test.mjs",
  where: "the step he has heard goes from the sign-in's view to the panel's controller",
  parts: [
    {
      path: VIEW,
      within: "struct AddFlowView: View",
      needs: "@Environment(\\.heardStep) private var heardStep",
      fix: "Take the object that the panel hands over, or there is nowhere to write the step.",
    },
    {
      path: VIEW,
      within: "private func announceArrivalIfNeeded()",
      needs: "heardStep?.step = spoken.heard guard let arrival",
      fix: "Write it each time the view has asked what to say, before it returns with nothing to say, or the batteries clear no failure, or one he has not heard.",
    },
    {
      path: VIEW,
      within: "var body: some View",
      needs: ".onChange(of: hasKeyboard) { _, _ in announceArrivalIfNeeded() }",
      fix: "Ask again when the keyboard comes, because a failure waits for it, and is neither said nor heard without this.",
    },
    {
      path: ROOT,
      within: "public var body: some View",
      needs: ".environment(\\.heardStep, heardStep)",
      fix: "Hand the controller's object to the views in the panel.",
    },
    {
      path: CONTROLLER,
      within: "private func makeHostingController() -> NSHostingController<PanelRoot<Content>>",
      needs: "heardStep: heardStep",
      fix: "Hand PanelRoot the object that this controller reads.",
    },
    {
      path: CONTROLLER,
      within: "public func hide(reason: PanelDismissReason)",
      needs: "heard: heardStep.step",
      fix: "Ask the object at the press, and hand PanelLeaving what it says.",
    },
    {
      path: PRESENTER,
      within: "private func makeController() -> NSWindowController",
      needs: ".environment(\\.heardStep, heardStep)",
      fix: "Hand the presenter's object to Settings' views, whose sheet inherits it, or Settings comes forward each time he opens the panel.",
    },
    {
      path: CONTROLLER,
      within: "private func heOpens(from button: NSStatusBarButton, anchoredToTheButton: Bool)",
      needs: "heardOnSettings: settingsAddFlowSurface?.heardStep.step",
      fix: "Ask Settings' object, and hand SignInMoves what it says.",
    },
    ...[
      ["public func show(relativeTo button: NSStatusBarButton)", "heOpens(from: button, anchoredToTheButton: true)"],
      ["public func showUnanchored(from button: NSStatusBarButton)", "heOpens(from: button, anchoredToTheButton: false)"],
    ].map(([within, needs]) => ({
      path: CONTROLLER,
      within,
      needs,
      fix: "He opens the panel here, so ask first whether a failure that he has not heard waits on Settings.",
    })),
  ],
});
