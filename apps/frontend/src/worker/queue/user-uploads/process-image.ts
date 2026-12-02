/* eslint-disable no-console */
import { env } from "cloudflare:workers";

import { updateVariants } from "./api";
import { computeBlurhash } from "./blurhash";
import { bucketUploadsOrigin } from "./environment";
import { stripWebpMetadata } from "./metadata";
import { fromBucket, fromTransformations, transform } from "./original";
import type { Variant } from "./original";
import { fullVariant, profileVariant, profileVariants, supportedTypes } from "./variants";

const imagesInputLimit = 20_000_000;

export async function processImage(key: string): Promise<void> {
	const originalUrl = new URL(key, bucketUploadsOrigin).href;

	const head = await env.SOURCE_BUCKET.head(key);

	if (!head?.httpMetadata?.contentType) return;
	const { size, httpMetadata: { contentType }, customMetadata } = head;

	if (!supportedTypes.includes(contentType)) {
		console.log(`Skipping ${originalUrl} due to unsupported type ${contentType}`);
		return;
	}

	const externalId = crypto.randomUUID();
	const blurId = crypto.randomUUID();

	console.log(`${originalUrl} → ${JSON.stringify({ externalId, blurId, contentType, size })}`);

	const original = size > imagesInputLimit
		? fromTransformations(key)
		: fromBucket(key, contentType);

	const written: Array<string> = [];

	const put = async (name: string, { bytes, contentType }: Variant) => {
		const destinationKey = `${name === "blur" ? blurId : externalId}/${name}`;

		await env.DESTINATION_BUCKET.put(destinationKey, stripWebpMetadata(bytes), {
			httpMetadata: {
				contentType,
				cacheControl: "public, max-age=31536000, immutable"
			}
		});
		written.push(destinationKey);
	};

	try {
		const width = customMetadata?.stereo === "sbs" ? await original.width() : undefined;
		const trim = width ? { right: width - Math.floor(width / 2) } : undefined;

		const { name: fullName, ...fullOptions } = fullVariant;
		const { name: profileName, ...profileOptions } = profileVariant;

		const [full, profile] = await Promise.all([
			original.resize({ ...fullOptions, trim }),
			original.resize({ ...profileOptions, trim })
		]);

		const [blurhash] = await Promise.all([
			computeBlurhash(new Blob([profile.bytes]).stream()),
			put(fullName, full),
			put(profileName, profile),
			...profileVariants.map(async ({ name, ...options }) =>
				put(name, await transform(new Blob([profile.bytes]).stream(), options)))
		]);

		await updateVariants({ originalFile: key, externalId, blurId, blurhash });
	}
	catch (reason) {
		if (written.length) await env.DESTINATION_BUCKET.delete(written);
		throw reason;
	}
}
