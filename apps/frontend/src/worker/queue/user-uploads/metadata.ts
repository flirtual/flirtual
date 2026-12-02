const signature = [137, 80, 78, 71, 13, 10, 26, 10];
const textChunks = new Set(["tEXt", "iTXt", "zTXt"]);
const headerLimit = 1 << 20;

function concat(...parts: Array<Uint8Array>): Uint8Array<ArrayBuffer> {
	const result = new Uint8Array(parts.reduce((length, part) => length + part.length, 0));
	let offset = 0;
	for (const part of parts) {
		result.set(part, offset);
		offset += part.length;
	}
	return result;
}

export function stripPngText(source: ReadableStream<Uint8Array>): ReadableStream<Uint8Array> {
	const reader = source.getReader();
	let buffer = new Uint8Array(0);

	async function fill(length: number): Promise<boolean> {
		while (buffer.length < length) {
			const { done, value } = await reader.read();
			if (done) return false;
			buffer = concat(buffer, value);
		}
		return true;
	}

	async function strip(): Promise<void> {
		if (!await fill(signature.length) || signature.some((byte, index) => buffer[index] !== byte)) return;

		let offset = signature.length;
		while (offset < headerLimit && await fill(offset + 8)) {
			const length = new DataView(buffer.buffer, buffer.byteOffset, buffer.byteLength).getUint32(offset);
			const type = String.fromCharCode(...buffer.subarray(offset + 4, offset + 8));
			if (type === "IDAT") return;

			const end = offset + length + 12;
			if (!textChunks.has(type)) {
				offset = end;
				continue;
			}

			if (!await fill(end)) return;
			buffer = concat(buffer.subarray(0, offset), buffer.subarray(end));
		}
	}

	let stripped = false;

	return new ReadableStream({
		async pull(controller) {
			if (!stripped) {
				stripped = true;
				await strip();
				if (buffer.length) return controller.enqueue(buffer);
			}

			const { done, value } = await reader.read();
			if (done) controller.close();
			else controller.enqueue(value);
		},
		cancel: (reason) => reader.cancel(reason)
	});
}

const webpMetadataChunks = new Set(["EXIF", "XMP "]);
const webpMetadataFlags = 0x08 | 0x04;

export function stripWebpMetadata(bytes: Uint8Array): Uint8Array {
	const fourCC = (offset: number) => String.fromCharCode(...bytes.subarray(offset, offset + 4));
	if (bytes.length < 12 || fourCC(0) !== "RIFF" || fourCC(8) !== "WEBP") return bytes;

	const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
	const kept: Array<Uint8Array> = [];
	let stripped = false;

	for (let offset = 12; offset + 8 <= bytes.length;) {
		const size = view.getUint32(offset + 4, true);
		const end = Math.min(offset + 8 + size + (size & 1), bytes.length);
		if (webpMetadataChunks.has(fourCC(offset))) stripped = true;
		else kept.push(bytes.subarray(offset, end));
		offset = end;
	}

	if (!stripped) return bytes;

	const result = concat(bytes.subarray(0, 12), ...kept);
	new DataView(result.buffer).setUint32(4, result.length - 8, true);
	if (String.fromCharCode(...result.subarray(12, 16)) === "VP8X") result[20] &= ~webpMetadataFlags;

	return result;
}
