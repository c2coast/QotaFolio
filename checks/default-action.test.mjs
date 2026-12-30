// Return presses a window's default button, and a person presses Return by habit, before he has read the question. So no
// button of the destructive role is the default one, in either tree: an action that cannot be taken back takes a click,
// or the keyboard's focus and Space. Escape still cancels, and Return does nothing.
//
// The rule reads each Button whose own arguments say role: .destructive, and the modifiers written after it. It does not
// see a red button that has no role, nor a shortcut that is given to a view around the button, inside a style or a modifier
// of the app's own, or by the key's character.
//
// A button in a system dialog, an .alert or a .confirmationDialog, needs no more than its role. Settings' dialog was put
// together again in a scratch program, in a window that was never shown, and was sent real keys. While its button is
// destructive, Return and the keypad's Enter press nothing, and Escape presses Cancel. Without the role, Return presses the
// first button.
import { swiftCode } from "./swift.mjs";
import { appFiles, lineAt, read, report } from "./tree.mjs";

const BUTTON = /\bButton\s*\(/g;
const DESTRUCTIVE = /\brole\s*:\s*(?:ButtonRole)?\s*\.\s*destructive\b/;
// Anywhere in a shortcut's arguments, so inside a condition and inside KeyboardShortcut(...) or .init(...) too.
const RETURN = /\.\s*defaultAction\b|\.\s*return\b[^]*?\bmodifiers\s*:[^,]*?\[\s*\]/;
const CLOSES = { "(": ")", "{": "}", "[": "]" };

// The index after the bracket that closes the one at this index.
function after(code, open) {
  const waits = [];
  for (let i = open; i < code.length; i++) {
    if (CLOSES[code[i]]) waits.push(CLOSES[code[i]]);
    else if (code[i] === waits.at(-1) && waits.pop() && waits.length === 0) return i + 1;
  }
  return code.length;
}

const match = (pattern, code, at) => {
  pattern.lastIndex = at;
  return pattern.exec(code);
};

// The index after a call whose arguments open here, with the closures written after them.
function afterCall(code, at) {
  let end = code[at] === "(" ? after(code, at) : at;
  for (let next; (next = match(/\s*(?:\w+\s*:\s*)?\{/y, code, end)); ) end = after(code, end + next[0].length - 1);
  return end;
}

// Where each destructive button in the code takes Return.
function defaults(code) {
  return [...code.matchAll(BUTTON)].flatMap((button) => {
    const open = button.index + button[0].length - 1;
    if (!DESTRUCTIVE.test(code.slice(open, after(code, open)))) return [];
    const found = [];
    let at = afterCall(code, open);
    for (let next; (next = match(/\s*\.\s*(\w+)\s*/y, code, at)); ) {
      const args = at + next[0].length;
      at = afterCall(code, args);
      if (next[1] === "keyboardShortcut" && RETURN.test(code.slice(args + 1, at))) found.push(args - next[0].trimStart().length);
    }
    return found;
  });
}

const sources = appFiles.filter((p) => p.endsWith(".swift"));
report(
  "no destructive button is the default action",
  sources.length,
  sources.flatMap((p) => {
    const code = swiftCode(read(p));
    return defaults(code).map(
      (index) =>
        `${p}:${lineAt(code, index)} gives Return to a destructive button. Take the shortcut away, so that Return does nothing, and keep .keyboardShortcut(.cancelAction) on Cancel, adding it if it is missing.`,
    );
  }),
);
