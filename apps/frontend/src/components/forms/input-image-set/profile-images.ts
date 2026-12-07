import { setProfileImages } from "@flirtual/api-client";
import type { ProfileImage } from "~/api/user/profile/images";
import { urls } from "~/urls";

import type { ImageSetValue } from "./component";

// A profile image as the image set shows it.
export function imageSetValue(image: ProfileImage): ImageSetValue {
	return {
		id: image.id,
		src: urls.image(image),
		fullSrc: urls.image(image, "full"),
		blurHash: image.blur_hash ?? undefined,
		authorId: image.author_id ?? undefined,
		authorName: image.author_name ?? undefined,
		worldId: image.world_id ?? undefined,
		worldName: image.world_name ?? undefined
	};
}

// Saves the image set as the user's profile images, in its order. An empty set
// changes nothing, since a profile keeps at least one image.
export async function saveProfileImages(userId: string, images: Array<ImageSetValue>) {
	if (images.length === 0) return;

	await setProfileImages({
		path: { profile_id: userId },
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
