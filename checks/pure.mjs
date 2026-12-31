// The present, read from the Mac's clock, in three spellings: Date(), Date.now, and .now alone, where the type is left out.
// `.now` after a value is a property of that value, and `.now()` is a call of the clock that the code was handed. In
// `top...now` the dot before `now` ends the range operator, so this is no clock either: the range runs from `top` to a value
// `now` that the code holds.
export const present = /\bDate\s*\(\s*\)|\bDate\.now\b|(?<![\w)\]}?!.]|[\w)\]}?!]\s*\n\s*)\.now\b(?!\s*\()/g;

// What pure code may not call: it takes the world as values.
export const pure = (who) => [
  { call: "Date()", pattern: present, fix: `${who} is pure. Take now as a parameter.` },
  { call: "Process", pattern: /\bProcess\b/g, fix: `${who} is pure. The app runs programs and hands it the result.` },
  { call: "FileManager", pattern: /\bFileManager\b/g, fix: `${who} is pure. The app reads files and hands it the values.` },
  { call: "URLSession", pattern: /\bURLSession\w*/g, fix: `${who} is pure. The app asks servers and hands it the answer.` },
];
