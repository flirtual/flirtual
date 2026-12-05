import { recordImageVariants } from "@flirtual/api-client";
import { createClient, createConfig } from "@flirtual/api-client/client";

import { apiUrl, imageAccessToken } from "./environment";

// The worker calls the API as the media pipeline, not as a signed-in person.
const client = createClient(createConfig({
	baseUrl: new URL(apiUrl).origin,
	headers: { authorization: `Bearer ${imageAccessToken}` },
	throwOnError: true
}));

export async function updateVariants(payload: {
	originalFile: string;
	externalId: string;
	blurId: string;
	blurhash: string | null;
}): Promise<void> {
	await recordImageVariants({
		client,
		body: {
			original_file: payload.originalFile,
			external_id: payload.externalId,
			blur_id: payload.blurId,
			blur_hash: payload.blurhash
		}
	}).catch((reason: unknown) => {
		throw new Error(`API refused the variants of ${payload.originalFile}`, { cause: reason });
	});
}
