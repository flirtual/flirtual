import Uppy from "@uppy/core";
import { expect, it } from "vitest";

import PhotoEditor from "./photo-editor";

const type = "image/png";

function setup() {
	const uppy = new Uppy().use(PhotoEditor, {});
	const editor = uppy.getPlugin<PhotoEditor>("ImageEditor")!;
	const add = (name: string) => uppy.addFile({ name, type, data: new Blob([name], { type }) });

	const crop = (id: string) => {
		let encoded!: BlobCallback;
		const canvas = { width: 2, height: 2, toBlob: (callback: BlobCallback) => void (encoded = callback) };
		editor.storeCropperInstance({ getCroppedCanvas: () => canvas } as any);
		editor.selectFile(uppy.getFile(id));
		editor.save();
		const saved = editor.saving.get(id);
		return async () => {
			encoded(new Blob(["cropped"], { type }));
			await saved;
		};
	};

	return { uppy, editor, add, crop };
}

it("gives a crop to its own photo when another is open by then", async () => {
	const { uppy, editor, add, crop } = setup();
	const first = add("first.png");
	const second = add("second.png");

	const finish = crop(first);
	editor.selectFile(uppy.getFile(second));
	await finish();

	expect(uppy.getFile(first).size).toBe("cropped".length);
	expect(uppy.getFile(second).size).toBe("second.png".length);
	expect(editor.getPluginState().currentImage?.id).toBe(second);
	expect(editor.saving.size).toBe(0);
	uppy.destroy();
});

it("drops a crop when its photo was removed meanwhile", async () => {
	const { uppy, add, crop } = setup();
	const id = add("first.png");

	const finish = crop(id);
	uppy.removeFile(id);

	await expect(finish()).resolves.toBeUndefined();
	uppy.destroy();
});
