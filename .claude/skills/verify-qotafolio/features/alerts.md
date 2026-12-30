# Alerts

QotaFolio shows one kind of alert: a spent limit is back. When a poll finds that a limit which had reached 100 percent has come back, by its reset or by a banked reset, the app shows one banner. The banner names the account, the limit and the reset with its day, in the words of the `back:` line of a recording's `says.txt`. Each event is shown once, however many polls read it again. Settings has one switch for all alerts and one switch per account, and macOS asks for permission the first time an alert is due.

## Sub-features

- `alert-back` shows one alert when a poll finds a spent limit back.
- `alert-once` shows the alert once, however often the same event is read again.

## How to get to it (user POV)

- Use an account until a limit is spent, then wait for its reset. The banner appears at the first poll after the limit comes back.
- Settings, Alerts holds the switch for all alerts and one per account.

## Driving it with qfv

Preconditions:

- `"$Q" launch spent-back`, and `"$Q" doctor` reports `"ok":true`.
- On the stage the notification centre is a stand-in that allows alerts and prints each one as a `QF_ALERT` line, so nothing appears on screen and nothing is asked. Read the lines with `"$Q" log`.

- **One alert.** A second after the launch, run `"$Q" log`. `recordings/usage/spent-back/says.txt` says why the launch's poll finds `Spare`'s session back. The log holds one line `QF_ALERT back|<id>||session|1795701600|reset <words>`, where `<words>` is the `back:` line of that `says.txt`, `<id>` is the id that the `QF_ACCOUNT Spare` line prints, and `1795701600` is 14:00 that day.
- **Once.** Run `"$Q" stop && "$Q" launch spent-back`, then `"$Q" log`. The stage keeps the lane's store, and the app keeps the alerts it showed in the lane's domain, so the new log holds no `QF_ALERT` line.
- **Proof.** Keep the `app.log` of each run folder, and run `"$Q" clean` after.

## Gotchas

- The alert's key carries the account's id in upper case, as the `QF_ACCOUNT` line prints it. `"$Q" id Spare` prints it in lower case, as the accessibility identifiers spell it.
- Removing an account withdraws the alerts shown about it. The stand-in prints each as `QF_ALERT_WITHDRAWN <key>`, with the key of its `QF_ALERT` line.
- `"$Q" clean` removes the lane's domain with the alerts it showed, so the next launch of `spent-back` shows the alert again.
