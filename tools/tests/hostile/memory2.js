export const meta = { name: "x", description: "y" }

const a = []; const f = n => { a.push(new Array(1e6).fill(n)); return f2(n + 1) }; const f2 = n => Promise.resolve(n).then(f); await f(0)
