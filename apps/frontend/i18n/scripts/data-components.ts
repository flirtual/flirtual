// Keeps every data file's Weblate component in the `data` category. Component discovery on
// `flirtual` creates a component for each new English overlay, but at the project's top level.
// Run from the repository root: node apps/frontend/i18n/scripts/data-components.ts [--apply] [--wait <minutes>]
// Without --apply it only reports. With --wait it keeps checking until discovery has created a
// component for every overlay, and exits with an error if some are still missing.

import { readdirSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { fileURLToPath } from "node:url";

import { list, project, request } from "./weblate-api.ts";

interface Component {
	slug: string;
	filemask: string;
	category: string | null;
}

const apply = process.argv.includes("--apply");
const waitIndex = process.argv.indexOf("--wait");
const deadline = Date.now() + (waitIndex === -1 ? 0 : Number(process.argv[waitIndex + 1]) * 60_000);

const content = resolve(dirname(fileURLToPath(import.meta.url)), "../../../../packages/data/content");
const files = readdirSync(content).flatMap((name) => /^([a-z-]+)\.en\.json$/.exec(name)?.[1] ?? []);

const categories = await list<{ slug: string; url: string; category: string | null }>(`projects/${project}/categories/`);
const data = categories.find((category) => category.slug === "data" && !category.category);
if (!data) throw new Error("No top-level `data` category in Weblate");

for (;;) {
	const components = await list<Component>(`projects/${project}/components/`);
	const missing: Array<string> = [];
	for (const file of files) {
		const component = components.find(({ filemask }) => filemask === join("packages/data/content", `${file}.*.json`));
		if (!component) {
			missing.push(file);
			continue;
		}
		if (component.category === data.url) continue;
		console.log(`${apply ? "moving" : "would move"} ${component.slug} into data`);
		if (apply) await request("PATCH", `components/${project}/${component.slug}/`, { category: data.url });
	}
	if (missing.length === 0) break;
	if (Date.now() >= deadline) {
		console.error(`No Weblate component yet for: ${missing.join(", ")}`);
		process.exitCode = 1;
		break;
	}
	console.log(`waiting for discovery: ${missing.join(", ")}`);
	await sleep(30_000);
}
