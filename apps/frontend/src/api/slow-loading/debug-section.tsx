import type { FC } from "react";

import { Rows, Section, Toggle } from "~/components/debug/fields";

import workerUrl from "./worker?worker&url";

async function setSlowLoading(slow: boolean) {
	const registrations = await navigator.serviceWorker.getRegistrations();
	await Promise.all(registrations.map((registration) => registration.unregister()));

	if (slow) {
		await navigator.serviceWorker.register(workerUrl, { scope: "/", type: "module" });
		await navigator.serviceWorker.ready;
	}

	location.reload();
}

export const NetworkDebugSection: FC = () => "serviceWorker" in navigator && (
	<Section title="Network">
		<Rows>
			<Toggle checked={!!navigator.serviceWorker.controller} label="Slow loading" onChange={(checked) => void setSlowLoading(checked)} />
		</Rows>
	</Section>
);
