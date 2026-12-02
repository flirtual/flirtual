import { env } from "cloudflare:workers";

import { bucketUploadsOrigin } from "./environment";
import { stripPngText } from "./metadata";

export interface Variant {
	bytes: Uint8Array<ArrayBuffer>;
	contentType: string;
}

export interface Resize {
	fit: "cover" | "scale-down";
	width: number;
	height: number;
	blur?: number;
	trim?: { right: number };
}

export interface Original {
	width: () => Promise<number>;
	resize: (options: Resize) => Promise<Variant>;
}

export async function transform(input: ReadableStream<Uint8Array>, options: ImageTransform): Promise<Variant> {
	const result = await env.IMAGES
		.input(input)
		.transform(options)
		.output({ format: "image/webp", quality: 90 });

	return { bytes: new Uint8Array(await result.response().arrayBuffer()), contentType: result.contentType() };
}

export function fromBucket(key: string, contentType: string): Original {
	const open = async () => {
		const object = await env.SOURCE_BUCKET.get(key);
		if (!object) throw new Error(`${key} is gone`);

		return contentType === "image/png" ? stripPngText(object.body) : object.body;
	};

	return {
		width: async () => {
			const info = await env.IMAGES.info(await open());
			if (!("width" in info)) throw new Error(`${key} has no width`);

			return info.width;
		},
		resize: async (options) => transform(await open(), options)
	};
}

export function fromTransformations(key: string): Original {
	const request = async (options: Array<string>) => {
		const url = new URL(`/cdn-cgi/image/${options.join(",")}/${encodeURIComponent(key)}`, bucketUploadsOrigin);
		const response = await fetch(url, { headers: { accept: "image/webp" } });

		const code = response.headers.get("cf-resized")?.match(/err=(\d+)/)?.[1];
		if (!response.ok || code) {
			throw Object.assign(new Error(`Transforming ${key} failed: ${response.status}`), { code: Number(code) });
		}

		return response;
	};

	return {
		width: async () => {
			const { width, original } = await (await request(["format=json"])).json<{ width?: number; original?: { width?: number } }>();
			const result = original?.width ?? width;
			if (!result) throw new Error(`${key} has no width`);

			return result;
		},
		resize: async ({ trim, ...options }) => {
			const response = await request([
				...(trim ? [`trim=0;${trim.right};0;0`] : []),
				...Object.entries(options).map(([name, value]) => `${name}=${value}`),
				"format=webp",
				"quality=90",
				"metadata=none"
			]);

			const contentType = response.headers.get("content-type");
			if (!contentType?.startsWith("image/")) throw new Error(`Transforming ${key} returned ${contentType}`);

			return { bytes: new Uint8Array(await response.arrayBuffer()), contentType };
		}
	};
}
