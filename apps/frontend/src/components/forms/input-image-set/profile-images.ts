import { setProfileImages } from "@flirtual/api-client";

import type { ImageSetValue } from "./component";

// Saves the image set as the signed-in user's profile images, in its order. An empty set
// changes nothing, since a profile keeps at least one image.
export async function saveProfileImages(images: Array<ImageSetValue>) {
	if (images.length === 0) return;

	await setProfileImages({
		body: {
			images: images.map((image) => image.uploaded
				? {
						original_file: image.id,
						stereo: image.stereo,
						author_id: image.authorId,
						author_name: image.authorName,
						world_id: image.worldId,
						world_name: image.worldName
					}
				: { id: image.id })
		}
	});
}
