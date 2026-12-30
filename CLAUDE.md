# QotaFolio

QotaFolio is a macOS menu-bar app. It shows how much usage each AI account has left, and when each limit runs out. The owner decides what the product is, and the work runs on his Mac.

This page holds what a session needs whatever its task. It describes no part of the product, because each part says what it is.

## Where each thing is said

- **What a part is.** A file or a type says what it is in the comment at its head, and so does each tool of `tools/`. Search the tree for a word you do not know. The head of the code that owns it says what it means.
- **What code may do.** The rules are the node tests of `checks/`. A rule that reads the source prints a breach as `file:line` and then what to do instead, and the head of a rule says why it exists.
- **What proves a change.** `checks/proofs.json`, by the paths that the change touches.
- **How the app is driven as a person drives it.** The verify skill, `.claude/skills/verify-qotafolio/`. Its script is `bin/qfv`, and a recipe is a file of its `features/`.
- **How the app is built.** `project.yml`, the XcodeGen spec, says which target compiles each folder. `README.md` says how to build without tests.
- **How a release is made.** `docs/release/README.md`.

## The two trees

`Sources/`, the old tree, is the live shell of the app: its start-up and wiring, the panel, the menu bar's item, Settings, the add-account screens and the `qota` command. Few rules read it and few tests reach it. The new tree is every other folder. Put new code there.

## What this Mac gives a session

- For Apple work, load the skill `axiom:axiom-guide`. Its specialists are agents, launched as `axiom:<name>`, and `axiom:health-check` audits the whole app. `/apple` says which instrument does each job on this Mac, and its guide `apple-xcode` teaches the compiler's errors after an edit, with no build, and Apple's bridge to Xcode.
- For how work is done, `/pstack:poteto-mode`. For anything a person looks at, `/ask-emil`. Before you write Swift, `write-swift`.

## Proving a change

1. Run `make check`. It runs every rule in a few seconds, and ends with `check: pass` or `check: fail`.
2. Run `make proofs`. It prints what else the change calls for, from the paths this branch changes. Run each proof it prints. A proof's verdict is its last line, such as `test: pass` or `room: fail`.

A proof marked **his word** shows something on the owner's screen or changes a setting of his Mac. Ask him first, each time. Every other proof shows nothing. A test shows nothing either. It leaves his login Keychain alone, and it writes no preferences into `~/Library/Preferences`.

`make test`, `qfv` and the tools that build all write `QotaFolio.xcodeproj`, so run one of them at a time in a worktree. None waits for another session's build. A Mac app uses no simulator, so nothing here asks this Mac's `turn` command.

## What no check holds

- A test's expected value comes from the owner's data, a case worked out by hand, or the prototype. It never comes from the code that it tests.
- The repository is public. Read an answer you copy from a provider before it becomes a fixture or a recording. In them `make check` refuses an email address, a home path and an id in the shape of a UUID, and it passes a name, a token and an organization.
- A new folder of Swift arrives with its wall, a row of `checks/walls.mjs` or of a `walls-*.mjs` beside it. A folder with no row has no wall, and `make check` says nothing of it.

## What a change leaves behind

A change says what it built where the next session that works on it will read it:

- What a new thing is goes at the head of its code.
- A new rule is a check in `checks/`, whose breach says what to do instead.
- What proves the change is a row of `checks/proofs.json`, and a recipe of the verify skill when a person sees the change.

This page takes nothing from it. `make check` refuses a line added here by a branch that changes the product or its tools.
