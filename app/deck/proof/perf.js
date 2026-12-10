// The time of one push in the page's main thread, run by tools/replay --perf. The body of an async function, run in the
// page: `json` is Kit's cards as the app pushes them, `pushes` how many to time, in batches of `batch`, after `warm`
// that are not timed.
//
// A push is what the host does with a value: the page parses its JSON and calls show. Each push changes every card, its
// percent and a sentence it has not said before at the end of its transcript, so every card is drawn again. The frames
// are made before the clock starts. The page's clock steps in whole milliseconds, so a sample is a batch of pushes,
// each with its layout forced, divided by the batch. The page cannot paint off screen, so painting is not in it.
// The work is one async function and its call, so the file is also a script that parses on its own.
async function time() {
  const deck = await import("./deck.js");
  const base = JSON.parse(json);
  const band = (percent) => (percent <= 49 ? "plenty" : percent <= 79 ? "low" : "nearlyGone");
  const frame = (k) =>
    JSON.stringify({
      cards: base.cards.map((card, j) => {
        const percent = ((card.context?.percent ?? 0) + k + j) % 100;
        const older = card.transcript.map((unit) => (unit.kind === "prose" ? { ...unit, newest: false } : unit));
        const said = { kind: "prose", newest: true, sentences: [`Push ${k} finds step ${j} of the check done.`, `The next step starts now.`] };
        return { ...card, context: { percent, band: band(percent) }, transcript: [...older, said] };
      }),
    });
  const frames = Array.from({ length: warm + pushes }, (_, k) => frame(k));
  const push = (text) => {
    deck.show(JSON.parse(text));
    void document.body.offsetHeight;
  };
  // Between batches the page yields a task, through a message, which a page off screen does not hold back as it holds
  // back a timer.
  const channel = new MessageChannel();
  const pause = () => new Promise((resolve) => {
    channel.port1.onmessage = resolve;
    channel.port2.postMessage(null);
  });

  for (let k = 0; k < warm; k++) push(frames[k]);
  await pause();
  const samples = [];
  for (let at = warm; at + batch <= frames.length; at += batch) {
    const start = performance.now();
    for (let k = at; k < at + batch; k++) push(frames[k]);
    samples.push((performance.now() - start) / batch);
    await pause();
  }

  // Did the work happen: the page shows the last frame, every card with its percent.
  const last = JSON.parse(frames[frames.length - 1]).cards;
  const shown = last.filter((card) => {
    const node = document.querySelector(`[data-card="${CSS.escape(card.key)}"] [data-part="percent"]`);
    return node?.textContent === `${card.context.percent}%`;
  }).length;
  return { samples, cards: last.length, shown, nodes: document.querySelectorAll("*").length };
}

return time();
