export const meta = { name: "x", description: "y" }

const f = () => Promise.resolve().then(f); await f()
