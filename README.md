# QotaFolio

<img src="docs/images/icon.png" width="128" align="right" alt="The QotaFolio icon: two time streams meeting at a fold" />

QotaFolio shows, on your Mac's menu bar, how much usage each of your Claude and ChatGPT accounts has left, and whether each weekly limit will last until it resets.

Each of the first five accounts in the panel is a battery. It shows what is left of the week: green while more than half is left, amber below that, red at a fifth or less, and a red hairline when nothing is left. **Settings → General → Menu bar** draws the current five-hour session instead. Hover, and each account with a battery says both: *Personal 53% left this week, 62% this session*. With more than five accounts, the last line says how many more are in the panel.

Click the batteries, and a panel opens with a card for each account. The card gives each limit the provider reports one line: the percentage used, a bar, and when it resets. Under each weekly limit is the forecast, *lasts with about 46% left* or *runs out around Thu 23:45*. The forecast reads the pace of your own usage, and stays silent when that pace does not settle the answer. Click a card, and it opens to the week as a graph, with the forecast in a sentence under it. With many accounts, press the list button beside **+** at the foot of the panel, or choose **Compact Cards** in its **…** menu: each card becomes one line, and twenty fit without scrolling. The same button brings the full cards back.

| Light | Dark |
|---|---|
| ![The panel over a light desktop](docs/images/panel-light.png) | ![The panel over a dark desktop](docs/images/panel-dark.png) |

**Alerts.** QotaFolio tells you when a limit that was spent is back.

## With Claude Code

Press **Connect Claude Code**, in the panel's first steps or in **Settings → Health**. Claude then has two tools:

- `usage` is how much each of your accounts has left, with the forecast. Given a launch of agents, by their count, model and effort, it answers with a projection: the share of each Claude account's limits that the launch is likely to take, worked out from your own agents' work. QotaFolio asks Claude for it before a large launch, a workflow or about ten agents or more.
- `room` is every agent of the session that has not ended, with its model, its effort, how full its context is and what it is doing now.

While agents work in iTerm2, **the Deck** shows one card for each of them over the window. If you allow QotaFolio to read iTerm2's panes, the cards sit on the agents' own rows. It stores none of the text it reads. Drag the Deck where you want it, or double-click it to send it home. **Settings → General → Agents** turns it off or on for every session. For one session, type `/deck` there. You can also hide its Deck with the button that shows on the Deck while your pointer is over it, and `/deck` brings it back. A session keeps your choice until you quit that Claude Code or change the switch in Settings.

The projection rests on a record of how much work your sessions and their agents do, which QotaFolio keeps while Claude Code is connected. The record stays on your Mac.

## In Terminal

- `qota status` prints what each account you have not hidden has left, with the forecast. `qota usage` prints the same.
- `qota usage 6 opus high` prints the projection of a launch of six Opus agents at high effort. Add minutes when you know how long they run, as in `6 opus high 60`, and more groups after it.
- `qota room` prints every agent of your Claude Code sessions.
- `qota doctor` prints the Health list: what is set up, what has stopped working, and the step to take. **Settings → Health** shows the same list.

QotaFolio keeps `~/.local/bin/qota` pointed at its own `qota`, so the command works in any terminal that looks in that folder. It never touches a file of your own at that path.

## Install

You need macOS 26 or later. Download the app from the [latest release](https://github.com/c2coast/QotaFolio/releases/latest), double-click it, and drag QotaFolio to your Applications folder. The first time you open it, macOS asks once, *"QotaFolio" is an app downloaded from the internet. Are you sure you want to open it?*, and says that Apple checked it. Click **Open**.

Then add an account: name it, pick the provider, and sign in in your browser.

## Your credentials

QotaFolio signs each account in with an OAuth grant of its own, keeps it in its own Keychain item on your Mac, and uses it only to read your usage. It never reads, copies or refreshes another application's credentials. It never sends a prompt and never spends your quota.

QotaFolio's network traffic is this, and nothing else:

- **To Anthropic or OpenAI, directly:** your sign-in and its renewal, and the usage read. For a Claude account QotaFolio also asks whose account the sign-in is, and asks Anthropic to end a grant when you uninstall QotaFolio, when you remove an account, and when it knows whose a new sign-in is and does not keep it. It does not ask while the grant may be of an account that stays in your list.
- **To GitHub:** QotaFolio looks for a new version of itself every hour and downloads it. With that turned off, as [Trust](#trust) says, it looks only when you press **Check for Updates…**.

There is no analytics. What Claude Code sessions tell QotaFolio travels over a socket on your Mac and stays there. When Claude calls `usage` or `room`, the answer becomes part of your Claude Code conversation, as any tool's answer does. The answer of `usage` holds the names, plans and usage of the accounts you have not hidden, ChatGPT accounts included. Given a launch, it holds figures worked out from the record of your agents' work instead, for your Claude accounts, and it says so when the session runs on an account you have hidden.

**A Claude account.** You sign in at claude.ai, in your own browser, through Anthropic's own OAuth flow. QotaFolio asks for that grant with the same public client identity Claude Code uses, and for one scope, `user:profile`, which the usage endpoint needs. Two things about that are worth knowing. Anthropic's [legal and compliance page for Claude Code](https://code.claude.com/docs/en/legal-and-compliance) says third-party developers may not offer Claude.ai login in their own applications, and may not collect, store or intermediate Claude.ai credentials. So this is a door Anthropic can close at any time. And that usage endpoint is the one third-party Claude usage monitors read; most of them read it with the token Claude Code already stored on your Mac, and QotaFolio does not. If the door closes, QotaFolio fails closed: the account shows **Needs sign-in** and stays there until a reviewed update.

**A ChatGPT account.** You sign in at OpenAI with a code that QotaFolio shows you. A routine `codex login` elsewhere can invalidate QotaFolio's own ChatGPT grant; QotaFolio treats that as an ordinary reconnect. Some ChatGPT Enterprise workspaces disable device-code sign-in, and those accounts cannot be added.

## Uninstalling

Use **Settings → General → Uninstall QotaFolio…**, especially on a shared Mac. It removes everything QotaFolio put on this Mac for the current macOS user: the sign-ins it holds, your account list with its history and its record of your Claude Code sessions' work, your settings, its update files, its `~/.local/bin/qota` link, its link in Claude Code's skills folder, and its entry under Privacy & Security. It then moves itself to the Trash. Press **Quit QotaFolio** to finish. Your provider accounts stay as they are. QotaFolio asks Anthropic to end the grant it holds. ChatGPT offers no way to do that, so that grant stays until you remove it yourself. If a part does not go, QotaFolio names it and says how to remove it by hand.

## Trust

Releases are Developer ID-signed, notarized, stapled, and update through an EdDSA-signed Sparkle feed. The public update key ships in this repository; the private key does not. QotaFolio looks for a new version every hour, and installs it by itself while you are not using it. **Settings → Updates → Update QotaFolio automatically** turns that off. The quota endpoints are not documented public APIs and can change without notice; QotaFolio fails closed and waits for a reviewed update rather than silently changing hosts or schemas.

QotaFolio is an independent product and is not affiliated with, endorsed by, or sponsored by Anthropic or OpenAI.

## Build from source

You need Xcode 27, because the code uses the macOS 27 SDK, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). To compile it:

```bash
xcodegen generate --no-env --spec project.yml --project . --project-root .
xcodebuild -project QotaFolio.xcodeproj -scheme QotaFolio -configuration Debug \
  -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

To *run* what you built, sign it with your own Apple Developer team, whose identifier is a part of the name of the app's App Group. Give your team on the same line and let it sign:

```bash
xcodebuild -project QotaFolio.xcodeproj -scheme QotaFolio -configuration Debug \
  -destination 'platform=macOS' DEVELOPMENT_TEAM=YOURTEAMID build
```

A Debug build is a different app to macOS on purpose, with its own preferences, Keychain service and App Group, so a development build never reads or writes an installed QotaFolio's data. The app runs outside the App Sandbox, so these names are all that keep the two apart. A Debug build can also run on a recording of invented accounts, with no sign-in and no network. Add `QOTAFOLIO_BUNDLE_ID=net.c2coast.QotaFolio.dev.<name>` to the command above, and start the app's binary with `QOTAFOLIO_RECORDING` set to the full path of a folder of [`recordings/usage/`](recordings/usage).

For a change to the code, `make check` runs the rules in a few seconds. `make touched` runs the tests that the change reads, `tools/test <path>` those of a file or a folder, and `tools/test <group>` one group of them, such as `StoreTests`. `make test` runs every test. Nothing opens on screen.

The release lane is one script, [`tools/release/ship.sh`](tools/release/ship.sh); [`docs/release`](docs/release/README.md) explains what it does and why.

## Security reports

Do not put credentials or private account data in an issue. Report security matters through GitHub's private vulnerability reporting on this repository.

## License

MIT, © c2coast.
