import { expect, it, vi } from "vitest";

vi.stubGlobal("createImageBitmap", vi.fn().mockRejectedValue(new Error("not an image")));

const captureException = vi.hoisted(() => vi.fn());
vi.mock("@sentry/react-router", () => ({ captureException }));
vi.mock("~/lazy", () => ({ loadWithRetry: <T>(load: () => T) => load() }));

const { createUploader } = await import("./uploader");

// Whether Android gives a photo the time it was picked or the time it was taken tells why it can't be read.
it("reports when an unreadable photo was last changed", async () => {
	const uppy = createUploader({
		type: "report",
		native: true,
		apple: true,
		t: ((key: string) => key === "uppy" ? {} : key) as any,
		onUpload: () => {},
		onError: () => {},
		onVisible: () => {},
		onDragging: () => {}
	});
	uppy.setOptions({ autoProceed: false });

	const photo = new File(["a"], "a.png", { type: "image/png", lastModified: Date.UTC(2026, 0, 2) });
	vi.spyOn(photo, "arrayBuffer").mockRejectedValue(new DOMException("changed", "NotReadableError"));
	uppy.addFile({ name: photo.name, type: photo.type, data: photo });

	await vi.waitFor(() => expect(captureException).toHaveBeenCalled());
	expect(captureException.mock.calls[0]![1].extra).toEqual({
		type: "image/png",
		size: 1,
		lastModified: "2026-01-02T00:00:00.000Z"
	});
	uppy.destroy();
});
