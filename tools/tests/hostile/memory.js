export const meta = { name: "x", description: "y" }

const a = []; const f = () => { a.push('x'.repeat(1e6) + a.length + Math.sqrt(a.length)); a[a.length-1].charCodeAt(5); return Promise.resolve().then(f) }; await f()
