// Drafts, and for ja and ko reviews, a planned /translate run through the Claude API instead of
// Claude Code subagents: the same agent instructions, bundle, validator, accept and review steps;
// only the transport and billing differ. Reads the API key from ANTHROPIC_API_KEY, and uses the
// newest Fable and Opus models the key can reach. Run from apps/frontend:
//   node i18n/scripts/translate-api.ts --show-models
//   node i18n/scripts/translate-api.ts --name <run> [--locales ja,ko] [--max-spend 20]
//     [--prices <file>] [--parallel 3] [--effort high]
// Spend is computed from each response's usage and the prices file (default
// .staging/translate/<run>/prices.json): per model name as the pricing page writes it ("Claude Opus
// 5.5"), USD per million tokens for input, output, cacheWrite5m, cacheWrite1h and cacheRead. A model
// missing from it is charged at the file's highest prices. With --max-spend (USD), no new request
// starts once the run has spent that much; requests in flight still finish. Rerunning picks up where
// it stopped: batches with output are skipped.

import { execFileSync } from "node:child_process";
import { appendFileSync, existsSync, mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

import Anthropic from "@anthropic-ai/sdk";

import type { TargetLocale } from "./common.ts";
import { localesFlag, parseArguments, readJson, root, runDirectory, staging } from "./common.ts";

type Effort = "high" | "low" | "max" | "medium" | "xhigh";

interface Price {
	input: number;
	output: number;
	cacheWrite5m: number;
	cacheWrite1h: number;
	cacheRead: number;
}

const { flags } = parseArguments(process.argv.slice(2));
if (!process.env.ANTHROPIC_API_KEY) throw new Error("ANTHROPIC_API_KEY isn't set");
const client = new Anthropic({ apiKey: process.env.ANTHROPIC_API_KEY });

const listed: Array<{ id: string; display_name: string; created_at: string }> = [];
for await (const model of client.models.list()) listed.push(model);
const displayName = new Map(listed.map((model) => [model.id, model.display_name]));

function latest(family: "fable" | "opus") {
	const pattern = new RegExp(`^claude-${family}-\\d+(?:-\\d+)?$`);
	const [newest] = listed.filter(({ id }) => pattern.test(id)).sort((a, b) => b.created_at.localeCompare(a.created_at));
	if (!newest) throw new Error(`No Claude ${family} model is available to this API key`);
	return newest;
}

// As the skill assigns them: Fable drafts and reviews ja and ko, Opus drafts the rest.
const fable = latest("fable");
const opus = latest("opus");
const reviewed = new Set<TargetLocale>(["ja", "ko"]);
const modelFor = (locale: TargetLocale) => reviewed.has(locale) ? fable.id : opus.id;

if (flags["show-models"] === true) {
	console.log(`ja, ko (draft and review): ${fable.display_name} (${fable.id})`);
	console.log(`other locales (draft): ${opus.display_name} (${opus.id})`);
	process.exit();
}

if (typeof flags.name !== "string") throw new Error("--name <run> is required");
const name = flags.name;
const locales = localesFlag(flags.locales);
const parallel = Number(flags.parallel ?? 3);
const effort = (typeof flags.effort === "string" ? flags.effort : "high") as Effort;
const maxSpend = typeof flags["max-spend"] === "string" ? Number(flags["max-spend"]) : Infinity;
const maxFixRounds = 2;

const pricesPath = typeof flags.prices === "string" ? flags.prices : join(staging, "translate", name, "prices.json");
if (!existsSync(pricesPath)) throw new Error(`No prices at ${pricesPath}: write them from the pricing page first`);
const prices = readJson<Record<string, Price>>(pricesPath);
for (const model of [fable, opus]) {
	if (!prices[model.display_name]) throw new Error(`${pricesPath} has no prices for ${model.display_name}`);
}
const highest = Object.fromEntries((["input", "output", "cacheWrite5m", "cacheWrite1h", "cacheRead"] as const)
	.map((field) => [field, Math.max(...Object.values(prices).map((price) => price[field]))])) as unknown as Price;
const unpriced = new Set<string>();

function priceFor(served: string) {
	const price = prices[displayName.get(served) ?? served];
	if (price) return price;
	if (!unpriced.has(served)) console.warn(`${served} has no prices; charging it at the highest in ${pricesPath}`);
	unpriced.add(served);
	return highest;
}

const agents = join(root, "../../.agents/skills/translate/agents");
let spent = 0;
const underLimit = () => spent < maxSpend;

function instructions(agent: string, reply: string) {
	const body = readFileSync(join(agents, `${agent}.md`), "utf8").replace(/^---[\s\S]*?---\n/, "");
	return `${body}

## How this run differs

You're called through the API without tools. The bundle is above and the batch is in the message, so
you don't read files, and you can't run the validator yourself. Where the bundle points at the current
translations, use the current short UI strings included above instead. ${reply}`;
}

const translatorInstructions = instructions("translator", "Reply with only the output JSON object (no code fence, no commentary). The maintainer's tooling validates it with the same validator and, if anything fails, sends the errors back for you to fix.");
const reviewerInstructions = instructions("translation-reviewer", "Reply with only the output JSON object described above (no code fence, no commentary). The maintainer's tooling validates your suggestions; any that fail are dropped.");

// Short app strings in their current translation, so quoted UI labels can match without tools.
function currentLabels(locale: TargetLocale) {
	const lines: Array<string> = [];
	const walk = (value: unknown, path: Array<string>) => {
		if (typeof value === "string") {
			if (value.length <= 200) lines.push(`- \`${path.join(".")}\`: ${JSON.stringify(value)}`);
		}
		else if (value && typeof value === "object") {
			for (const [key, child] of Object.entries(value)) walk(child, [...path, key]);
		}
	};
	walk(JSON.parse(readFileSync(join(root, "messages", `${locale}.json`), "utf8")), []);
	return `# Current short UI strings (${locale})\n\nLargely unreviewed machine output: only for matching a label a string quotes or names, never for style.\n\n${lines.join("\n")}`;
}

function cost(usage: Anthropic.Beta.BetaUsage, served: string) {
	const price = priceFor(served);
	const write1h = usage.cache_creation?.ephemeral_1h_input_tokens ?? 0;
	const write5m = (usage.cache_creation_input_tokens ?? 0) - write1h;
	return (usage.input_tokens * price.input
		+ usage.output_tokens * price.output
		+ (usage.cache_read_input_tokens ?? 0) * price.cacheRead
		+ write5m * price.cacheWrite5m
		+ write1h * price.cacheWrite1h) / 1e6;
}

async function ask(locale: TargetLocale, label: string, system: Array<Anthropic.Beta.BetaTextBlockParam>, messages: Array<Anthropic.Beta.BetaMessageParam>) {
	if (!underLimit()) throw new Error(`spend limit $${maxSpend} reached`);
	const model = modelFor(locale);
	const message = await client.beta.messages.stream({
		model,
		max_tokens: 64000,
		betas: ["server-side-fallback-2026-07-01"],
		fallbacks: "default",
		output_config: { effort },
		system,
		messages
	}).finalMessage();

	const spend = cost(message.usage, message.model);
	spent += spend;
	appendFileSync(join(runDirectory(name, locale), "usage.jsonl"), `${JSON.stringify({ at: new Date().toISOString(), label, model: message.model, effort, usage: message.usage, cost: spend })}\n`);
	if (!message.model.startsWith(model)) console.warn(`${label}: served by ${message.model}`);
	if (message.stop_reason === "refusal") {
		const category = message.stop_details?.type === "refusal" ? message.stop_details.category : null;
		throw new Error(`${label}: refused (${category ?? "no category"})`);
	}
	if (message.stop_reason === "max_tokens") throw new Error(`${label}: hit max_tokens`);
	return { message, spend };
}

function parseOutput<T>(message: Anthropic.Beta.BetaMessage) {
	const text = message.content
		.filter((block): block is Anthropic.Beta.BetaTextBlock => block.type === "text")
		.map((block) => block.text)
		.join("")
		.trim()
		.replace(/^```(?:json)?\s*/, "")
		.replace(/\s*```$/, "");
	return JSON.parse(text) as T;
}

function validate(path: string, locale: TargetLocale) {
	try {
		execFileSync("node", ["i18n/scripts/validate.ts", path, "--locale", locale], { cwd: root, encoding: "utf8", stdio: "pipe" });
		return { ok: true, report: "" };
	}
	catch (reason) {
		const { stdout, stderr } = reason as { stdout: string; stderr: string };
		return { ok: false, report: `${stdout}${stderr}`.trim() };
	}
}

function script(...command: Array<string>) {
	return execFileSync("node", ["i18n/scripts/translate.ts", ...command, "--name", name], { cwd: root, encoding: "utf8" }).trim();
}

function isLong(directory: string, batch: string) {
	const items = JSON.parse(readFileSync(join(directory, "batches", `${batch}.json`), "utf8")) as Array<{ id: string }>;
	return items.some(({ id }) => /^[^:]+:(?:legal|news|guidelines_body)/.test(id));
}

async function translateBatch(locale: TargetLocale, directory: string, batch: string, system: Array<Anthropic.Beta.BetaTextBlockParam>) {
	const batchText = readFileSync(join(directory, "batches", `${batch}.json`), "utf8");
	const expected = (JSON.parse(batchText) as Array<{ id: string }>).map(({ id }) => id);
	const messages: Array<Anthropic.Beta.BetaMessageParam> = [{ role: "user", content: `Locale: ${locale}. Batch ${batch}:\n\n${batchText}` }];
	const outPath = join(directory, "out", `${batch}.json`);
	mkdirSync(join(directory, "out"), { recursive: true });

	for (let round = 0; round <= maxFixRounds; round++) {
		const { message, spend } = await ask(locale, `${locale}/${batch}`, system, messages);
		messages.push({ role: "assistant", content: message.content });

		let output;
		try {
			output = parseOutput<{ translations: Record<string, unknown> }>(message);
		}
		catch (reason) {
			messages.push({ role: "user", content: `That wasn't valid JSON (${(reason as Error).message}). Reply with only the JSON object.` });
			continue;
		}

		const missing = expected.filter((id) => !(id in output.translations));
		writeFileSync(outPath, `${JSON.stringify(output, null, "\t")}\n`);
		const { ok, report } = validate(outPath, locale);
		console.log(`${locale}/${batch} round ${round}: ${ok ? "valid" : "validator errors"}${missing.length ? `, ${missing.length} missing` : ""}, $${spend.toFixed(2)} (run $${spent.toFixed(2)})`);
		if ((ok && missing.length === 0) || round === maxFixRounds) break;
		messages.push({
			role: "user",
			content: [
				missing.length ? `Missing ids: ${missing.join(", ")}.` : "",
				ok ? "" : `Validator output:\n\n${report}`,
				"Fix every ✗ error (and real ! warnings) and reply with the full corrected JSON object for the whole batch."
			].filter(Boolean).join("\n\n")
		});
	}

	if (!existsSync(outPath)) {
		console.error(`${locale}/${batch}: no usable output after ${maxFixRounds + 1} rounds`);
		return false;
	}
	console.log(script("accept", "--locale", locale, "--batch", batch, "--file", outPath));
	return true;
}

// The reviewer sees only the translations, never the translator's rationale.
async function reviewBatch(locale: TargetLocale, directory: string, batch: string, system: Array<Anthropic.Beta.BetaTextBlockParam>) {
	const batchText = readFileSync(join(directory, "batches", `${batch}.json`), "utf8");
	const { translations } = JSON.parse(readFileSync(join(directory, "out", `${batch}.json`), "utf8")) as { translations: Record<string, unknown> };
	const expected = Object.keys(translations);
	const messages: Array<Anthropic.Beta.BetaMessageParam> = [{
		role: "user",
		content: `Locale: ${locale}. Batch ${batch}:\n\n${batchText}\n\nDrafts to review (machine drafts):\n\n${JSON.stringify({ translations }, null, "\t")}`
	}];
	const reviewPath = join(directory, "review", `${batch}.json`);
	mkdirSync(join(directory, "review"), { recursive: true });

	for (let round = 0; round <= 1; round++) {
		const { message, spend } = await ask(locale, `${locale}/${batch} review`, system, messages);
		messages.push({ role: "assistant", content: message.content });
		let output;
		try {
			output = parseOutput<{ reviews: Record<string, { verdict: string }> }>(message);
		}
		catch (reason) {
			messages.push({ role: "user", content: `That wasn't valid JSON (${(reason as Error).message}). Reply with only the JSON object.` });
			continue;
		}
		const missing = expected.filter((id) => !(id in output.reviews));
		const verdicts = Object.values(output.reviews).reduce<Record<string, number>>((counts, { verdict }) => ({ ...counts, [verdict]: (counts[verdict] ?? 0) + 1 }), {});
		console.log(`${locale}/${batch} review round ${round}: ${JSON.stringify(verdicts)}${missing.length ? `, ${missing.length} missing` : ""}, $${spend.toFixed(2)} (run $${spent.toFixed(2)})`);
		if (missing.length && round === 0) {
			messages.push({ role: "user", content: `Missing ids: ${missing.join(", ")}. Reply with the full JSON object covering every id.` });
			continue;
		}
		writeFileSync(reviewPath, `${JSON.stringify(output, null, "\t")}\n`);
		console.log(script("review", "--locale", locale, "--file", reviewPath));
		return;
	}
	console.error(`${locale}/${batch} review: no usable output`);
}

async function guarded(label: string, task: () => Promise<unknown>) {
	try {
		await task();
	}
	catch (reason) {
		console.error(`${label}: ${(reason as Error).message}`);
	}
}

async function pool(tasks: Array<() => Promise<void>>) {
	let next = 0;
	await Promise.all(Array.from({ length: parallel }, async () => {
		while (next < tasks.length && underLimit()) await tasks[next++]!();
	}));
}

async function translateLocale(locale: TargetLocale) {
	const directory = runDirectory(name, locale);
	if (!existsSync(join(directory, "batches"))) return;
	const batches = readdirSync(join(directory, "batches")).map((file) => file.replace(".json", "")).sort();
	const translated = (batch: string) => existsSync(join(directory, "out", `${batch}.json`));
	const isReviewed = (batch: string) => existsSync(join(directory, "review", `${batch}.json`));
	const review = reviewed.has(locale);

	// The bundle comes first so translation and review share one cached prefix.
	const shared: Array<Anthropic.Beta.BetaTextBlockParam> = [
		{ type: "text", text: readFileSync(join(directory, "bundle.md"), "utf8") },
		{ type: "text", text: currentLabels(locale), cache_control: { type: "ephemeral", ttl: "1h" } }
	];
	const translator: Array<Anthropic.Beta.BetaTextBlockParam> = [...shared, { type: "text", text: translatorInstructions, cache_control: { type: "ephemeral", ttl: "1h" } }];
	const reviewer: Array<Anthropic.Beta.BetaTextBlockParam> = [...shared, { type: "text", text: reviewerInstructions, cache_control: { type: "ephemeral", ttl: "1h" } }];

	const reviewTask = (batch: string) => async () => {
		await guarded(`${locale}/${batch} review`, () => reviewBatch(locale, directory, batch, reviewer));
	};
	const translateTask = (batch: string, system: () => Array<Anthropic.Beta.BetaTextBlockParam>) => async () => {
		let ok = false;
		await guarded(`${locale}/${batch}`, async () => {
			ok = await translateBatch(locale, directory, batch, system());
		});
		if (ok && review && underLimit()) await reviewTask(batch)();
	};

	const backlog = review ? batches.filter((batch) => translated(batch) && !isReviewed(batch)) : [];
	const pending = batches.filter((batch) => !translated(batch));
	// UI first; long-form pages last and one at a time, with the staged UI drafts so quoted labels match.
	const ui = pending.filter((batch) => !isLong(directory, batch));
	const long = pending.filter((batch) => isLong(directory, batch));
	console.log(`${locale}: ${backlog.length} to review, ${ui.length} UI and ${long.length} long-form batches to translate`);

	await pool([...backlog.map(reviewTask), ...ui.map((batch) => translateTask(batch, () => translator))]);
	const draftsPath = join(directory, "drafts.json");
	for (const batch of long) {
		if (!underLimit()) return;
		await translateTask(batch, () => [
			...translator,
			{ type: "text", text: `# Staged UI drafts for ${locale}\n\nUI labels you quote must match these drafts, or the current string above where there's no draft.\n\n${existsSync(draftsPath) ? readFileSync(draftsPath, "utf8") : "{}"}` }
		])();
	}
}

const results = await Promise.allSettled(locales.map((locale) => translateLocale(locale)));
for (const [index, result] of results.entries()) {
	if (result.status === "rejected") console.error(`${locales[index]}: ${(result.reason as Error).message}`);
}
console.log(`Spent $${spent.toFixed(2)} this run${Number.isFinite(maxSpend) ? ` (limit $${maxSpend})` : ""}.`);
