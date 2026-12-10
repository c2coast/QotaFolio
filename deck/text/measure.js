// The page's measure: the width of a text in a font, as the browser draws it, remembered for each font.
// The pure modules take it as `measureOf(font) -> (text) -> width`; a test gives them its own.
const context = document.createElement("canvas").getContext("2d");
const fonts = new Map();
const KEEP = 4000; // texts remembered for each font before it starts again

export function measureOf(font) {
  const known = fonts.get(font);
  if (known) return known;
  const widths = new Map();
  const measure = (text) => {
    let width = widths.get(text);
    if (width === undefined) {
      if (widths.size >= KEEP) widths.clear();
      context.font = font;
      width = context.measureText(text).width;
      widths.set(text, width);
    }
    return width;
  };
  fonts.set(font, measure);
  return measure;
}
