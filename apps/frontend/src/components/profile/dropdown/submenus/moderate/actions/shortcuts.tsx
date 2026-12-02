import { useCallback } from "react";
import type { FC } from "react";

import { useGlobalEventListener } from "~/hooks/use-event-listener";

const openOverlaySelector = "[role=\"dialog\"][data-state=\"open\"], [role=\"alertdialog\"][data-state=\"open\"], [role=\"menu\"][data-state=\"open\"], [role=\"listbox\"][data-state=\"open\"]";

function isTyping(event: KeyboardEvent): boolean {
	return event.target instanceof HTMLElement
		&& (event.target.isContentEditable || event.target.matches("input, textarea, select"));
}

// The number row, then the start of the row below, by physical key so one typed with Shift still held counts.
const reasonKeys = [
	["Digit1", "Numpad1"],
	["Digit2", "Numpad2"],
	["Digit3", "Numpad3"],
	["Digit4", "Numpad4"],
	["Digit5", "Numpad5"],
	["Digit6", "Numpad6"],
	["Digit7", "Numpad7"],
	["Digit8", "Numpad8"],
	["Digit9", "Numpad9"],
	["Digit0", "Numpad0"],
	["Minus", "NumpadSubtract"],
	["Equal", "NumpadAdd"],
	["KeyQ"],
	["KeyW"],
	["KeyE"]
];

export const ReasonShortcuts: FC<{ count: number; onSelect: (index: number) => void }> = ({ count, onSelect }) => {
	useGlobalEventListener(
		"document",
		"keydown",
		useCallback((event) => {
			if (event.ctrlKey || event.metaKey || event.altKey || isTyping(event)) return;
			if (document.querySelector("[role=\"listbox\"][data-state=\"open\"]")) return;

			const index = reasonKeys.findIndex((codes) => codes.includes(event.code));
			if (index === -1 || index >= count) return;

			event.preventDefault();
			onSelect(index);
		}, [count, onSelect])
	);

	return null;
};

// Shift+`code` opens a moderation dialog; a key from `reasonKeys` after it picks that reason.
export const DialogShortcut: FC<{ code: string; open: () => void; enabled?: boolean }> = ({ code, open, enabled = true }) => {
	useGlobalEventListener(
		"document",
		"keydown",
		useCallback((event) => {
			if (
				event.code !== code
				|| !event.shiftKey
				|| event.ctrlKey
				|| event.metaKey
				|| event.altKey
				|| event.repeat
				|| isTyping(event)
				|| document.querySelector(openOverlaySelector)
			)
				return;

			event.preventDefault();
			open();
		}, [code, open]),
		enabled
	);

	return null;
};
