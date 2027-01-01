export const meta = { name: "x", description: "y" }

Array.prototype.push = function () { throw new Error('mine') }; JSON.stringify = () => '{"roles":"lies"}'; Promise.prototype.then = null; await agent('x')
