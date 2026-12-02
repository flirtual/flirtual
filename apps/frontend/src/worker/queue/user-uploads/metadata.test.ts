import { expect, it } from "vitest";

import { stripPngText, stripWebpMetadata } from "./metadata";

// A 1×1 PNG: signature, IHDR, IDAT, IEND.
const png = Uint8Array.from(
	atob("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="),
	(character) => character.charCodeAt(0)
);
const afterHeader = 33;

function chunk(type: string, data: string): Uint8Array {
	const bytes = new TextEncoder().encode(data);
	const result = new Uint8Array(bytes.length + 12);
	new DataView(result.buffer).setUint32(0, bytes.length);
	result.set(new TextEncoder().encode(type), 4);
	result.set(bytes, 8);
	return result;
}

function withChunks(...chunks: Array<Uint8Array>): Uint8Array {
	return new Uint8Array([...png.subarray(0, afterHeader), ...chunks.flatMap((chunk) => [...chunk]), ...png.subarray(afterHeader)]);
}

function stream(bytes: Uint8Array, size: number): ReadableStream<Uint8Array> {
	let offset = 0;
	return new ReadableStream({
		pull(controller) {
			if (offset >= bytes.length) return controller.close();
			controller.enqueue(bytes.slice(offset, offset += size));
		}
	});
}

async function read(source: ReadableStream<Uint8Array>): Promise<Uint8Array> {
	return new Uint8Array(await new Response(source).arrayBuffer());
}

it.each([1, 7, 4096])("drops text chunks before the image data, read %i bytes at a time", async (size) => {
	const input = withChunks(chunk("iTXt", "XML:com.adobe.xmp"), chunk("sRGB", "\0"), chunk("tEXt", "Description"));

	expect(await read(stripPngText(stream(input, size)))).toEqual(withChunks(chunk("sRGB", "\0")));
});

it("leaves a PNG without text chunks alone", async () => {
	expect(await read(stripPngText(stream(png, 5)))).toEqual(png);
});

it("leaves other formats alone", async () => {
	const jpeg = new Uint8Array([0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 74, 70, 73, 70, 0, 1]);

	expect(await read(stripPngText(stream(jpeg, 3)))).toEqual(jpeg);
});

it("passes a truncated PNG through", async () => {
	const truncated = withChunks(chunk("iTXt", "Description")).subarray(0, afterHeader + 10);

	expect(await read(stripPngText(stream(truncated, 4)))).toEqual(truncated);
});

function webp(...chunks: Array<[string, Uint8Array]>): Uint8Array {
	const body = chunks.flatMap(([type, data]) => {
		const header = new Uint8Array(8);
		header.set(new TextEncoder().encode(type));
		new DataView(header.buffer).setUint32(4, data.length, true);
		return [...header, ...data, ...(data.length % 2 ? [0] : [])];
	});
	const result = new Uint8Array([...new TextEncoder().encode("RIFF\0\0\0\0WEBP"), ...body]);
	new DataView(result.buffer).setUint32(4, result.length - 8, true);
	return result;
}

const vp8x = (flags: number) => new Uint8Array([flags, 0, 0, 0, 1, 0, 0, 1, 0, 0]);
const frame = new Uint8Array([1, 2, 3, 4, 5, 6]);

it("drops EXIF and XMP from a WebP", () => {
	const input = webp(["VP8X", vp8x(0x2C)], ["VP8 ", frame], ["EXIF", new Uint8Array(7)], ["XMP ", new Uint8Array(4)]);

	expect(stripWebpMetadata(input)).toEqual(webp(["VP8X", vp8x(0x20)], ["VP8 ", frame]));
});

it("leaves a WebP without metadata alone", () => {
	const input = webp(["VP8 ", frame]);

	expect(stripWebpMetadata(input)).toBe(input);
});

it("leaves other bytes alone", () => {
	expect(stripWebpMetadata(png)).toBe(png);
});
