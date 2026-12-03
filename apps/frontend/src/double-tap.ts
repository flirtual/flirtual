let touch: { target: Element; x: number; y: number } | null = null;

window.addEventListener("pointerdown", (event) => {
	touch = event.pointerType !== "mouse" && event.target instanceof Element
		? { target: event.target, x: event.clientX, y: event.clientY }
		: null;
}, { capture: true, passive: true });

window.addEventListener("click", (event) => {
	const intended = touch;
	touch = null;

	if (!intended || event.detail < 2 || !(event.target instanceof Node)) return;
	if (intended.target.contains(event.target) || event.target.contains(intended.target)) return;

	event.preventDefault();
	event.stopImmediatePropagation();

	if (!intended.target.isConnected) return;
	intended.target.dispatchEvent(new MouseEvent("click", {
		bubbles: true,
		cancelable: true,
		clientX: intended.x,
		clientY: intended.y,
		composed: true,
		detail: 1,
		view: window
	}));
}, { capture: true });
