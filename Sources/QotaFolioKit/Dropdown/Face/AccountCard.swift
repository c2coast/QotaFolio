import Graph
import Kit
import QotaFolioCore
import SwiftUI

/// One account, one card, in one of three faces (`CardFace`). A regular card at rest is the provider's mark, the
/// person's name for the account, the plan, and a row for each limit as Kit says it at the panel's moment, with its
/// verdict, and Kit's sentence when the newest asking brought no reading. A compact one is a line: the mark, the name,
/// a note, and the bar and percent of the one limit Kit names for a line, with that limit's name under the bar when it is
/// not the week, or the step the account waits for in their place. On every face a note that warns, "Back at" and
/// "runs out", has more weight than "As of", which only says how old a reading is. Nothing on it directs. Behind a click
/// the card grows in place to show, under its rows, the account's week as the Ceiling graph with its two sentences, then
/// its plan and spend, with its chrome pinned.
///
/// One header serves every face, so the mark and the name stay the same views while the card opens or the density
/// changes: they move down together by the few points the header is taller, and the mark grows. Everything else belongs
/// to one face or the other, and dissolves.
///
/// The card speaks to VoiceOver as one informational sentence, Kit's `AccountNow.spoken`, and keeps
/// its controls — the actions menu and the state's own affordance — as their own elements beside it.
/// A line shows no actions menu, so its element carries the actions themselves.
struct AccountCard: View {
    let account: AccountConfig
    /// What Kit says of the account at the present, built by the list.
    let now: AccountNow
    /// The words at the present, on the person's clock.
    let words: TimeWords
    let store: any AccountsStoring
    let face: CardFace
    let isHovered: Bool
    let toggleExpanded: @MainActor () -> Void
    /// What the person can do to the account, built by the list because the list owns reorder and the prompt.
    let actions: AccountActions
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
        VStack(alignment: .leading, spacing: PanelMetrics.cardSpacing) {
            HStack(alignment: .top, spacing: 8) {
                summary
                // Beside the summary and not in it, because VoiceOver reads the summary as one element.
                if face == .line, let step = now.step {
                    button(for: step, reach: PanelMetrics.lineHeight + 2 * face.verticalPadding)
                        .transition(trade)
                }
            }
            if face != .line {
                stateLine
                    .transition(dissolve)
            }
            if let reason = reconnectRefusalReason {
                RefusalCaption(reason: reason)
                    .accessibilityIdentifier(AXIdentifiers.accountReconnectRefusal(account.id))
                    .transition(dissolve)
            }
            // Kit says no money of an account that was never read. That account has no plan and no week either,
            // so its card opens to nothing more.
            if face == .opened, let spend = now.spend {
                VStack(alignment: .leading, spacing: 12) {
                    if let week = now.reading?.week { OpenedWeek(week: week, words: words) }
                    PlanLine(plan: now.plan, spend: spend)
                }
                .padding(.top, 4)
                // The opened part is laid out where it will rest and fades in under the rows while the card
                // grows over it; closing runs the same film backwards. Nothing slides: a move would carry it up
                // across the rows, and the card would seem to lift its own contents.
                .transition(dissolve)
            }
        }
        .padding(.horizontal, PanelMetrics.cardPadding)
        .padding(.vertical, face.verticalPadding)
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
            if face != .line {
                MoreActionsMenu(actions: actions, isRaised: isHovered)
                    .padding(.top, face.verticalPadding + (PanelMetrics.headerHeight - PanelMetrics.hitTarget) / 2)
                    .padding(.trailing, PanelMetrics.cardPadding - (PanelMetrics.hitTarget - PanelMetrics.glyphWell) / 2)
                    .transition(trade)
            }
        }
        .contextMenu { AccountActionItems(actions: actions) }
        .accessibilityElement(children: .contain)
    }

    /// How a part of one face comes and goes: a dissolve, in place.
    ///
    /// It carries its own curve only where the card's own motion has none: under Reduce Motion the panel takes
    /// its new height in one frame, and this fade is then the whole of the change a person is shown.
    private var dissolve: AnyTransition {
        reduceMotion ? .opacity.animation(PanelMotion.dissolve) : .opacity
    }

    /// How a part comes and goes whose spot belongs to another part on another face: the one that goes is gone before the
    /// one that comes can be read.
    private var trade: AnyTransition {
        .asymmetric(insertion: dissolve, removal: .opacity.animation(PanelMotion.leave))
    }

    /// The plate the card is: frosted, on the panel's one slab of glass, lifting a step under
    /// the pointer. Hover moves nothing.
    @ViewBuilder private var surface: some View {
        PanelPlate(cornerRadius: PanelMetrics.cardRadius, isHovered: isHovered)
            .matchedGeometryEffect(id: "chrome/\(account.id.rawValue.uuidString)", in: chrome)
    }

    // MARK: The summary: what the card says, in one element

    /// The header and the rows, or a line's header alone, spoken as one sentence. A card's actions menu floats
    /// beside the header as its own element, and the state's affordance is another: under the rows, or beside a line.
    private var summary: some View {
        VStack(alignment: .leading, spacing: PanelMetrics.cardSpacing) {
            header
            if face != .line, let reading = now.reading {
                // Why nothing newer came stands with "As of", above the numbers it speaks of. Under
                // the last row it would read as that one limit's verdict.
                if now.step == nil, !now.sentences.isEmpty {
                    stateText
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(dissolve)
                }
                LimitRows(rows: reading.rows)
                    .transition(dissolve)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(now.label)
        .accessibilityValue(now.spoken)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(hint)
        .accessibilityAction { toggleExpanded() }
        .accessibilityActions { if face == .line { spokenActions } }
        .accessibilityIdentifier(AXIdentifiers.accountSummary(account.id))
    }

    /// What a press does, and where the person finds what else he can do: a line has no menu.
    private var hint: String {
        switch face {
        case .line: "Opens the account's history. This card's own actions can move it."
        case .rows: "Opens the account's history. The actions menu can move it."
        case .opened: "Closes the account's history. The actions menu can move it."
        }
    }

    /// The `…` menu's items as VoiceOver's actions on a line, those the person can take now. They are written last
    /// to first, because macOS hands VoiceOver the last one first, and Remove Account must not lead.
    @ViewBuilder private var spokenActions: some View {
        if !actions.mutationBlocked {
            Button("Remove Account", role: .destructive, action: actions.remove)
            if actions.canMoveDown { Button("Move Down", action: actions.moveDown) }
            if actions.canMoveUp {
                Button("Move Up", action: actions.moveUp)
                Button("Move to Top", action: actions.moveToTop)
            }
            if !actions.flowBlocked { Button("Reconnect…", action: actions.reconnect) }
            Button("Rename…", action: actions.rename)
        }
    }

    /// The mark and the name, which every face has, and what one face says beside them. The name takes all the room that
    /// is free. On a line it gives way before the note and the state do, and on a regular card the plan gives way before
    /// it. A name that is cut is cut in the middle, on every face, because two names that begin alike are told apart by
    /// their ends. Its tooltip has it whole.
    ///
    /// The header is part of the face the card is carried by (`summary`).
    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            ProviderMark(provider: account.provider)
                .frame(width: face.markSize, height: face.markSize)
                .frame(width: PanelMetrics.markSize)
                .opacity(now.reading?.usedUp == nil ? 1 : 0.7)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(account.name)
                    .font(Tokens.Typography.title.font)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .contentTransition(.opacity)
                    .help(account.name)
                    .layoutPriority(face == .line ? 0 : 1)
                if face == .line {
                    if let note = now.lineNote {
                        self.note(note)
                            .padding(.leading, 8)
                            .layoutPriority(1)
                            .transition(trade)
                    }
                } else if let plan = now.plan {
                    PlanBesideName(plan: plan)
                        .transition(trade)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if face == .line {
                lineState
                    .layoutPriority(1)
                    .transition(trade)
            } else {
                headerNote
                    .layoutPriority(1)
                    .transition(trade)
            }
        }
        .frame(minHeight: face.headerHeight)
    }

    /// At the trailing edge, the one thing a regular card's header says about its state: a spent account's return
    /// time, or the instant its last-known numbers were true at. Room is left for the `…` that floats beside it.
    @ViewBuilder private var headerNote: some View {
        HStack(spacing: 10) {
            if let note = now.note { self.note(note) }
            Color.clear.frame(width: PanelMetrics.glyphWell, height: 1)
        }
    }

    /// The note. One that warns has the name's ink and a heavier letter, so that it is told from a time without its
    /// colour. It is the same on every face, because the header is one view and a warning that paled as its card
    /// opened would read as a change in the account.
    private func note(_ note: AccountNow.Note) -> some View {
        let warning = if case .warning = note { true } else { false }
        return Text(note.words)
            .font((warning ? Tokens.Typography.warning : Tokens.Typography.note).font)
            .foregroundStyle(warning ? .primary : .secondary)
            .lineLimit(1)
            .contentTransition(.numericText())
    }

    /// At a line's trailing edge, the bar and percent of the line's limit, or why there is none: a spinner while the
    /// account waits for its first reading, else the standing's first sentence. An account with a step has its
    /// button there, beside the summary.
    @ViewBuilder private var lineState: some View {
        if now.step == nil {
            if let row = now.lineRow {
                LineGauge(row: row, word: now.lineWord)
            } else if now.standing == .waiting {
                spinner
            } else if let sentence = now.sentences.first {
                Text(sentence)
                    .font(Tokens.Typography.caption.font)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var spinner: some View {
        ProgressView()
            .controlSize(.small)
            .accessibilityHidden(true)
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
        if let step = now.step {
            HStack(spacing: 8) {
                stateText
                Spacer(minLength: 8)
                button(for: step, reach: PanelMetrics.hitTarget)
            }
        } else if now.reading == nil {
            HStack(spacing: 8) {
                if now.standing == .waiting { spinner }
                stateText
                Spacer(minLength: 0)
            }
        }
    }

    /// The step's button, on a line and under a card's rows alike. `reach` is the height a press reaches it in.
    @ViewBuilder private func button(for step: AccountNow.Step, reach: CGFloat) -> some View {
        switch step {
        case .signIn:
            // The grant has lapsed: the level cannot be read until the person signs in again. The
            // button is the state's own affordance, not advice.
            StepButton(title: "Sign In…", account: account.name, reach: reach, action: actions.reconnect)
                .disabled(actions.flowBlocked)
                .help(reconnectRefusalReason ?? "")
                .accessibilityHint(reconnectRefusalReason ?? "")
                .accessibilityIdentifier(AXIdentifiers.accountReauthenticate(account.id))
        case .openSettings:
            StepButton(title: "Open Settings…", account: account.name, reach: reach, action: openSettings)
                .accessibilityIdentifier(AXIdentifiers.accountOpenSettings(account.id))
        case .askAgain:
            StepButton(title: "Retry", account: account.name, reach: reach) { store.requestRefresh(account.id) }
                .accessibilityIdentifier(AXIdentifiers.accountRetry(account.id))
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

    /// The sentence this card prints because a Reconnect press did nothing, or nil. Keyed by
    /// account: many cards can be on screen and only one of them was pressed.
    private var reconnectRefusalReason: String? {
        panelQuestions?.reconnectRefusalReason(for: account.id)
    }
}

/// The plan beside an account's name, in the room the name leaves: whole, else cut, and nothing where only a letter or two
/// would show. The opened card says it whole.
private struct PlanBesideName: View {
    let plan: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            words
            words.frame(idealWidth: 40, maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: 0, height: 0)
        }
    }

    private var words: some View {
        Text(plan)
            .font(Tokens.Typography.caption.font)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.leading, 6)
    }
}

/// A small bordered button that a press reaches in a taller band than it draws, and that takes only its own height of
/// the layout: the band lies behind it, over the card's padding. VoiceOver hears whose it is, because many cards can
/// show the same button.
private struct StepButton: View {
    let title: String
    let account: String
    let reach: CGFloat
    let action: @MainActor () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
            .accessibilityLabel(Text(verbatim: "\(title) for \(account)"))
            .background {
                Color.clear
                    .frame(height: reach)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: action)
                    .accessibilityHidden(true)
            }
    }
}

/// Why a press did nothing, drawn where the press was made: a Reconnect on a card, and a rename, a Reconnect or a
/// removal on its row in Settings.
///
/// Its own accessibility element, outside a card's combined sentence, so VoiceOver reaches it
/// by ordinary navigation as well as hearing it announced at the moment of the press. It carries
/// no `lineLimit`: a sentence that needs two lines gets two lines, at any text size.
struct RefusalCaption: View {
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
