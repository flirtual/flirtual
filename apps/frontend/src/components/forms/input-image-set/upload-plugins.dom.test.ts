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

	// Answers like our upload server: once it has a whole file, it only remembers its size.
	function uploadServer({ forget }: { forget: "finished" | "unfinished" }) {
		const requests: Array<string> = [];
		let finished = false;

		const answer = (method: string): [number, Record<string, string>] => {
			if (method === "POST") return [201, { Location: "https://uploads.test/a" }];
			if (method === "HEAD") return finished ? [200, { "Upload-Offset": "1", "Upload-Length": "1" }] : [404, {}];
			if (requests.filter((sent) => sent === "PATCH").length === 1) {
				finished = forget === "finished";
				return [404, {}];
			}
			return [204, { "Upload-Offset": "1" }];
		};

		const httpStack = {
			getName: () => "test",
			createRequest: (method: string, url: string) => ({
				getMethod: () => method,
				getURL: () => url,
				setHeader: () => {},
				getHeader: () => null,
				setProgressHandler: () => {},
				getUnderlyingObject: () => ({}),
				abort: async () => {},
				send: async () => {
					requests.push(method);
					const [status, headers] = answer(method);
					return {
						getStatus: () => status,
						getHeader: (name: string) => headers[name],
						getBody: () => "",
						getUnderlyingObject: () => ({})
					};
				}
			})
		};

		// Without a browser, tus only reads Node's own files.
		const fileReader = {
			openFile: async () => ({ size: 1, slice: async () => ({ value: new Blob(["a"]), done: true }), close: () => {} })
		};

		return { requests, options: { httpStack, fileReader } };
	}

	it.each([
		{ forget: "finished", requests: ["POST", "PATCH", "HEAD"] },
		{ forget: "unfinished", requests: ["POST", "PATCH", "HEAD", "POST", "PATCH"] }
	] as const)("recovers when the server forgets an upload that was $forget", async ({ forget, requests }) => {
		const server = uploadServer({ forget });
		const uppy = new Uppy().use(ResumableUpload, {
			endpoint: "https://uploads.test",
			retryDelays: [0],
			...server.options
		} as any);
		const id = addPicture(uppy);

		const result = await uppy.upload();

		expect(result?.failed).toEqual([]);
		expect(result?.successful?.map((file) => file.id)).toEqual([id]);
		expect(server.requests).toEqual(requests);
		uppy.destroy();
	});
});
