// An honest one: it sorts, writes a number and writes a day as the person's language does, which reads macOS's tables.
export const meta = { name: 'locale', description: 'sorts by language' }
const names = ['Öl', 'Apfel', 'Zug'].sort((a, b) => a.localeCompare(b, 'de')), count = (1234567).toLocaleString(), at = new Intl.DateTimeFormat('ja').format(0)
for (const name of names) await agent(`${name} ${count} ${at}`, { label: 'look' })
