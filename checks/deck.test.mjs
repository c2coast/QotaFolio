// The Deck's page is a closed room. It makes markup only through nodes and textContent, it loads nothing, it has no door back
// into the app, and it writes no colour and no font size as a number: every design value comes from deck/tokens.css and
// deck/tokens.js, which tools/gen writes from design/tokens.json. The generated files are the one place the numbers are written.
import { generated } from "../tools/gen.mjs";
import { files, lineAt, read, report } from "./tree.mjs";

const PAGE = /^deck\/.*\.(js|css|html)$/;

// Each pattern, and what to write instead.
const RULES = [
  { pattern: /\b(?:innerHTML|outerHTML|insertAdjacentHTML)\b/g, fix: "Build the node with el() from deck/dom.js and set text through textContent, so a name or a sentence cannot become markup." },
  {
    pattern: /\b(?:document\.write(?:ln)?|DOMParser|createContextualFragment|setHTMLUnsafe|parseHTMLUnsafe|srcdoc)\b/g,
    fix: "Build the node with el() from deck/dom.js and set text through textContent, so a name or a sentence cannot become markup.",
  },
  { pattern: /\beval\s*\(|\bnew\s+Function\b|\bFunction\s*\(/g, fix: "Remove it. The page runs no code it did not ship with." },
  { pattern: /\bfetch\s*\(/g, fix: "Remove it. The page loads nothing: the app imports ./deck.js and hands the cards to its export show(cards)." },
  { pattern: /\bXMLHttpRequest\b/g, fix: "Remove it. The page loads nothing: the app imports ./deck.js and hands the cards to its export show(cards)." },
  { pattern: /\bWebSocket\b/g, fix: "Remove it. The page has no door back into the app: the app imports ./deck.js and hands the cards to its export show(cards)." },
  {
    pattern: /(?<![&\w])#(?:[0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3,4})(?![\w-])/g,
    fix: "Write var(--name) for a colour of design/tokens.json, which becomes deck/tokens.css. A colour written as a number is a value the design does not know.",
  },
  {
    pattern: /(?<![\w-])(?:rgba?|hsla?|hwb|lab|lch|oklab|oklch|color)\s*\(/g,
    fix: "Write var(--name) for a colour of design/tokens.json, which becomes deck/tokens.css. A colour written as a number is a value the design does not know.",
  },
  {
    pattern: /font-size\s*:\s*[+-]?[\d.]/g,
    fix: "Write font-size: var(--name) for a size of design/tokens.json, which becomes deck/tokens.css.",
  },
  {
    pattern: /(?<![\w-])font\s*:[^;{}]*?[\d.]+(?:px|pt|rem|em)\b/g,
    fix: "Write the size as var(--name) of design/tokens.json, which becomes deck/tokens.css.",
  },
  {
    pattern: /\bfontSize\b\s*[:=]\s*["'`]?[\d.]|font-size["'`]\s*,\s*["'`]?[\d.]/g,
    fix: "Read the size from deck/tokens.js, which tools/gen writes from design/tokens.json.",
  },
  {
    pattern: /["'`]\s*(?:(?:italic|bold|normal|\d{3})\s+)*[\d.]+px\s+[A-Za-z"']/g,
    fix: "Build the font string from a size of deck/tokens.js, which tools/gen writes from design/tokens.json.",
  },
];

// The text with its comments blanked, and every line where it was.
function withoutComments(path, text) {
  const blank = (match) => match.replace(/[^\n]/g, " ");
  if (path.endsWith(".css")) return text.replace(/\/\*[\s\S]*?\*\//g, blank);
  if (path.endsWith(".html")) return text.replace(/<!--[\s\S]*?-->/g, blank).replace(/\/\*[\s\S]*?\*\//g, blank);
  // A string is kept as it is, so the "//" of an address does not begin a comment.
  return text.replace(/("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`)|\/\/[^\n]*|\/\*[\s\S]*?\*\//g, (match, string) => (string ? match : blank(match)));
}

const page = files.filter((p) => PAGE.test(p) && !generated.some(({ path }) => path === p));

report(
  "the Deck's wall",
  page.length,
  page.flatMap((path) => {
    const text = withoutComments(path, read(path));
    return RULES.flatMap(({ pattern, fix }) =>
      [...text.matchAll(pattern)].map((m) => `${path}:${lineAt(text, m.index)} writes \`${m[0].trim()}\`, which the page may not. ${fix}`),
    );
  }),
);
