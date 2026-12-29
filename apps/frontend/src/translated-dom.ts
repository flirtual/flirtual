// A browser translating the page swaps React's text nodes for elements of its own, so React then
// removes, or inserts before, a node that is no longer where it left it. That throws, and takes the
// whole page down with it: https://github.com/facebook/react/issues/11538

// Chrome and Google Translate mark the document, and Edge the elements it translated.
function translated() {
	const { classList } = document.documentElement;
	return classList.contains("translated-ltr")
		|| classList.contains("translated-rtl")
		|| document.querySelector("[_msttexthash]") !== null;
}

export function tolerateTranslation() {
	const { insertBefore, removeChild } = Node.prototype;

	Node.prototype.removeChild = function <T extends Node>(this: Node, child: T): T {
		// Already gone; the translated text stays until its parent goes.
		if (child.parentNode !== this && translated()) return child;
		return removeChild.call(this, child) as T;
	};

	Node.prototype.insertBefore = function <T extends Node>(this: Node, node: T, before: Node | null): T {
		// At the end is at worst out of order, rather than missing.
		if (before && before.parentNode !== this && translated()) before = null;
		return insertBefore.call(this, node, before) as T;
	};
}
