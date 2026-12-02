import { filterXmp, gainMapXmpPrefixes, stereoXmpPrefixes } from "./xmp";

type Bytes = Uint8Array<ArrayBuffer>;

export interface StripOptions {
	stereo?: boolean;
}

const encoder = new TextEncoder();
const decoder = new TextDecoder();

const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];
const pngKeptChunks = new Set([
	"IHDR",
	"PLTE",
	"IDAT",
	"IEND",
	"tRNS",
	"cHRM",
	"gAMA",
	"iCCP",
	"sBIT",
	"sRGB",
	"cICP",
	"mDCV",
	"cLLI",
	"bKGD",
	"pHYs",
	"acTL",
	"fcTL",
	"fdAT",
	"sTER"
]);

const exifHeader = encoder.encode("Exif\0\0");
const xmpHeader = encoder.encode("http://ns.adobe.com/xap/1.0/\0");
const extendedXmpHeader = encoder.encode("http://ns.adobe.com/xmp/extension/\0");
const iccHeader = encoder.encode("ICC_PROFILE\0");
const mpfHeader = encoder.encode("MPF\0");
const isoGainMapHeader = encoder.encode("urn:iso:std:iso:ts:21496:-1\0");
const jpsHeader = encoder.encode("_JPSJPS_");
const adobeHeader = encoder.encode("Adobe");

const gifKeptApplications = new Set(["NETSCAPE2.0", "ANIMEXTS1.0", "ICCRGBG1012"]);

const heifBrands = new Set(["heic", "heix", "heim", "heis", "hevc", "hevx", "mif1", "msf1"]);

const crcTable = Array.from({ length: 256 }, (_, index) => {
	let value = index;
	for (let bit = 0; bit < 8; bit++) value = value & 1 ? 0xEDB88320 ^ (value >>> 1) : value >>> 1;
	return value >>> 0;
});

function crc32(bytes: Uint8Array): number {
	let crc = 0xFFFFFFFF;
	for (const byte of bytes) crc = crcTable[(crc ^ byte) & 0xFF]! ^ (crc >>> 8);
	return (crc ^ 0xFFFFFFFF) >>> 0;
}

function concat(parts: Array<Uint8Array>): Bytes {
	const result = new Uint8Array(parts.reduce((length, part) => length + part.length, 0));
	let offset = 0;
	for (const part of parts) {
		result.set(part, offset);
		offset += part.length;
	}
	return result;
}

function ascii(bytes: Uint8Array, offset: number, length: number): string {
	return String.fromCharCode(...bytes.subarray(offset, offset + length));
}

function startsWith(bytes: Uint8Array, prefix: ArrayLike<number>, offset = 0): boolean {
	if (offset + prefix.length > bytes.length) return false;
	for (let index = 0; index < prefix.length; index++) if (bytes[offset + index] !== prefix[index]) return false;
	return true;
}

function view(bytes: Uint8Array): DataView {
	return new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
}

interface ExifTags {
	orientation?: number;
	focalLength?: [number, number];
	focalLength35mm?: number;
}

function readExifTags(tiff: Uint8Array): ExifTags {
	const tags: ExifTags = {};
	if (tiff.length < 8) return tags;

	const data = view(tiff);
	const littleEndian = ascii(tiff, 0, 2) === "II";
	if (!littleEndian && ascii(tiff, 0, 2) !== "MM") return tags;

	const entries = (directory: number, read: (tag: number, entry: number) => void) => {
		if (directory + 2 > tiff.length) return;
		const count = data.getUint16(directory, littleEndian);
		for (let index = 0; index < count; index++) {
			const entry = directory + 2 + index * 12;
			if (entry + 12 > tiff.length) return;
			read(data.getUint16(entry, littleEndian), entry);
		}
	};

	let exifDirectory: number | undefined;
	entries(data.getUint32(4, littleEndian), (tag, entry) => {
		if (tag === 0x0112) tags.orientation = data.getUint16(entry + 8, littleEndian);
		if (tag === 0x8769) exifDirectory = data.getUint32(entry + 8, littleEndian);
	});

	if (exifDirectory !== undefined) {
		entries(exifDirectory, (tag, entry) => {
			if (tag === 0xA405) tags.focalLength35mm = data.getUint16(entry + 8, littleEndian);
			if (tag === 0x920A) {
				const value = data.getUint32(entry + 8, littleEndian);
				if (value + 8 <= tiff.length)
					tags.focalLength = [data.getUint32(value, littleEndian), data.getUint32(value + 4, littleEndian)];
			}
		});
	}

	return tags;
}

function keptExifTags(tags: ExifTags, stereo: boolean): ExifTags {
	const kept: ExifTags = {};
	if (tags.orientation && tags.orientation !== 1) kept.orientation = tags.orientation;
	if (stereo) {
		if (tags.focalLength) kept.focalLength = tags.focalLength;
		if (tags.focalLength35mm) kept.focalLength35mm = tags.focalLength35mm;
	}
	return kept;
}

function buildTiff(tags: ExifTags): Bytes | undefined {
	const ifd0: Array<[number, number, number]> = [];
	const exif: Array<[number, number, number]> = [];
	if (tags.orientation) ifd0.push([0x0112, 3, tags.orientation]);
	if (tags.focalLength) exif.push([0x920A, 5, 0]);
	if (tags.focalLength35mm) exif.push([0xA405, 3, tags.focalLength35mm]);
	if (exif.length > 0) ifd0.push([0x8769, 4, 0]);
	if (ifd0.length === 0) return undefined;

	const exifDirectory = 8 + 2 + ifd0.length * 12 + 4;
	const rational = exifDirectory + (exif.length > 0 ? 2 + exif.length * 12 + 4 : 0);
	const tiff = new Uint8Array(rational + (tags.focalLength ? 8 : 0));
	const data = view(tiff);
	tiff.set([0x4D, 0x4D, 0, 42]);
	data.setUint32(4, 8);

	const write = (directory: number, entries: Array<[number, number, number]>) => {
		data.setUint16(directory, entries.length);
		entries.forEach(([tag, type, value], index) => {
			const entry = directory + 2 + index * 12;
			data.setUint16(entry, tag);
			data.setUint16(entry + 2, type);
			data.setUint32(entry + 4, 1);
			if (tag === 0x8769) data.setUint32(entry + 8, exifDirectory);
			else if (tag === 0x920A) data.setUint32(entry + 8, rational);
			else data.setUint16(entry + 8, value);
		});
	};

	write(8, ifd0);
	if (exif.length > 0) write(exifDirectory, exif);
	if (tags.focalLength) {
		data.setUint32(rational, tags.focalLength[0]);
		data.setUint32(rational + 4, tags.focalLength[1]);
	}

	return tiff;
}

const emptyTiff = Uint8Array.from([0x4D, 0x4D, 0, 42, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0]);

function overwrite(bytes: Uint8Array, start: number, length: number, data: Uint8Array, padding: number): void {
	bytes.fill(padding, start, start + length);
	if (data.length <= length) bytes.set(data, start);
}

function stripPng(bytes: Bytes, stereo: boolean): Bytes {
	const data = view(bytes);
	const parts: Array<Uint8Array> = [bytes.subarray(0, 8)];
	let stripped = false;

	for (let offset = 8; offset < bytes.length;) {
		if (offset + 12 > bytes.length) return bytes;

		const length = data.getUint32(offset);
		const end = offset + 12 + length;
		if (end > bytes.length) return bytes;

		const type = ascii(bytes, offset + 4, 4);
		if (pngKeptChunks.has(type)) {
			parts.push(bytes.subarray(offset, end));
		}
		else {
			stripped = true;

			const tiff = type === "eXIf" ? buildTiff(keptExifTags(readExifTags(bytes.subarray(offset + 8, offset + 8 + length)), stereo)) : undefined;
			if (tiff) {
				const chunk = new Uint8Array(tiff.length + 12);
				view(chunk).setUint32(0, tiff.length);
				chunk.set(encoder.encode("eXIf"), 4);
				chunk.set(tiff, 8);
				view(chunk).setUint32(tiff.length + 8, crc32(chunk.subarray(4, tiff.length + 8)));
				parts.push(chunk);
			}
		}

		offset = end;
		if (type === "IEND") break;
	}

	return stripped ? concat(parts) : bytes;
}

interface JpegSegment {
	marker: number;
	start: number;
	payload: number;
	end: number;
}

function jpegSegments(bytes: Uint8Array, start: number): { segments: Array<JpegSegment>; scan: number } | undefined {
	if (bytes[start] !== 0xFF || bytes[start + 1] !== 0xD8) return undefined;

	const data = view(bytes);
	const segments: Array<JpegSegment> = [];
	let offset = start + 2;

	for (;;) {
		while (bytes[offset] === 0xFF && bytes[offset + 1] === 0xFF) offset++;
		if (offset + 4 > bytes.length || bytes[offset] !== 0xFF) return undefined;

		const marker = bytes[offset + 1]!;
		if (marker === 0xDA) return { segments, scan: offset };

		if ((marker >= 0xD0 && marker <= 0xD7) || marker === 0x01) {
			offset += 2;
			continue;
		}

		const end = offset + 2 + data.getUint16(offset + 2);
		if (end > bytes.length) return undefined;

		segments.push({ marker, start: offset, payload: offset + 4, end });
		offset = end;
	}
}

function jpegEnd(bytes: Uint8Array, scan: number): number | undefined {
	const data = view(bytes);
	let offset = scan;

	while (offset + 1 < bytes.length) {
		if (bytes[offset] !== 0xFF) {
			offset++;
			continue;
		}

		const marker = bytes[offset + 1]!;
		if (marker === 0xD9) return offset + 2;
		if (marker === 0x00 || marker === 0xFF || (marker >= 0xD0 && marker <= 0xD7)) {
			offset++;
			continue;
		}

		if (offset + 4 > bytes.length) return undefined;
		offset += 2 + data.getUint16(offset + 2);
	}

	return undefined;
}

function keptJpegSegment(bytes: Uint8Array, { marker, payload }: JpegSegment): boolean {
	if (marker === 0xE0) return true;
	if (marker === 0xE2) return startsWith(bytes, iccHeader, payload);
	if (marker === 0xEE) return startsWith(bytes, adobeHeader, payload);
	return !(marker >= 0xE1 && marker <= 0xEF) && marker !== 0xFE;
}

function stripJpeg(bytes: Bytes): Bytes {
	const parsed = jpegSegments(bytes, 0);
	if (!parsed) return bytes;

	const images = mpfImages(bytes);
	if (images.length > 0) return blankJpeg(bytes, false, images);

	const end = jpegEnd(bytes, parsed.scan) ?? bytes.length;
	const parts: Array<Uint8Array> = [bytes.subarray(0, 2)];
	let stripped = end < bytes.length;
	let tags: ExifTags = {};

	for (const segment of parsed.segments) {
		if (keptJpegSegment(bytes, segment)) {
			parts.push(bytes.subarray(segment.start, segment.end));
			continue;
		}

		stripped = true;
		if (segment.marker === 0xE1 && startsWith(bytes, exifHeader, segment.payload) && tags.orientation === undefined)
			tags = readExifTags(bytes.subarray(segment.payload + exifHeader.length, segment.end));
	}

	if (!stripped) return bytes;

	const tiff = buildTiff(keptExifTags(tags, false));
	if (tiff) {
		const segment = new Uint8Array(4 + exifHeader.length + tiff.length);
		segment.set([0xFF, 0xE1]);
		view(segment).setUint16(2, segment.length - 2);
		segment.set(exifHeader, 4);
		segment.set(tiff, 4 + exifHeader.length);
		parts.splice(parts[1]?.[1] === 0xE0 ? 2 : 1, 0, segment);
	}

	parts.push(bytes.subarray(parsed.scan, end));
	return concat(parts);
}

function keptBlankedJpegSegment(bytes: Uint8Array, { marker, payload }: JpegSegment, stereo: boolean): boolean {
	if (marker === 0xE0) return true;
	if (marker === 0xE1) return stereo && startsWith(bytes, extendedXmpHeader, payload);
	if (marker === 0xE2) return [iccHeader, mpfHeader, isoGainMapHeader].some((header) => startsWith(bytes, header, payload));
	if (marker === 0xE3) return stereo && startsWith(bytes, jpsHeader, payload);
	if (marker === 0xEE) return startsWith(bytes, adobeHeader, payload);
	return !(marker >= 0xE1 && marker <= 0xEF) && marker !== 0xFE;
}

function blankJpegImage(bytes: Bytes, start: number, stereo: boolean): number | undefined {
	const parsed = jpegSegments(bytes, start);
	if (!parsed) return undefined;

	for (const segment of parsed.segments) {
		const { marker, payload, end } = segment;
		if (keptBlankedJpegSegment(bytes, segment, stereo)) continue;

		if (marker === 0xE1 && startsWith(bytes, exifHeader, payload)) {
			const tiffStart = payload + exifHeader.length;
			const tiff = buildTiff(keptExifTags(readExifTags(bytes.subarray(tiffStart, end)), stereo)) ?? emptyTiff;
			overwrite(bytes, tiffStart, end - tiffStart, tiff, 0);
		}
		else if (marker === 0xE1 && startsWith(bytes, xmpHeader, payload)) {
			const xmpStart = payload + xmpHeader.length;
			const xmp = encoder.encode(filterXmp(decoder.decode(bytes.subarray(xmpStart, end)), stereo ? stereoXmpPrefixes : gainMapXmpPrefixes));
			overwrite(bytes, xmpStart, end - xmpStart, xmp, 0x20);
		}
		else {
			bytes.fill(0, payload, end);
		}
	}

	return jpegEnd(bytes, parsed.scan);
}

interface MpfImage {
	start: number;
	size: number;
}

function mpfImages(bytes: Uint8Array): Array<MpfImage> {
	const parsed = jpegSegments(bytes, 0);
	const segment = parsed?.segments.find(({ marker, payload }) => marker === 0xE2 && startsWith(bytes, mpfHeader, payload));
	if (!segment) return [];

	const mpHeader = segment.payload + mpfHeader.length;
	const tiff = bytes.subarray(mpHeader, segment.end);
	if (tiff.length < 8) return [];

	const data = view(tiff);
	const littleEndian = ascii(tiff, 0, 2) === "II";
	const directory = data.getUint32(4, littleEndian);
	if (directory + 2 > tiff.length) return [];

	const images: Array<MpfImage> = [];
	const count = data.getUint16(directory, littleEndian);
	for (let index = 0; index < count; index++) {
		const entry = directory + 2 + index * 12;
		if (entry + 12 > tiff.length || data.getUint16(entry, littleEndian) !== 0xB002) continue;

		const length = data.getUint32(entry + 4, littleEndian);
		const value = data.getUint32(entry + 8, littleEndian);
		for (let item = value; item + 16 <= value + length && item + 16 <= tiff.length; item += 16) {
			const size = data.getUint32(item + 4, littleEndian);
			const offset = data.getUint32(item + 8, littleEndian);
			if (offset > 0 && mpHeader + offset < bytes.length) images.push({ start: mpHeader + offset, size });
		}
	}

	return images;
}

function blankJpeg(bytes: Bytes, stereo: boolean, images: Array<MpfImage>): Bytes {
	const copy = bytes.slice();
	let end = blankJpegImage(copy, 0, stereo) ?? copy.length;

	for (const image of images) {
		blankJpegImage(copy, image.start, stereo);
		end = Math.max(end, image.start + image.size);
	}

	return stereo ? copy : copy.subarray(0, Math.min(end, copy.length));
}

function stripWebp(bytes: Bytes): Bytes {
	const data = view(bytes);
	const parts: Array<Uint8Array> = [];
	let stripped = false;

	for (let offset = 12; offset + 8 <= bytes.length;) {
		const size = data.getUint32(offset + 4, true);
		const end = Math.min(offset + 8 + size + (size & 1), bytes.length);
		const type = ascii(bytes, offset, 4);
		if (type === "EXIF" || type === "XMP ") stripped = true;
		else parts.push(bytes.subarray(offset, end));
		offset = end;
	}

	if (!stripped) return bytes;

	const result = concat([bytes.subarray(0, 12), ...parts]);
	view(result).setUint32(4, result.length - 8, true);
	if (ascii(result, 12, 4) === "VP8X") result[20]! &= ~(0x08 | 0x04);
	return result;
}

function stripGif(bytes: Bytes): Bytes {
	if (bytes.length < 13) return bytes;

	const colorTable = (flags: number) => (flags & 0x80 ? 3 * 2 ** ((flags & 0x07) + 1) : 0);
	const subBlocks = (offset: number): number | undefined => {
		while (offset < bytes.length) {
			const size = bytes[offset]!;
			offset += 1 + size;
			if (size === 0) return offset;
		}
		return undefined;
	};

	let offset = 13 + colorTable(bytes[10]!);
	const parts: Array<Uint8Array> = [bytes.subarray(0, offset)];
	let stripped = false;

	while (offset < bytes.length) {
		const introducer = bytes[offset];

		if (introducer === 0x3B) {
			parts.push(bytes.subarray(offset, offset + 1));
			stripped ||= offset + 1 < bytes.length;
			return stripped ? concat(parts) : bytes;
		}

		if (introducer === 0x2C) {
			const end = subBlocks(offset + 10 + colorTable(bytes[offset + 9] ?? 0) + 1);
			if (end === undefined) return bytes;
			parts.push(bytes.subarray(offset, end));
			offset = end;
			continue;
		}

		if (introducer !== 0x21) return bytes;

		const label = bytes[offset + 1];
		const end = subBlocks(offset + 2);
		if (end === undefined) return bytes;

		const application = label === 0xFF && bytes[offset + 2] === 11 && gifKeptApplications.has(ascii(bytes, offset + 3, 11));
		if (label === 0xF9 || label === 0x01 || application) parts.push(bytes.subarray(offset, end));
		else stripped = true;
		offset = end;
	}

	return bytes;
}

interface Box {
	type: string;
	start: number;
	content: number;
	end: number;
}

function boxes(bytes: Uint8Array, start: number, end: number): Array<Box> {
	const data = view(bytes);
	const result: Array<Box> = [];

	for (let offset = start; offset + 8 <= end;) {
		let size = data.getUint32(offset);
		let content = offset + 8;
		if (size === 1) {
			if (offset + 16 > end) break;
			size = Number(data.getBigUint64(offset + 8));
			content = offset + 16;
		}
		else if (size === 0) {
			size = end - offset;
		}

		if (size < content - offset || offset + size > end) break;
		result.push({ type: ascii(bytes, offset + 4, 4), start: offset, content, end: offset + size });
		offset += size;
	}

	return result;
}

interface HeifItem {
	type: string;
	contentType?: string;
	encoded: boolean;
	extents: Array<[number, number]>;
}

function readNumber(data: DataView, offset: number, size: number): number {
	if (size === 0) return 0;
	if (size === 2) return data.getUint16(offset);
	if (size === 4) return data.getUint32(offset);
	return Number(data.getBigUint64(offset));
}

function heifItems(bytes: Uint8Array): Array<HeifItem> {
	const data = view(bytes);
	const meta = boxes(bytes, 0, bytes.length).find(({ type }) => type === "meta");
	if (!meta) return [];

	const children = boxes(bytes, meta.content + 4, meta.end);
	const items = new Map<number, HeifItem>();

	const iinf = children.find(({ type }) => type === "iinf");
	if (iinf) {
		const version = bytes[iinf.content]!;
		const first = iinf.content + 4 + (version === 0 ? 2 : 4);
		for (const infe of boxes(bytes, first, iinf.end)) {
			if (infe.type !== "infe") continue;

			const infeVersion = bytes[infe.content]!;
			if (infeVersion < 2) continue;

			let offset = infe.content + 4;
			const id = infeVersion === 2 ? data.getUint16(offset) : data.getUint32(offset);
			offset += (infeVersion === 2 ? 2 : 4) + 2;
			const type = ascii(bytes, offset, 4);
			offset += 4;

			const strings: Array<string> = [];
			while (offset < infe.end && strings.length < 3) {
				const terminator = bytes.indexOf(0, offset);
				const stop = terminator === -1 || terminator > infe.end ? infe.end : terminator;
				strings.push(decoder.decode(bytes.subarray(offset, stop)));
				offset = stop + 1;
			}

			items.set(id, { type, contentType: strings[1], encoded: Boolean(strings[2]), extents: [] });
		}
	}

	const idat = children.find(({ type }) => type === "idat");
	const iloc = children.find(({ type }) => type === "iloc");
	if (iloc) {
		const version = bytes[iloc.content]!;
		let offset = iloc.content + 4;
		const offsetSize = bytes[offset]! >> 4;
		const lengthSize = bytes[offset]! & 0xF;
		const baseOffsetSize = bytes[offset + 1]! >> 4;
		const indexSize = version > 0 ? bytes[offset + 1]! & 0xF : 0;
		offset += 2;

		const count = version < 2 ? data.getUint16(offset) : data.getUint32(offset);
		offset += version < 2 ? 2 : 4;

		for (let index = 0; index < count && offset < iloc.end; index++) {
			const id = version < 2 ? data.getUint16(offset) : data.getUint32(offset);
			offset += version < 2 ? 2 : 4;

			const method = version > 0 ? data.getUint16(offset) & 0xF : 0;
			if (version > 0) offset += 2;
			offset += 2;

			const base = readNumber(data, offset, baseOffsetSize);
			offset += baseOffsetSize;

			const extentCount = data.getUint16(offset);
			offset += 2;

			const origin = method === 0 ? 0 : method === 1 && idat ? idat.content : undefined;
			for (let extent = 0; extent < extentCount; extent++) {
				offset += indexSize;
				const extentOffset = readNumber(data, offset, offsetSize);
				offset += offsetSize;
				const extentLength = readNumber(data, offset, lengthSize);
				offset += lengthSize;

				const item = items.get(id);
				const start = origin === undefined ? undefined : origin + base + extentOffset;
				if (item && start !== undefined && extentLength > 0 && start + extentLength <= bytes.length)
					item.extents.push([start, extentLength]);
			}
		}
	}

	return [...items.values()];
}

function itemData(bytes: Uint8Array, item: HeifItem): Bytes {
	return concat(item.extents.map(([start, length]) => bytes.subarray(start, start + length)));
}

function writeItem(bytes: Uint8Array, item: HeifItem, data: Uint8Array, padding: number): void {
	const total = item.extents.reduce((sum, [, length]) => sum + length, 0);
	const padded = new Uint8Array(total).fill(padding);
	if (data.length <= total) padded.set(data);

	let offset = 0;
	for (const [start, length] of item.extents) {
		bytes.set(padded.subarray(offset, offset + length), start);
		offset += length;
	}
}

function isHeif(bytes: Uint8Array): boolean {
	if (bytes.length < 12 || ascii(bytes, 4, 4) !== "ftyp") return false;
	const size = view(bytes).getUint32(0);
	for (let offset = 8; offset + 4 <= Math.min(size, bytes.length); offset += 4)
		if (heifBrands.has(ascii(bytes, offset, 4))) return true;
	return false;
}

function blankHeif(bytes: Bytes, stereo: boolean): Bytes {
	const copy = bytes.slice();
	let stripped = false;

	for (const item of heifItems(copy)) {
		if (item.extents.length === 0) continue;

		if (item.type === "Exif") {
			const payload = itemData(copy, item);
			const tiffStart = payload.length >= 4 ? 4 + view(payload).getUint32(0) : payload.length;
			const tiff = buildTiff(keptExifTags(readExifTags(payload.subarray(tiffStart)), stereo)) ?? emptyTiff;
			writeItem(copy, item, concat([new Uint8Array(4), tiff]), 0);
			stripped = true;
		}
		else if (item.type === "mime" && item.contentType === "application/rdf+xml") {
			const xmp = item.encoded
				? new Uint8Array(0)
				: encoder.encode(filterXmp(decoder.decode(itemData(copy, item)), stereo ? stereoXmpPrefixes : gainMapXmpPrefixes));
			writeItem(copy, item, xmp, item.encoded ? 0 : 0x20);
			stripped = true;
		}
	}

	return stripped ? copy : bytes;
}

export function stripImageMetadata(bytes: Bytes, { stereo = false }: StripOptions = {}): Bytes {
	if (startsWith(bytes, pngSignature)) return stripPng(bytes, stereo);
	if (bytes[0] === 0xFF && bytes[1] === 0xD8) return stereo ? blankJpeg(bytes, true, mpfImages(bytes)) : stripJpeg(bytes);
	if (ascii(bytes, 0, 4) === "RIFF" && ascii(bytes, 8, 4) === "WEBP") return stripWebp(bytes);
	if (ascii(bytes, 0, 6) === "GIF87a" || ascii(bytes, 0, 6) === "GIF89a") return stripGif(bytes);
	if (isHeif(bytes)) return blankHeif(bytes, stereo);
	return bytes;
}
