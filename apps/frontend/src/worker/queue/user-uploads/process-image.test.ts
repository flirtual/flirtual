import { env } from "cloudflare:workers";
import { afterEach, beforeEach, expect, it, vi } from "vitest";

import { updateVariants } from "./api";
import { processImage } from "./process-image";

vi.mock("./api", () => ({ updateVariants: vi.fn() }));
// Local Images output has no RGBA, and streams without a length R2 rejects.
vi.mock("./blurhash", () => ({ computeBlurhash: async () => "blurhash" }));

// A 1×1 PNG.
const png = Uint8Array.from(
	atob("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="),
	(character) => character.charCodeAt(0)
);

// A WebP with an EXIF chunk.
const webp = Uint8Array.from("RIFF\x18\0\0\0WEBPEXIF\x02\0\0\0MMVP8 \x02\0\0\0\x01\x02", (character) => character.charCodeAt(0));

async function variants() {
	return (await env.DESTINATION_BUCKET.list()).objects.map(({ key }) => key).sort();
}

const transforms: Array<{ input: ReadableStream<Uint8Array>; options: ImageTransform }> = [];

async function bytes(stream: ReadableStream<Uint8Array>) {
	return new Uint8Array(await new Response(stream).arrayBuffer());
}

function transformed() {
	return new Response(webp, { headers: { "content-type": "image/webp" } });
}

beforeEach(async () => {
	transforms.length = 0;
	vi.spyOn(env.IMAGES, "input").mockImplementation((input) => ({
		transform: (options: ImageTransform) => {
			transforms.push({ input: input as ReadableStream<Uint8Array>, options });
			return {
				output: async () => ({
					image: () => new Response(webp).body!,
					contentType: () => "image/webp",
					response: () => new Response(webp)
				})
			};
		}
	}) as unknown as ImageTransformer);
	await env.SOURCE_BUCKET.put("upload", png, { httpMetadata: { contentType: "image/png" } });
});

afterEach(async () => {
	await env.DESTINATION_BUCKET.delete(await variants());
	vi.mocked(updateVariants).mockReset();
	vi.restoreAllMocks();
});

it("deletes the variants it wrote when the API turns them down", async () => {
	vi.mocked(updateVariants).mockRejectedValue(new Error("API returned 401"));

	await expect(processImage("upload")).rejects.toThrow("API returned 401");

	expect(await variants()).toEqual([]);
});

it("keeps the variants once the API has them", async () => {
	vi.mocked(updateVariants).mockResolvedValue();

	await processImage("upload");

	const { externalId, blurId } = vi.mocked(updateVariants).mock.calls[0]![0];
	expect(await variants()).toEqual(
		[
			`${blurId}/blur`,
			`${externalId}/full`,
			`${externalId}/icon`,
			`${externalId}/profile`,
			`${externalId}/thumb`
		].sort()
	);
});

it("makes full and profile from the original, and the rest from profile", async () => {
	vi.mocked(updateVariants).mockResolvedValue();

	await processImage("upload");

	const inputs = await Promise.all(transforms.map(async ({ input, options }) => [options.width, await bytes(input)] as const));
	expect(inputs.filter(([width]) => width === 1920 || width === 1008).map(([, input]) => input)).toEqual([png, png]);
	expect(inputs.filter(([width]) => width! < 1008).map(([, input]) => input)).toEqual([webp, webp, webp]);
});

it("strips metadata from the variants it writes", async () => {
	vi.mocked(updateVariants).mockResolvedValue();

	await processImage("upload");

	const { externalId } = vi.mocked(updateVariants).mock.calls[0]![0];
	const variant = await (await env.DESTINATION_BUCKET.get(`${externalId}/full`))!.text();
	expect(variant).toContain("VP8 ");
	expect(variant).not.toContain("EXIF");
});

it("crops side-by-side stereo to the left eye", async () => {
	vi.mocked(updateVariants).mockResolvedValue();
	vi.spyOn(env.IMAGES, "info").mockResolvedValue({ format: "image/png", fileSize: png.length, width: 201, height: 100 });
	await env.SOURCE_BUCKET.put("stereo", png, { httpMetadata: { contentType: "image/png" }, customMetadata: { stereo: "sbs" } });

	await processImage("stereo");

	expect(transforms.map(({ options }) => [options.width, options.trim])).toEqual([
		[1920, { right: 101 }],
		[1008, { right: 101 }],
		[160, undefined],
		[64, undefined],
		[64, undefined]
	]);
});

it("uses Image Transformations for originals too large for the Images binding", async () => {
	vi.mocked(updateVariants).mockResolvedValue();
	const fetch = vi.spyOn(globalThis, "fetch").mockImplementation(async () => transformed());
	await env.SOURCE_BUCKET.put("large upload", new Uint8Array(20_000_001), { httpMetadata: { contentType: "image/png" } });

	await processImage("large upload");

	expect(fetch.mock.calls.map(([url]) => String(url).replace(/^.*\/cdn-cgi\/image\//, ""))).toEqual([
		"fit=scale-down,width=1920,height=1920,format=webp,quality=90,metadata=none/large%20upload",
		"fit=cover,width=1008,height=1008,format=webp,quality=90,metadata=none/large%20upload"
	]);
	expect(transforms.map(({ options }) => options.width)).toEqual([160, 64, 64]);
	expect(await variants()).toHaveLength(5);
});

it("crops oversized stereo with Image Transformations", async () => {
	vi.mocked(updateVariants).mockResolvedValue();
	const fetch = vi.spyOn(globalThis, "fetch").mockImplementation(async (url) =>
		String(url).includes("format=json")
			? Response.json({ width: 7680, height: 4320, original: { width: 7680, height: 4320 } })
			: transformed());
	await env.SOURCE_BUCKET.put("large stereo", new Uint8Array(20_000_001), { httpMetadata: { contentType: "image/png" }, customMetadata: { stereo: "sbs" } });

	await processImage("large stereo");

	const resizes = fetch.mock.calls.map(([url]) => String(url)).filter((url) => !url.includes("format=json"));
	expect(resizes).toHaveLength(2);
	for (const url of resizes) expect(url).toContain("/cdn-cgi/image/trim=0;3840;0;0,fit=");
});

it("passes on Image Transformations error codes", async () => {
	vi.spyOn(globalThis, "fetch").mockImplementation(async () =>
		new Response("undecodable", { status: 422, headers: { "cf-resized": "err=9516" } }));
	await env.SOURCE_BUCKET.put("large upload", new Uint8Array(20_000_001), { httpMetadata: { contentType: "image/png" } });

	await expect(processImage("large upload")).rejects.toMatchObject({ code: 9516 });
});
