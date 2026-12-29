# qota command

`qota` is the terminal command inside the app bundle (`Contents/MacOS/qota`). It opens the app's store, `history.sqlite` in the support folder, to read only. It prints every account the person has not hidden in Settings in the words of its card: each limit, the percentage used, the reset with its day, and for the week and the model's week whether it lasts. `--json` prints the same as one document (schema 2). `qota usage` prints the same rows for an agent to read cold, with the moment, how old each account's reading is, and how to read a forecast. It only reads: it sends nothing over the network and never sees a token. Each build's `qota` reads only its own build's store.

## Sub-features

- `qota-status` prints one block per account and an `Updated` line.
- `qota-json` prints the same as JSON with `schemaVersion`, `generatedAt` and `accounts[]`.
- `qota-usage` prints the text an agent reads.
- `qota-projection` prints, for a launch of agents given as words, such as `qota usage 6 opus high 60 4 sonnet medium`, the share of each Claude account's limits that the launch is likely to take.
- `qota-version` prints the version, and `qota-help` prints the usage.
- `qota-errors` exits 64 on an unknown argument and 2 when the app has written nothing.
- `qota-agrees` shows the same accounts, percentages and reset times as the panel.
- `qota-follows-panel` shows a change the user made in the panel.

## How to get to it (user POV)

- Run `/Applications/QotaFolio.app/Contents/MacOS/qota status` in a terminal. Settings, General, Terminal shows this path with a Copy button.
- On a lane, the same tool is the lane build's own copy, run through `"$Q" qota …`. It reads the lane's store on the stage's clock, so it says the times the panel says.

## Driving it with qfv

Preconditions:

- `"$Q" launch face` printed `"ok":true`. The stage seeded the lane's store with the recording's accounts and history before the status item appeared, and the launch's askings are in it a moment later.

- **Status.** Run `"$Q" qota status`. Exit 0. It prints four blocks: `Personal (Claude)`, `Attilus (Claude)`, `Work (ChatGPT · Plus)` and `Spare (ChatGPT · Pro 20x)`. Anthropic names no plan, so a Claude heading has none. Each row is one sentence, and a block's rows are the limit sentences of that account's card in `recordings/usage/face/says.txt`, word for word and in its order. The plan is in the heading, so it is no row, and neither is a card's `Spent, back at …` sentence. The last line is `Updated Thu 14:05 (<n> min ago)`.
- **JSON.** Run `"$Q" qota status --json`. Exit 0. `schemaVersion` is 2. `accounts` has four entries with `id`, `name`, `plan`, `provider`, `needsSignIn`, `observedAt`, `noReading` and `rows[]` of `title`, `usedPercent`, `resetsAt`, `verdict` and `said`, the row's sentence. `noReading` is absent while the account's newest asking read.
- **No reading.** Run `"$Q" clean && "$Q" launch failing`, then `"$Q" qota status`. The `Attilus` block ends, after its rows, with the `No reading at …` line of its card in `recordings/usage/failing/says.txt`. The `Work` block is the one line of `Work`'s card. With `--json`, `Attilus`'s `noReading` has `reason` `rateLimited`, `at`, and `said`, the same sentences. `Work`'s has `reason` `unavailable`, and its `rows` is empty.
- **Usage.** Run `"$Q" clean && "$Q" launch failing`, then `"$Q" qota usage`. Exit 0. Stdout is the `== failing` section of `app/stage/tests/usage.txt`, except that the first line's moment and each heading's age move on with the lane's clock. The other sections of that file are the other recordings. `"$Q" qota usage --json` exits 64.
- **Projection.** Run `"$Q" clean && "$Q" launch face`, then `"$Q" qota usage 6 opus high`. Exit 0. A recording holds no record of work, so the text says that what the launch takes is not known yet, and each Claude account's rows say what is left. The figures are proved by `"$Q" room` (`room.md`, `usage-projection`), on a store with a record. `"$Q" qota usage 6 opus ultra` exits 64, and stderr is one line that names the efforts.
- **Version and help.** Run `"$Q" qota --version`. It prints `qota <version>`, where the version is `MARKETING_VERSION` in `project.yml`. Run `"$Q" qota --help`. It prints the usage text, which names `status` and `usage`, and exits 0.
- **Unknown argument.** Run `"$Q" qota frobnicate`. Exit 64, and stderr starts `qota: unknown argument frobnicate`.
- **Nothing written.** Run `"$Q" clean`, then `"$Q" qota status`. Exit 2, and stderr is `qota: QotaFolio has not run yet, or has no accounts. Open QotaFolio and add one.` `clean` removes the lane's store, and the transcript still lands in the last run folder.
- **Agrees with the panel.** Open the panel (`usage-panel.md`, `panel-open`) and compare each card's percentages and reset times with the `qota status` rows. They match.
- **Follows the panel.** Move `Attilus` up in the panel (`usage-panel.md`, `panel-reorder`), then run `"$Q" qota status`. `Attilus` is the first block, because the panel writes the new order into the store.
- **Proof.** Keep the `qota-N.txt` transcripts in the run folder. Each one holds the command, stdout, stderr and the exit code.

## Gotchas

- Run the lane's `qota` only through `"$Q" qota`. The installed app's `qota` reads the owner's real store, which holds his account names. Never run it for verification.
- `qota` refuses to run outside an app bundle (exit 64), so a copy of the binary elsewhere is no test of it.
- Times are in the recording's zone, and every one carries its weekday. A time seven days or more away carries its date too. The lane's clock runs on from 14:05, so the `Updated` line's age grows, and a reset that passes changes its row.
- A `qota status` in the same second as the launch can read the store before the launch's askings land, and then shows the recording's history alone. Run it a few seconds after `launch`.
