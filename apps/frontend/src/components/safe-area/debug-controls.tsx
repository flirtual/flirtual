import { ControlRenderer, DialStore } from "dialkit";
import { useEffect, useSyncExternalStore } from "react";
import type { FC } from "react";
import { createPortal } from "react-dom";

import { Rows, Toggle } from "~/components/debug/fields";
import { usePreferences } from "~/hooks/use-preferences";
import { useTheme } from "~/hooks/use-theme";

import { InsetPreview } from "./inset-preview";

const id = "debug-safe-area";

function pair(...labels: [string, string]) {
	return {
		type: "vector" as const,
		default: [0, 0] as [number, number],
		labels,
		min: 0,
		max: 100,
		step: 1,
		unit: "px",
		linked: true
	};
}

const config = { vertical: pair("T", "B"), horizontal: pair("L", "R") };
type Insets = { [Pair in keyof typeof config]?: [number, number] };

const subscribe = (listener: () => void) => DialStore.subscribe(id, listener);
const getInsets = () => DialStore.getValues(id) as Insets;
const getControls = () => DialStore.getPanel(id)?.controls;

function useInsetControls() {
	useEffect(() => {
		// Simulate shows every standard panel, and these controls belong here instead.
		DialStore.registerPanel(id, "Safe area", config, undefined, { kind: "timeline", retainOnUnmount: true, persist: { presets: false } });
		return () => DialStore.unregisterPanel(id);
	}, []);

	return {
		controls: useSyncExternalStore(subscribe, getControls, getControls),
		insets: useSyncExternalStore(subscribe, getInsets, getInsets)
	};
}

const useShown = () => usePreferences<boolean>("debug_safe_areas", false);

const isInset = (pair?: [number, number]) => !!pair?.some((inset) => inset > 0);

// eslint-disable-next-line react-refresh/only-export-components
export function useSafeAreaChanged() {
	const [shown] = useShown();
	const { vertical, horizontal } = useSyncExternalStore(subscribe, getInsets, getInsets);
	return shown || isInset(vertical) || isInset(horizontal);
}

export const SafeAreaDebugControls: FC = () => {
	const [theme] = useTheme();
	const [shown, setShown] = useShown();

	const { controls, insets } = useInsetControls();
	const { vertical: [top, bottom] = [0, 0], horizontal: [left, right] = [0, 0] } = insets;

	// A side left at 0 keeps the device's own inset.
	const styles = Object.entries({ top, bottom, left, right })
		.filter(([, inset]) => inset > 0)
		.map(([side, inset]) => {
			const value = side === "bottom" ? `var(--keyboard-safe-area-inset-bottom, ${inset}px)` : `${inset}px`;
			// Outranks the insets that root.tsx sets on the element itself.
			return `--safe-area-inset-${side}: ${value} !important;`;
		});

	return (
		<>
			<span className="pt-1">Safe area</span>
			<Rows>
				{/* eslint-disable-next-line tailwindcss/no-custom-classname */}
				<div className="dialkit-root" data-theme={theme}>
					{/* eslint-disable-next-line tailwindcss/no-custom-classname */}
					<div className="dialkit-panel-controls flex flex-col gap-px [--dial-radius:0px]">
						{controls?.map((control) => (
							<div key={control.path} data-changed={isInset(insets[control.path as keyof Insets])}>
								<ControlRenderer controls={[control]} panelId={id} values={insets} />
							</div>
						))}
					</div>
				</div>
				<Toggle checked={shown} label="Show" onChange={(checked) => void setShown(checked)} />
			</Rows>
			{styles.length > 0 && <style>{`:root { ${styles.join(" ")} }`}</style>}
			{shown && createPortal(<InsetPreview />, document.body)}
		</>
	);
};
