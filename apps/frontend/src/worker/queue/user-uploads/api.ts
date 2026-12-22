import { configureApiClient, recordImageVariants } from "@flirtual/api-client";

import { apiUrl, imageAccessToken } from "./environment";

// The worker calls the API as the media pipeline, not as a signed-in person.
configureApiClient({
	origin: new URL(apiUrl).origin,
	token: imageAccessToken
});

export async function updateVariants(payload: {
	originalFile: string;
	externalId: string;
	blurId: string;
	blurhash: string | null;
}): Promise<void> {
	await recordImageVariants({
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
