const selector = 'a[href], button, input, select, textarea, [tabindex]:not([tabindex="-1"])';

function reachable(element: HTMLElement): boolean {
  if (element.closest("[inert]")) return false;
  if (element.hasAttribute("disabled") || element.getAttribute("tabindex") === "-1") return false;
  const style = getComputedStyle(element);
  return style.display !== "none" && style.visibility !== "hidden";
}

/** The elements Tab visits, in document order. */
export function tabbables(root: ParentNode = document): HTMLElement[] {
  return [...root.querySelectorAll<HTMLElement>(selector)].filter(reachable);
}
