import type { RecordImageVariantsData } from "~/generated/api/types.gen";

import { apiUrl, imageAccessToken } from "./environment";

// Plain fetch rather than the generated SDK, whose client configuration belongs to the app.
export async function updateVariants(payload: {
	originalFile: string;
	externalId: string;
	blurId: string;
	blurhash: string | null;
}): Promise<void> {
	const body: RecordImageVariantsData["body"] = {
		original_file: payload.originalFile,
		external_id: payload.externalId,
		blur_id: payload.blurId,
		blur_hash: payload.blurhash
	};

	const response = await fetch(new URL("/api/rest/images/variants", apiUrl), {
		method: "post",
		headers: {
			authorization: `Bearer ${imageAccessToken}`,
			"content-type": "application/json"
		},
		body: JSON.stringify(body)
	});

	if (!response.ok)
		throw new Error(`API returned ${response.status} for ${payload.originalFile}`, { cause: response });
}
