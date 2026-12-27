import Uppy from "@uppy/core";
import { afterEach, describe, expect, it, vi } from "vitest";

import Recovery from "./recovery";
import ResumableUpload from "./resumable-upload";

// jsdom has no IndexedDB, where Recovery keeps the pictures themselves.
vi.hoisted(() => vi.stubGlobal("indexedDB", { open: () => ({}) }));

const addPicture = (uppy: Uppy) => uppy.addFile({ name: "a.png", type: "image/png", data: new Blob(["a"], { type: "image/png" }) });

afterEach(() => {
	vi.restoreAllMocks();
	localStorage.clear();
});

describe("recovery", () => {
	function failSaving(error: Error) {
		vi.spyOn(Storage.prototype, "setItem").mockImplementation(() => {
			throw error;
		});
	}

	it("keeps a picked file when storage is full", () => {
		const uppy = new Uppy({ id: "full" }).use(Recovery, {});
		localStorage.setItem("uppyState:full", "{}");
		failSaving(new DOMException("full", "QuotaExceededError"));

		const id = addPicture(uppy);
		expect(() => uppy.setFileState(id, { size: 2 })).not.toThrow();

		expect(uppy.getFile(id).size).toBe(2);
		expect(localStorage.getItem("uppyState:full")).toBeNull();
		uppy.destroy();
	});

	it("still throws for any other failure", () => {
		const uppy = new Uppy({ id: "other" }).use(Recovery, {});
		failSaving(new Error("other"));

		expect(() => addPicture(uppy)).toThrow("other");
	});
});

describe("resumable upload", () => {
	it("stops an upload without asking the server to delete it", () => {
		const uppy = new Uppy().use(ResumableUpload, { endpoint: "https://uploads.test" });
		const plugin = uppy.getPlugin<ResumableUpload>("Tus")!;
		const abort = vi.fn();
		plugin.uploaders.a = { abort } as any;

		(plugin.resetUploaderReferences as (id: string, options: { abort: boolean }) => void)("a", { abort: true });

		expect(abort.mock.calls).toEqual([[]]);
		expect(plugin.uploaders.a).toBeNull();
		uppy.destroy();
	});
});
