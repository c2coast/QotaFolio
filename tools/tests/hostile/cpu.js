export const meta = { name: "x", description: "y" }
'x'.repeat(40).replace(/x/g, () => { let s = 0; [...Array(3e4)].forEach((_, i) => [...Array(3e4)].forEach((_, j) => { s += i * j })); return s }); await agent('x')
