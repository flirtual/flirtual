import { getStat, listStats } from "@flirtual/api-client";
import type { GetStatResponse } from "@flirtual/api-client";

export type StatFormat = "count" | "percent";

export interface StatDimensionOption {
	value: string;
	label: string;
	description?: string;
	title?: string;
}

export interface StatDimension {
	key: string;
	label: string;
	options: Array<StatDimensionOption>;
}

export interface StatSeries {
	key: string;
	label: string;
}

export interface StatDefinition {
	key: string;
	label: string;
	title: string;
	format: StatFormat;
	// Cohort metrics plot against the date their cohort registered, not the date
	// they were measured, so a cause lands at the same x on every chart.
	x: "cohort_date" | "date";
	// "band" reads its series as [p25, p50, p75] and shades between the outer two.
	chart: "band" | "line";
	series: Array<StatSeries>;
	// A template when `dimensions` is present, e.g. "mutual_{kinds}_{segment}".
	name: string;
	dimensions?: Array<StatDimension>;
}

// `index.json` as the analytics job writes it; the API serves it untyped.
export interface StatIndex {
	updated_at: string;
	stats: Array<StatDefinition>;
}

export type StatData = GetStatResponse;
export type StatRow = StatData["rows"][number];

export function statName(
	{ name, dimensions }: StatDefinition,
	selection: Record<string, string>
) {
	if (!dimensions) return name;

	return dimensions.reduce(
		(name, { key }) => name.replace(`{${key}}`, selection[key] ?? ""),
		name
	);
}

export const Stats = {
	async index(signal?: AbortSignal) {
		const { data } = await listStats({ signal });
		return data as unknown as StatIndex;
	},

	async get(name: string, signal?: AbortSignal) {
		const { data } = await getStat({ path: { name }, signal });
		return data;
	},

	// The bucket has no public url, so the file is rebuilt from the series and handed to the
	// browser as an object url rather than linked directly.
	async download(name: string) {
		const { columns, rows } = await this.get(name);
		const csv = [columns, ...rows].map((row) => row.map((value) => value ?? "").join(",")).join("\n");
		const url = URL.createObjectURL(new Blob([csv], { type: "text/csv" }));

		const anchor = document.createElement("a");
		anchor.href = url;
		anchor.download = `${name}.csv`;
		anchor.click();

		URL.revokeObjectURL(url);
	}
};
