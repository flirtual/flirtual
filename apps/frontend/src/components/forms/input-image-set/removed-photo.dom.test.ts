import Uppy from "@uppy/core";
import { describe, expect, it, vi } from "vitest";

import StereoMetadata from "./stereo-metadata";
import VRChatMetadata from "./vrchat-metadata";

vi.mock("exifreader", () => ({
	load: () => ({ xmp: { AuthorID: { description: "usr_a" }, WorldID: { description: "wrld_a" } } })
}));

vi.mock("~/lazy", () => ({ loadWithRetry: <T>(load: () => T) => load() }));

const heic = "....grpl....ster";

describe.each([
	{ plugin: VRChatMetadata, name: "a.png", type: "image/png", content: "a" },
	{ plugin: StereoMetadata, name: "a.heic", type: "image/heic", content: heic }
])("$plugin.name", ({ plugin, name, type, content }) => {
	// Catches: removing one photo while its details are read failing every photo picked with it.
	it("uploads the rest when a photo is removed meanwhile", async () => {
		const uploaded: Array<string> = [];
		const uppy = new Uppy().use(plugin as typeof VRChatMetadata, {});
		uppy.addUploader(async (ids) => void uploaded.push(...ids));

		const removed = uppy.addFile({ name, type, data: new Blob([content], { type }) });
		const kept = uppy.addFile({ name: `b-${name}`, type, data: new Blob([`${content}b`], { type }) });

		vi.spyOn(Blob.prototype, "arrayBuffer").mockImplementationOnce(async () => {
			uppy.removeFile(removed);
			return new TextEncoder().encode(content).buffer;
		});
		await uppy.upload();

		expect(uploaded).toEqual([kept]);
		uppy.destroy();
	});
});
