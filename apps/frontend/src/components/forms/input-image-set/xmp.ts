const rdf = "http://www.w3.org/1999/02/22-rdf-syntax-ns#";

export const stereoXmpPrefixes: ReadonlySet<string> = new Set(["GImage", "GPano", "GDepth", "LImage", "xmpNote", "hdrgm", "HDRGainMap", "apdi"]);
export const gainMapXmpPrefixes: ReadonlySet<string> = new Set(["hdrgm", "HDRGainMap", "apdi"]);

const emptyXmp = `<x:xmpmeta xmlns:x="adobe:ns:meta/"/>`;

export function filterXmp(xmp: string, keep: ReadonlySet<string>): string {
	const document = new DOMParser().parseFromString(xmp.replace(/^\0+/, ""), "application/xml");
	if (document.getElementsByTagName("parsererror").length > 0) return emptyXmp;

	let kept = 0;
	for (const description of Array.from(document.getElementsByTagNameNS(rdf, "Description"))) {
		const parent = description.parentElement;
		if (parent?.namespaceURI !== rdf || parent.localName !== "RDF") continue;

		for (const attribute of Array.from(description.attributes)) {
			if (attribute.prefix === "xmlns" || attribute.name === "xmlns" || attribute.namespaceURI === rdf) continue;
			if (keep.has(attribute.prefix ?? "")) kept++;
			else description.removeAttributeNode(attribute);
		}

		for (const child of Array.from(description.children)) {
			if (keep.has(child.prefix ?? "")) kept++;
			else child.remove();
		}
	}

	return kept > 0 ? new XMLSerializer().serializeToString(document) : emptyXmp;
}
