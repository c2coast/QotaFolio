// What the sign-in's view has said of a failure reaches the batteries. They clear a failed sign-in only once he has heard it
// (app/views/signin/place/PanelLeaving.swift). The view knows what was said, the panel's controller answers the batteries,
// and the step goes from the one to the other through the object that the controller owns, HeardStep.
//
// The Swift tests hold what each end does with it. No test draws the view, because a view at a failed step speaks through
// the person's VoiceOver, and none makes the controller, which owns the panel's window. With the wire cut every one of them
// passes, and the batteries clear no failure ever again. So this rule reads the wire where it is laid.
// tools/signin-places shows it at work, in its scenarios of the batteries, and no landing runs that by itself.
import { wiring } from "./wiring.mjs";

const VIEW = "app/views/signin/steps/AddFlowView.swift";
const ROOT = "Sources/QotaFolioKit/Panel/PanelEnvironment.swift";
const CONTROLLER = "Sources/QotaFolioKit/Panel/MenuBarPanelController.swift";

wiring({
  name: "the batteries know which failure he has heard",
  rule: "checks/heard-step.test.mjs",
  where: "the step he has heard goes from the sign-in's view to the batteries",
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
  ],
});
