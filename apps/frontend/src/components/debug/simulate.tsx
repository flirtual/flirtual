import { ControlRenderer, DialStore } from "dialkit";
import { useCallback, useSyncExternalStore } from "react";
import type { FC } from "react";

import { useTheme } from "~/hooks/use-theme";

import { Rows, Section } from "./fields";

type Panel = ReturnType<typeof DialStore.getPanels>[number];

function changedPaths({ id, controls }: Panel) {
	const values = DialStore.getValues(id);
	const defaults = DialStore.getDefaults(id);
	return controls.filter(({ path, type }) => type !== "action" && values[path] !== defaults?.[path]).map(({ path }) => path);
}

const Group: FC<{ panel: Panel }> = ({ panel }) => {
	const { id, name, controls } = panel;
	const [theme] = useTheme();
	const subscribe = useCallback((listener: () => void) => DialStore.subscribe(id, listener), [id]);
	const getValues = () => DialStore.getValues(id);
	const values = useSyncExternalStore(subscribe, getValues, getValues);
	const getChanged = () => changedPaths(panel).join();
	const changed = useSyncExternalStore(subscribe, getChanged, getChanged).split(",").filter(Boolean);

	return (
		<Section nested changed={changed.length > 0} title={name} onReset={() => DialStore.resetValues(id)}>
			<Rows>
				{/* eslint-disable-next-line tailwindcss/no-custom-classname */}
				<div className="dialkit-root" data-theme={theme}>
					{/* eslint-disable-next-line tailwindcss/no-custom-classname */}
					<div className="dialkit-panel-controls flex flex-col gap-px [--dial-radius:0px]">
						{controls.map((control) => (
							<div key={control.path} className="flex flex-col" data-changed={changed.includes(control.path)}>
								<ControlRenderer controls={[control]} panelId={id} values={values} />
							</div>
						))}
					</div>
				</div>
			</Rows>
		</Section>
	);
};

const getPanels = () => DialStore.getPanels("panel");
const subscribePanels = (listener: () => void) => DialStore.subscribeGlobal(listener);

function useAnyChanged(panels: Array<Panel>) {
	const subscribe = useCallback((listener: () => void) => {
		const subscriptions = panels.map(({ id }) => DialStore.subscribe(id, listener));
		return () => subscriptions.forEach((unsubscribe) => unsubscribe());
	}, [panels]);

	const anyChanged = () => panels.some((panel) => changedPaths(panel).length > 0);
	return useSyncExternalStore(subscribe, anyChanged, anyChanged);
}

export const Simulate: FC = () => {
	const panels = useSyncExternalStore(subscribePanels, getPanels, getPanels);
	const anyChanged = useAnyChanged(panels);

	return (
		<Section changed={anyChanged} className="mb-3 ml-4 gap-0 border-l-2 border-white-40 p-0 dark:border-black-50" title="Simulate">
			{panels.map((panel) => <Group key={panel.id} panel={panel} />)}
		</Section>
	);
};
