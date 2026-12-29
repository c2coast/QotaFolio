import Graph
import Kit
import QotaFolioModel
import SwiftUI

/// One account, one card: the provider's mark, the person's name for the account, the plan, and
/// a row for each limit as Kit says it at the panel's moment, with its verdict, and Kit's sentence
/// when the newest asking brought no reading. Nothing on it directs. Behind a click the card grows
/// in place to show the account's week as the Ceiling graph with its two sentences, then its plan
/// and spend, with its chrome pinned.
///
/// The card speaks to VoiceOver as one informational sentence, Kit's `AccountNow.spoken`, and keeps
/// its controls — the actions menu and the state's own affordance — as their own elements beside it.
struct AccountCard: View {
    let account: AccountConfig
    /// What Kit says of the account at the present, built by the list.
    let now: AccountNow
    /// The words at the present, on the person's clock.
    let words: TimeWords
    let store: any AccountsStoring
    let addFlow: any AddFlowPresenting
    let isExpanded: Bool
    let isHovered: Bool
    let toggleExpanded: @MainActor () -> Void
    /// The actions menu, drawn by the list because the list owns reorder and the prompt.
    let actions: MoreActionsMenu
    /// The list's namespace for the card chrome, so the surface stays pinned while the card
    /// grows.
    let chrome: Namespace.ID
    /// The carry: how far the identity area has been dragged, in points, down positive. The
    /// list owns what that means — which card parts, where this one lands.
    let liftChanged: @MainActor (CGFloat) -> Void
    let liftEnded: @MainActor (CGFloat) -> Void

    @Environment(AccountPromptState.self) private var panelQuestions: AccountPromptState?
    @Environment(\.openQotaFolioSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            summary
            stateLine
            // Kit says no money of an account that was never read. That account has no plan and no week either,
            // so its card opens to nothing more.
            if isExpanded, let spend = now.spend {
                VStack(alignment: .leading, spacing: 12) {
                    if let week = now.reading?.week { OpenedWeek(week: week, words: words) }
                    PlanLine(plan: now.plan, spend: spend)
                }
                .padding(.top, 4)
                // A dissolve, in place. The opened part is laid out where it will rest and fades
                // in under the rows while the card grows over it; closing runs the same film
                // backwards. Nothing slides: a move would carry it up across the rows, and the
                // card would seem to lift its own contents.
                //
                // The dissolve carries its own curve only where the card's own motion has none:
                // under Reduce Motion the panel takes its new height in one frame, and this fade
                // is then the whole of the change a person is shown.
                .transition(reduceMotion ? .opacity.animation(PanelMotion.dissolve) : .opacity)
            }
        }
        .padding(PanelMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { surface }
        // The card's edge is the reveal. While the height animates, the opened part is shown only
        // where the tile already is — never over the neighbour below, never past the tile's own
        // bottom.
        .clipShape(RoundedRectangle(cornerRadius: PanelMetrics.cardRadius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: PanelMetrics.cardRadius, style: .continuous))
        .contentShape(.focusEffect, RoundedRectangle(cornerRadius: PanelMetrics.cardRadius, style: .continuous))
        // The whole card is the handle — header, rows, the padding around them — and it is
        // attached before the tap so that it takes precedence: five points of travel and the
        // card is being carried; a press that never travels that far is the tap, and opens the
        // card. The `…` sits in an overlay above this and stays a menu; the state line's
        // buttons keep their own presses.
        .gesture(liftGesture)
        .onTapGesture { toggleExpanded() }
        .overlay(alignment: .topTrailing) {
            actions
                .padding(.top, PanelMetrics.cardPadding + (PanelMetrics.headerHeight - PanelMetrics.hitTarget) / 2)
                .padding(.trailing, PanelMetrics.cardPadding - (PanelMetrics.hitTarget - PanelMetrics.glyphWell) / 2)
        }
        .accessibilityElement(children: .contain)
    }

    /// The plate the card is: frosted, on the panel's one slab of glass, lifting a step under
    /// the pointer. Hover moves nothing.
    @ViewBuilder private var surface: some View {
        PanelPlate(cornerRadius: PanelMetrics.cardRadius, isHovered: isHovered)
            .matchedGeometryEffect(id: "chrome/\(account.id.rawValue.uuidString)", in: chrome)
    }

    // MARK: The summary: what the card says, in one element

    /// The header and the rows, spoken as one sentence. The actions menu floats beside the
    /// header as its own element, and the state's affordance sits under the rows as another.
    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let reading = now.reading {
                // Why nothing newer came stands with "As of", above the numbers it speaks of. Under
                // the last row it would read as that one limit's verdict.
                if now.step == nil, !now.sentences.isEmpty {
                    stateText
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                LimitRows(rows: reading.rows)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(now.label)
        .accessibilityValue(now.spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(
            isExpanded
                ? "Closes the account's history. The actions menu can move it up or down."
                : "Opens the account's history. The actions menu can move it up or down."
        )
        .accessibilityAction { toggleExpanded() }
        .accessibilityIdentifier(AXIdentifiers.accountSummary(account.id))
    }

    /// Mark, name, plan — and at the trailing edge the one thing a resting card says about
    /// its state: a spent account's return time, or the instant its last-known numbers were
    /// true at. Room is left for the `…` that floats beside it.
    ///
    /// The header is part of the face the card is carried by (`summary`).
    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                ProviderMark(provider: account.provider)
                    .frame(width: PanelMetrics.markSize, height: PanelMetrics.markSize)
                    .opacity(now.reading?.usedUp == nil ? 1 : 0.7)
                VStack(alignment: .leading, spacing: 1) {
                    Text(account.name)
                        .font(Tokens.Typography.title.font)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                    if let plan = now.plan {
                        Text(plan)
                            .font(Tokens.Typography.caption.font)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if let note = now.note {
                    Text(note)
                        .font(Tokens.Typography.note.font)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .contentTransition(.numericText())
                }
            }
            Color.clear.frame(width: PanelMetrics.glyphWell, height: 1)
        }
        .frame(minHeight: PanelMetrics.headerHeight)
    }

    /// Five points of travel begin the carry — a press that drifts less is still a click, and
    /// opens the card; the translation is read in the window's space, so the card moving under
    /// the pointer does not feed back into it.
    private var liftGesture: some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .global)
            .onChanged { liftChanged($0.translation.height) }
            .onEnded { liftEnded($0.translation.height) }
    }

    // MARK: The state's own line and affordance

    /// The standing's sentences beside the one thing a person can do about it. With no step they stand
    /// above the last reading, in the summary, or here alone when there is none. A wait turns a spinner.
    @ViewBuilder private var stateLine: some View {
        switch now.step {
        case .signIn:
            // The grant has lapsed: the level cannot be read until the person signs in again. The
            // button is the state's own affordance, not advice.
            stateLine {
                Button("Sign In…") { reconnect() }
                    .disabled(renderableFlow(addFlow.activeFlow) != nil)
                    .help(reconnectRefusalReason ?? "")
                    .accessibilityHint(reconnectRefusalReason ?? "")
                    .accessibilityIdentifier(AXIdentifiers.accountReauthenticate(account.id))
            }
        case .openSettings:
            stateLine {
                Button("Open Settings…") { openSettings() }
                    .accessibilityIdentifier(AXIdentifiers.accountOpenSettings(account.id))
            }
        case .askAgain:
            stateLine {
                Button("Retry") { store.requestRefresh(account.id) }
                    .accessibilityIdentifier(AXIdentifiers.accountRetry(account.id))
            }
        case nil where now.reading == nil:
            HStack(spacing: 8) {
                if now.standing == .waiting {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                }
                stateText
                Spacer(minLength: 0)
            }
            .padding(.top, 1)
        case nil:
            EmptyView()
        }
        if let reason = reconnectRefusalReason {
            ReconnectRefusalCaption(reason: reason)
                .accessibilityIdentifier(AXIdentifiers.accountReconnectRefusal(account.id))
        }
    }

    private func stateLine(@ViewBuilder button: () -> some View) -> some View {
        HStack(spacing: 8) {
            stateText
            Spacer(minLength: 8)
            button()
                .buttonStyle(.bordered)
                .controlSize(.small)
                .frame(minHeight: PanelMetrics.hitTarget)
        }
    }

    /// The standing's words, hidden from VoiceOver because the card's sentence already says them. A
    /// sentence that needs two lines gets them, at any text size.
    private var stateText: some View {
        Text(now.sentences.joined(separator: " "))
            .font(Tokens.Typography.body.font)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityHidden(true)
    }

    // MARK: Reconnect, and its answer

    /// Starts the sign-in again, and puts the answer where this card can print it. The row's
    /// actions menu records its own press the same way, so one press has one answer wherever
    /// it was made.
    private func reconnect() {
        recordReconnectAnswer(addFlow.beginReauth(account.id), for: account.id, in: panelQuestions)
    }

    /// The sentence this card prints because a Reconnect press did nothing, or nil. Keyed by
    /// account: five cards can be on screen and only one of them was pressed.
    var reconnectRefusalReason: String? {
        panelQuestions?.reconnectRefusalReason(for: account.id)
    }
}

/// The answer to a Reconnect press, drawn where the press was made.
///
/// Its own accessibility element, outside the card's combined sentence, so VoiceOver reaches it
/// by ordinary navigation as well as hearing it announced at the moment of the press. It carries
/// no `lineLimit`: a sentence that needs two lines gets two lines, at any text size.
struct ReconnectRefusalCaption: View {
    let reason: String

    var body: some View {
        Label(reason, systemImage: "exclamationmark.triangle.fill")
            .font(Tokens.Typography.body.font)
            .foregroundStyle(.primary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
