import { encode } from "blurhash";
import invariant from "tiny-invariant";
import type { OutputFormat } from "vite-imagetools";

const size = 64;

// `?as=blurhash` imports a photo's BlurHash, encoded as uploads are
// (src/worker/queue/user-uploads/blurhash.ts).
export const blurhashFormat: OutputFormat = () => async ([photo]) => {
	invariant(photo, "No photo to encode as a BlurHash");

	const pixels = await photo.image.clone().resize(size, size, { fit: "cover" }).ensureAlpha().raw().toBuffer();
	return encode(new Uint8ClampedArray(pixels), size, size, 4, 4);
};
