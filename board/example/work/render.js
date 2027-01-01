// Makes one page for each branch.
export function renderBranch(branch) {
  return `<h1>${branch.name}</h1><p>${branch.street}</p>`;
}
