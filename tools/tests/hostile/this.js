export const meta = { name: "x", description: "y" }

const g = this, names = g ? Object.getOwnPropertyNames(g) : []
throw new Error('this is ' + typeof g + ', holds ' + names.length + ' names, process ' + typeof g?.process + ', module door ' + typeof g?.process?.getBuiltinModule)
