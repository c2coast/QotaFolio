# Add an account

A user adds an account from the panel: he names it, picks Anthropic or ChatGPT, and continues to the provider's sign-in. ChatGPT signs in with a device code shown in the panel, and Anthropic signs in through the browser. When the account list is missing but saved sign-ins remain, the panel says so instead of showing an empty fleet. On the stage the recording's player answers every request of the sign-in, and the browser that a sign-in flow opens is a stand-in that prints the page as `QF_BROWSER`. Nothing reaches the network.

## Sub-features

- `add-open-empty` opens the naming step from an empty panel, as on a first run.
- `add-open-footer` opens the naming step from the footer of a panel that has accounts.
- `add-cancel` leaves the naming step and returns to the panel.
- `add-continue` takes a name and a provider to the sign-in step.
- `add-device-code-live` shows a live ChatGPT device code with its countdown.
- `add-device-code-page` opens the provider's authorization page.
- `add-device-code-expired` shows an expired code with `Get a new code`.
- `add-finish` takes an Anthropic sign-in to its end: the account's card in the panel, with its first reading.
- `add-recovery` explains a missing account list with saved sign-ins.

## How to get to it (user POV)

- With no account: click the batteries, then `Add your first account…`.
- With accounts: click the batteries, then the footer's `+` (`Add Account…`).
- Settings, Accounts, `Add Account…`.

## Driving it with qfv

Preconditions:

- `"$Q" launch empty`, unless a step names another recording. `"$Q" doctor` reports `"ok":true`.
- Each step that names another recording starts with `"$Q" clean`, because the stage refuses a store that another recording seeded.

- **Open from an empty panel.** Run `"$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.footer.addAccount 5 && "$Q" snap add-before && "$Q" ax press id=qotafolio.footer.addAccount && "$Q" ax wait id=qotafolio.auth.nameField 5 && "$Q" snap add-naming`. Before the press, the panel holds a static text `No accounts yet, …` and the button `Add your first account…`. After it, the panel holds the heading `Add an account` (`qotafolio.auth.add.heading`), the text field `qotafolio.auth.nameField`, the radio group `qotafolio.auth.provider` with `Anthropic` selected, and the buttons `qotafolio.auth.cancel` and `qotafolio.auth.continue`.
- **Open from the footer.** Run `"$Q" clean && "$Q" launch face`. The same chain opens the same step, and the footer button's label is `Add Account…`.
- **Cancel.** In the naming step, run `"$Q" ax press id=qotafolio.auth.cancel && sleep 0.5 && "$Q" ax find id=qotafolio.footer.addAccount`. The naming step is gone, and the empty panel is back.
- **Type the name.** In the naming step, run `"$Q" ax type id=qotafolio.auth.nameField "Test account" && "$Q" ax find id=qotafolio.auth.continue`. The field's value is `Test account`, and Continue is enabled: its element has no `"enabled":false`. Before the name, it has.
- **Continue to ChatGPT.** With the name typed, run `"$Q" ax press 'role=AXRadioButton&label=ChatGPT' && "$Q" ax press id=qotafolio.auth.continue && "$Q" ax wait id=qotafolio.auth.chatgpt.code 5 && "$Q" snap add-device-code && "$Q" shot add-device-code id=qotafolio.panel`. A user sees the ChatGPT sign-in step: the code `ABCD-EFGH` (`qotafolio.auth.chatgpt.code`, which VoiceOver spells `A, B, C, D, hyphen, E, F, G, H`), its countdown, and `https://auth.openai.com/codex/device`. The log holds `QF_PLAYED` lines for `openai.deviceStart` and, a few seconds later, `openai.devicePoll`.
- **Open the authorization page.** The step opens the page once by itself when the code arrives, so the log already holds one `QF_BROWSER` line. In the ChatGPT sign-in step, run `"$Q" ax press id=qotafolio.auth.chatgpt.openVerification && sleep 0.5 && "$Q" log | grep '^QF_BROWSER'`. The press adds exactly one line, `QF_BROWSER https://auth.openai.com/codex/device`, and no browser window opens. A person's Mac opens that page in the browser.
- **Expired device code.** The code expires at 14:20 on the lane's clock, fifteen minutes after the lane's first launch. After that time the step shows `Code expired` and the button `qotafolio.auth.chatgpt.getNewCode` labelled `Get a new code`.
- **Continue to Anthropic.** In the naming step, keep `Anthropic` selected, type the name and press Continue as above, then run `"$Q" ax wait id=qotafolio.auth.anthropic.status 5`. The step waits in the browser, and `"$Q" log` holds one `QF_BROWSER` line with the provider's page.
- **Finish the Anthropic sign-in.** The launch shows on the owner's screen, so ask for his word first. Run `"$Q" clean && "$Q" launch empty`, then the panel, the naming step, the name and Continue in one chain: `"$Q" ax press id=qotafolio.statusItem && "$Q" ax wait id=qotafolio.footer.addAccount 5 && "$Q" ax press id=qotafolio.footer.addAccount && "$Q" ax wait id=qotafolio.auth.nameField 5 && "$Q" ax type id=qotafolio.auth.nameField "Test account" && "$Q" ax press id=qotafolio.auth.continue && "$Q" ax wait id=qotafolio.auth.anthropic.status 5`. The log now holds one `QF_BROWSER` line, whose page names the way back in `redirect_uri` and `state`. Ask for that redirect as the browser would, with a code and no browser, and wait for the panel's footer:

  ```bash
  page=$("$Q" log | sed -n 's/^QF_BROWSER //p' | tail -1)
  back=$(/usr/bin/python3 -I -c 'import sys, urllib.parse as u; q = u.parse_qs(u.urlsplit(sys.argv[1]).query); print(q["redirect_uri"][0] + "?" + u.urlencode({"code": "stage-code", "state": q["state"][0]}))' "$page")
  curl -s -o /dev/null -m 10 -w '%{http_code}\n' "$back"
  "$Q" ax wait id=qotafolio.footer.addAccount 15 && "$Q" snap add-finished && "$Q" shot add-finished id=qotafolio.panel
  ```

  `curl` prints `200`. No step of the sign-in is left, and the panel holds one card, named `Test account` as typed, at 20% of the week and 12% of the session: `Weekly, 20% used` and `Session, 12% used`.
- **The steps that no recording reaches.** `tools/views add-account <recording> <folder>` draws every failed step, the three of a sign-in that was for another account among them, and `SigningInTests` holds which one a sign-in gives.
- **Recovery.** Run `"$Q" clean && "$Q" launch recovery`, then open the panel and run `"$Q" says`. The element `qotafolio.catalog.recoveryAdvisory` reads the `advisory:` line of `recovery/says.txt`, which `says` compares. It sits above `Add your first account…`.
- **Proof.** Keep `add-before.ax.json` and `add-naming.ax.json`, and a `shot` of `id=qotafolio.panel` at each step. For how a step looks, `tools/views add-account <recording> <folder>` needs no launch.

## Gotchas

- Type a name with `qfv ax type`, never `qfv ax set`. `set` writes the field's accessibility value, which the field shows and its binding never hears, so Continue stays disabled. `type` puts the text at the field's selection, as dictation and Voice Control do, and the binding hears it.
- `type` posts no key, so the panel needs no keyboard. The stage's panel never takes it, so nothing the owner types lands in the name field.
- Do not press `Copy web address` or `Copy code`. They replace the owner's clipboard. The ChatGPT page button and the Anthropic `Open browser` button open nothing on the stage: each prints a `QF_BROWSER` line.
- The panel closes when the owner clicks elsewhere, and an add flow closes with it. Keep each step in one `&&` chain.
- `qfv quit` presses `Cancel` before it quits, so an open add flow does not block the cleanup.
