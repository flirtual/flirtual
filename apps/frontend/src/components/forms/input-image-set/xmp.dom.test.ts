import { expect, it } from "vitest";

import { filterXmp, gainMapXmpPrefixes, stereoXmpPrefixes } from "./xmp";

const xmp = `<?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>
<x:xmpmeta xmlns:x="adobe:ns:meta/">
	<rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
		<rdf:Description rdf:about=""
			xmlns:GPano="http://ns.google.com/photos/1.0/panorama/"
			xmlns:GImage="http://ns.google.com/photos/1.0/image/"
			xmlns:xmp="http://ns.adobe.com/xap/1.0/"
			xmlns:exif="http://ns.adobe.com/exif/1.0/"
			GPano:FullPanoWidthPixels="4000"
			GImage:Mime="image/jpeg"
			xmp:CreatorTool="Camera"
			exif:GPSLatitude="51,30.0N">
			<dc:creator xmlns:dc="http://purl.org/dc/elements/1.1/"><rdf:Seq><rdf:li>Someone</rdf:li></rdf:Seq></dc:creator>
			<GImage:Data>aGVsbG8=</GImage:Data>
		</rdf:Description>
	</rdf:RDF>
</x:xmpmeta>
<?xpacket end="w"?>`;

it("keeps only the given prefixes", () => {
	const filtered = filterXmp(xmp, stereoXmpPrefixes);

	expect(filtered).toContain(`GPano:FullPanoWidthPixels="4000"`);
	expect(filtered).toContain(`GImage:Mime="image/jpeg"`);
	expect(filtered).toContain("<GImage:Data>aGVsbG8=</GImage:Data>");
	expect(filtered).not.toContain("CreatorTool");
	expect(filtered).not.toContain("GPSLatitude");
	expect(filtered).not.toContain("Someone");
});

it("empties XMP with nothing to keep", () => {
	expect(filterXmp(xmp, gainMapXmpPrefixes)).toBe(`<x:xmpmeta xmlns:x="adobe:ns:meta/"/>`);
});

it("empties XMP it can't parse", () => {
	expect(filterXmp("<x:xmpmeta><rdf:RDF>", stereoXmpPrefixes)).toBe(`<x:xmpmeta xmlns:x="adobe:ns:meta/"/>`);
});

it("ignores leading null bytes", () => {
	expect(filterXmp(`\0${xmp}`, stereoXmpPrefixes)).toContain("GImage:Data");
});
