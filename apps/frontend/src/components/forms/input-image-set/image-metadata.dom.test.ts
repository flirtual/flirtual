import { expect, it } from "vitest";

import { stripImageMetadata } from "./image-metadata";

const encoder = new TextEncoder();

function bytes(...parts: Array<ArrayLike<number> | string>): Uint8Array<ArrayBuffer> {
	return new Uint8Array(parts.flatMap((part) => typeof part === "string" ? [...encoder.encode(part)] : [...Array.from(part)]));
}

function u16(value: number): Array<number> {
	return [value >> 8, value & 0xFF];
}

function u32(value: number): Array<number> {
	return [value >>> 24, (value >> 16) & 0xFF, (value >> 8) & 0xFF, value & 0xFF];
}

// Big-endian TIFF with one IFD0 entry: Orientation.
function orientationTiff(orientation: number): Array<number> {
	return [0x4D, 0x4D, 0, 42, ...u32(8), ...u16(1), ...u16(0x0112), ...u16(3), ...u32(1), ...u16(orientation), 0, 0, ...u32(0)];
}

function chunk(type: string, data: ArrayLike<number> | string, crc = 0): Uint8Array {
	const payload = bytes(data);
	return bytes(u32(payload.length), type, payload, u32(crc));
}

function png(...chunks: Array<Uint8Array>): Uint8Array<ArrayBuffer> {
	return bytes([137, 80, 78, 71, 13, 10, 26, 10], ...chunks);
}

const header = chunk("IHDR", [0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0]);
const pixels = chunk("IDAT", [1, 2, 3]);
const end = chunk("IEND", []);

function segment(marker: number, payload: ArrayLike<number> | string): Uint8Array {
	const data = bytes(payload);
	return bytes([0xFF, marker], u16(data.length + 2), data);
}

function jpeg(...segments: Array<Uint8Array>): Uint8Array<ArrayBuffer> {
	return bytes([0xFF, 0xD8], ...segments, [0xFF, 0xDA], u16(4), [1, 2], [9, 9, 0xFF, 0x00, 9], [0xFF, 0xD9]);
}

const jfif = segment(0xE0, "JFIF\0\x01\x01\0\0\x01\0\x01\0\0");
const quantization = segment(0xDB, [0, 1, 2, 3]);

it("drops text, EXIF and time chunks from a PNG, wherever they are", () => {
	const input = png(header, chunk("tEXt", "Author\0me"), chunk("iTXt", "Description\0\0\0\0\0{}"), chunk("sRGB", [0]), pixels, chunk("zTXt", "Comment\0\0x"), chunk("tIME", [7, 234, 1, 1, 0, 0, 0]), end);

	expect(stripImageMetadata(input)).toEqual(png(header, chunk("sRGB", [0]), pixels, end));
});

it("keeps only the orientation from a PNG's EXIF", () => {
	const exif = [...orientationTiff(6).slice(0, 8), ...u16(2), ...u16(0x0112), ...u16(3), ...u32(1), ...u16(6), 0, 0, ...u16(0x8825), ...u16(4), ...u32(1), ...u32(99), ...u32(0)];
	const input = png(header, chunk("eXIf", exif), pixels, end);

	expect(stripImageMetadata(input)).toEqual(png(header, chunk("eXIf", orientationTiff(6), 0xD6674B69), pixels, end));
});

it("drops EXIF, XMP, IPTC, comments and other app segments from a JPEG", () => {
	const icc = segment(0xE2, "ICC_PROFILE\0\x01\x01profile");
	const adobe = segment(0xEE, "Adobe\0d\0\0\0\0\x01");
	const input = jpeg(
		jfif,
		segment(0xE1, "Exif\0\0MM\0\x2A\0\0\0\x08\0\0\0\0\0\0"),
		segment(0xE1, "http://ns.adobe.com/xap/1.0/\0<x:xmpmeta/>"),
		icc,
		segment(0xE2, "MPF\0data"),
		segment(0xED, "Photoshop 3.0\0iptc"),
		segment(0xFE, "a comment"),
		adobe,
		quantization
	);

	expect(stripImageMetadata(input)).toEqual(jpeg(jfif, icc, adobe, quantization));
});

it("keeps only the orientation from a JPEG's EXIF, after JFIF", () => {
	const input = jpeg(jfif, segment(0xE1, bytes("Exif\0\0", orientationTiff(8))), quantization);

	expect(stripImageMetadata(input)).toEqual(jpeg(jfif, segment(0xE1, bytes("Exif\0\0", orientationTiff(8))), quantization));
	expect(stripImageMetadata(jpeg(segment(0xE1, bytes("Exif\0\0", orientationTiff(1))), quantization))).toEqual(jpeg(quantization));
});

it("returns images without metadata as they are", () => {
	const plain = png(header, pixels, end);
	const baseline = jpeg(jfif, quantization);

	expect(stripImageMetadata(plain)).toBe(plain);
	expect(stripImageMetadata(baseline)).toBe(baseline);
});

it("leaves truncated and unknown files alone", () => {
	const truncated = png(header, chunk("tEXt", "Author\0me")).subarray(0, 40);
	const gif = bytes("GIF89a", [1, 0, 1, 0]);

	expect(stripImageMetadata(truncated)).toBe(truncated);
	expect(stripImageMetadata(gif)).toBe(gif);
});

// IFD0: Orientation 6, Make, Exif pointer. Exif: FocalLength 2.6, FocalLengthIn35mmFilm 24, DateTimeOriginal.
const cameraTiff = [
	0x4D,
	0x4D,
	0,
	42,
	...u32(8),
	...u16(3),
	...u16(0x0112),
	...u16(3),
	...u32(1),
	...u16(6),
	0,
	0,
	...u16(0x010F),
	...u16(2),
	...u32(4),
	..."Appl".split("").map((character) => character.charCodeAt(0)),
	...u16(0x8769),
	...u16(4),
	...u32(1),
	...u32(50),
	...u32(0),
	...u16(3),
	...u16(0x920A),
	...u16(5),
	...u32(1),
	...u32(92),
	...u16(0xA405),
	...u16(3),
	...u32(1),
	...u16(24),
	0,
	0,
	...u16(0x9003),
	...u16(2),
	...u32(4),
	..."2023".split("").map((character) => character.charCodeAt(0)),
	...u32(0),
	...u32(26),
	...u32(10)
];

// What stereo files keep: orientation and focal lengths, for the spatial converter's field of view.
const stereoTiff = [
	0x4D,
	0x4D,
	0,
	42,
	...u32(8),
	...u16(2),
	...u16(0x0112),
	...u16(3),
	...u32(1),
	...u16(6),
	0,
	0,
	...u16(0x8769),
	...u16(4),
	...u32(1),
	...u32(38),
	...u32(0),
	...u16(2),
	...u16(0x920A),
	...u16(5),
	...u32(1),
	...u32(68),
	...u16(0xA405),
	...u16(3),
	...u32(1),
	...u16(24),
	0,
	0,
	...u32(0),
	...u32(26),
	...u32(10)
];

const privateXmp = `<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description xmlns:GImage="http://ns.google.com/photos/1.0/image/" xmlns:xmp="http://ns.adobe.com/xap/1.0/" GImage:Mime="image/jpeg" xmp:CreatorTool="Secret Camera"/></rdf:RDF></x:xmpmeta>`;

function find(haystack: Uint8Array, needle: ArrayLike<number> | string): number {
	const target = bytes(needle);
	for (let index = 0; index + target.length <= haystack.length; index++) {
		if (target.every((byte, offset) => haystack[index + offset] === byte)) return index;
	}
	return -1;
}

it("drops unknown PNG chunks too", () => {
	const input = png(header, chunk("caBX", "content credentials"), chunk("pHYs", [0, 0, 11, 19, 0, 0, 11, 19, 1]), pixels, chunk("vpAg", [1]), end);

	expect(stripImageMetadata(input)).toEqual(png(header, chunk("pHYs", [0, 0, 11, 19, 0, 0, 11, 19, 1]), pixels, end));
});

it("drops whatever follows a JPEG's end, like motion photo video", () => {
	const input = bytes(jpeg(jfif, quantization), "ftypmp42 video");

	expect(stripImageMetadata(input)).toEqual(jpeg(jfif, quantization));
});

it("drops EXIF and XMP from a WebP", () => {
	const riff = (...chunks: Array<[string, Array<number>]>) => {
		const body = chunks.flatMap(([type, data]) => [...bytes(type), data.length & 0xFF, (data.length >> 8) & 0xFF, 0, 0, ...data, ...(data.length % 2 ? [0] : [])]);
		const size = body.length + 4;
		return bytes("RIFF", [size & 0xFF, (size >> 8) & 0xFF, 0, 0], "WEBP", body);
	};
	const input = riff(["VP8X", [0x2C, 0, 0, 0, 1, 0, 0, 1, 0, 0]], ["VP8 ", [1, 2, 3, 4]], ["EXIF", [1, 2, 3]], ["XMP ", [1, 2]]);

	expect(stripImageMetadata(input)).toEqual(riff(["VP8X", [0x20, 0, 0, 0, 1, 0, 0, 1, 0, 0]], ["VP8 ", [1, 2, 3, 4]]));
});

it("blanks stereo JPEG metadata in place, keeping what the converter reads", () => {
	const jps = segment(0xE3, "_JPSJPS_\0\x04\0\0\0\x01");
	const input = jpeg(
		jfif,
		segment(0xE1, bytes("Exif\0\0", cameraTiff)),
		segment(0xE1, bytes("http://ns.adobe.com/xap/1.0/\0", privateXmp)),
		jps,
		segment(0xED, "Photoshop 3.0\0iptc"),
		segment(0xFE, "a comment"),
		quantization
	);

	const output = stripImageMetadata(input, { stereo: true });

	expect(output.length).toBe(input.length);
	expect(find(output, jps)).toBe(find(input, jps));
	expect(find(output, bytes("Exif\0\0", stereoTiff))).toBeGreaterThan(0);
	expect(find(output, "GImage:Mime")).toBeGreaterThan(0);
	for (const gone of ["Appl", "2023", "Secret Camera", "Photoshop", "a comment"]) expect(find(output, gone)).toBe(-1);
});

it("blanks the metadata of every image in an MPO", () => {
	const image = (mp: Array<number>) => jpeg(segment(0xE1, bytes("Exif\0\0", cameraTiff)), segment(0xE2, bytes("MPF\0", mp)), quantization);
	const index = (second: number) => [
		0x4D,
		0x4D,
		0,
		42,
		...u32(8),
		...u16(1),
		...u16(0xB002),
		...u16(7),
		...u32(32),
		...u32(26),
		...u32(0),
		...u32(0x20020002),
		...u32(0),
		...u32(0),
		0,
		0,
		0,
		0,
		...u32(0x00020002),
		...u32(0),
		...u32(second),
		0,
		0,
		0,
		0
	];
	const mpHeader = find(image(index(0)), "MPF\0") + 4;
	const first = image(index(0));
	const input = bytes(image(index(first.length - mpHeader)), image([0x4D, 0x4D, 0, 42, ...u32(8), 0, 0, ...u32(0)]));

	const output = stripImageMetadata(input, { stereo: true });

	expect(output.length).toBe(input.length);
	expect(find(output, "Appl")).toBe(-1);
	expect(find(output.subarray(first.length), bytes("Exif\0\0", stereoTiff))).toBeGreaterThan(0);
	expect(output.subarray(find(output, "MPF\0"), find(output, "MPF\0") + 62)).toEqual(input.subarray(find(input, "MPF\0"), find(input, "MPF\0") + 62));
});

it("keeps a stereo PNG's layout and focal lengths", () => {
	const ster = chunk("sTER", [0]);
	const output = stripImageMetadata(png(header, ster, chunk("eXIf", cameraTiff), chunk("tEXt", "Author\0me"), pixels, end), { stereo: true });

	expect(find(output, ster)).toBeGreaterThan(0);
	expect(find(output, bytes(u32(stereoTiff.length), "eXIf", stereoTiff))).toBeGreaterThan(0);
	expect(find(output, "Author")).toBe(-1);
});

function box(type: string, ...content: Array<ArrayLike<number> | string>): Uint8Array {
	const body = bytes(...content);
	return bytes(u32(body.length + 8), type, body);
}

function heif(exif: Array<number>, xmp: string): { file: Uint8Array<ArrayBuffer>; exifAt: number; xmpAt: number; coded: number } {
	const coded = [7, 7, 7, 7];
	const exifPayload = [...u32(6), ...bytes("Exif\0\0"), ...exif];
	const xmpPayload = bytes(xmp);
	const build = (start: number) => {
		const iloc = box("iloc", [0, 0, 0, 0], [0x44, 0x00], u16(3), u16(1), u16(0), u16(1), u32(start), u32(coded.length), u16(2), u16(0), u16(1), u32(start + coded.length), u32(exifPayload.length), u16(3), u16(0), u16(1), u32(start + coded.length + exifPayload.length), u32(xmpPayload.length));
		const iinf = box("iinf", [0, 0, 0, 0], u16(3), box("infe", [2, 0, 0, 0], u16(1), u16(0), "hvc1", "\0"), box("infe", [2, 0, 0, 0], u16(2), u16(0), "Exif", "\0"), box("infe", [2, 0, 0, 0], u16(3), u16(0), "mime", "XMP\0", "application/rdf+xml\0"));
		const head = bytes(box("ftyp", "heic", u32(0), "mif1heic"), box("meta", [0, 0, 0, 0], iinf, iloc));
		return bytes(head, u32(8 + coded.length + exifPayload.length + xmpPayload.length), "mdat", coded, exifPayload, xmpPayload);
	};
	const start = build(0).length - coded.length - exifPayload.length - xmpPayload.length;
	return { file: build(start), exifAt: start + coded.length, xmpAt: start + coded.length + exifPayload.length, coded: start };
}

it("blanks HEIC metadata items in place", () => {
	const { file, exifAt, xmpAt, coded } = heif(cameraTiff, privateXmp);

	const output = stripImageMetadata(file);

	expect(output.length).toBe(file.length);
	expect([...output.subarray(coded, coded + 4)]).toEqual([7, 7, 7, 7]);
	expect([...output.subarray(exifAt, exifAt + 4 + orientationTiff(6).length)]).toEqual([...u32(0), ...orientationTiff(6)]);
	expect(new TextDecoder().decode(output.subarray(xmpAt)).trimEnd()).toBe(`<x:xmpmeta xmlns:x="adobe:ns:meta/"/>`);
	for (const gone of ["Appl", "2023", "Secret Camera"]) expect(find(output, gone)).toBe(-1);
});

it("keeps a stereo HEIC's focal lengths and stereo XMP", () => {
	const { file, exifAt } = heif(cameraTiff, privateXmp);

	const output = stripImageMetadata(file, { stereo: true });

	expect([...output.subarray(exifAt, exifAt + 4 + stereoTiff.length)]).toEqual([...u32(0), ...stereoTiff]);
	expect(find(output, "GImage:Mime")).toBeGreaterThan(0);
	expect(find(output, "Secret Camera")).toBe(-1);
});

it("keeps a JPEG's gain map, dropping what follows it", () => {
	const hdrgmXmp = `<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description xmlns:hdrgm="http://ns.adobe.com/hdr-gain-map/1.0/" xmlns:xmp="http://ns.adobe.com/xap/1.0/" hdrgm:Version="1.0" xmp:CreatorTool="Secret Camera"/></rdf:RDF></x:xmpmeta>`;
	const iso = segment(0xE2, "urn:iso:std:iso:ts:21496:-1\0\0\0\0\0");
	const gainMap = jpeg(iso, segment(0xE1, bytes("http://ns.adobe.com/xap/1.0/\0", hdrgmXmp)), quantization);
	const index = (offset: number) => [
		0x4D,
		0x4D,
		0,
		42,
		...u32(8),
		...u16(1),
		...u16(0xB002),
		...u16(7),
		...u32(32),
		...u32(26),
		...u32(0),
		...u32(0x20030000),
		...u32(0),
		...u32(0),
		0,
		0,
		0,
		0,
		...u32(0),
		...u32(gainMap.length),
		...u32(offset),
		0,
		0,
		0,
		0
	];
	const primary = (offset: number) => jpeg(segment(0xE1, bytes("Exif\0\0", cameraTiff)), segment(0xE2, bytes("MPF\0", index(offset))), quantization);
	const mpHeader = find(primary(0), "MPF\0") + 4;
	const input = bytes(primary(primary(0).length - mpHeader), gainMap, "ftypmp42 motion photo");

	const output = stripImageMetadata(input);

	expect(output.length).toBe(input.length - "ftypmp42 motion photo".length);
	expect(find(output, "MPF\0")).toBe(find(input, "MPF\0"));
	expect(find(output, iso)).toBe(find(input, iso));
	expect(find(output, `hdrgm:Version="1.0"`)).toBeGreaterThan(0);
	expect(find(output, bytes("Exif\0\0", orientationTiff(6)))).toBeGreaterThan(0);
	for (const gone of ["Appl", "2023", "Secret Camera", "motion photo"]) expect(find(output, gone)).toBe(-1);
});

it("drops comments, XMP and unknown extensions from a GIF", () => {
	const screen = bytes("GIF89a", [1, 0, 1, 0, 0x80, 0, 0], [0, 0, 0, 255, 255, 255]);
	const extension = (label: number, ...blocks: Array<ArrayLike<number> | string>) =>
		bytes([0x21, label], ...blocks.flatMap((block) => [[bytes(block).length], block]), [0]);
	const loop = extension(0xFF, "NETSCAPE2.0", [1, 0, 0]);
	const control = extension(0xF9, [0, 0, 0, 0]);
	const image = bytes([0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0], [2], [2, 0x44, 0x01], [0]);
	const input = bytes(screen, loop, extension(0xFE, "a comment"), extension(0xFF, "XMP DataXMP", "<x:xmpmeta/>"), control, image, [0x3B], "trailing");

	expect(stripImageMetadata(input)).toEqual(bytes(screen, loop, control, image, [0x3B]));
});
