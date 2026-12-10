// The one way the page makes markup: an element with its classes, its attributes and its children.
// Text goes in through `textContent` or as a text node, never as markup, so a name or a sentence cannot become a tag.

// `el("div", { classes: ["card"], attrs: { "data-band": "low" }, vars: { "--w": "40%" }, text: "hello" }, [child, "more text"])`
export function el(tag, { classes = [], attrs = {}, vars = {}, text } = {}, children = []) {
  const node = document.createElement(tag);
  if (classes.length > 0) node.className = classes.join(" ");
  for (const [name, value] of Object.entries(attrs)) node.setAttribute(name, String(value));
  for (const [name, value] of Object.entries(vars)) node.style.setProperty(name, String(value));
  if (text !== undefined) node.textContent = text;
  for (const child of children) node.append(typeof child === "string" ? document.createTextNode(child) : child);
  return node;
}

// An SVG element with its attributes and children, for the few marks the page draws as shapes.
export function shape(tag, attrs = {}, children = []) {
  const node = document.createElementNS("http://www.w3.org/2000/svg", tag);
  for (const [name, value] of Object.entries(attrs)) node.setAttribute(name, String(value));
  node.append(...children);
  return node;
}
