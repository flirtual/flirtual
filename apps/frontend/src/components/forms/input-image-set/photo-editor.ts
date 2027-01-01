import ImageEditor from "@uppy/image-editor";

// Uppy gives a finished crop to whichever photo is open by then, not the one it was made from.
export default class PhotoEditor extends ImageEditor<any, any> {
	public readonly saving = new Map<string, Promise<void>>();

	public override save = () => {
		const { currentImage } = this.getPluginState();
		if (!currentImage) return;

		// Odd sizes get a black line: https://github.com/fengyuanchen/cropperjs/issues/551
		const { width, height } = this.cropper.getCroppedCanvas({});
		if (width % 2 !== 0) this.cropper.setData({ width: width - 1 });
		if (height % 2 !== 0) this.cropper.setData({ height: height - 1 });

		const canvas = this.cropper.getCroppedCanvas(this.opts.cropperOptions.croppedCanvasOptions);
		const saved = new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, currentImage.type, this.opts.quality))
			.then((blob) => this.finish(currentImage.id, blob))
			.finally(() => {
				if (this.saving.get(currentImage.id) === saved) this.saving.delete(currentImage.id);
			});
		this.saving.set(currentImage.id, saved);
	};

	private finish(fileId: string, blob: Blob | null) {
		const file = this.uppy.getFile(fileId);
		if (!file) return;
		if (!blob) throw new Error("The browser couldn't encode the cropped photo");

		this.uppy.setFileState(fileId, {
			data: new File([blob], file.name ?? this.i18n("unnamed"), { type: blob.type }),
			size: blob.size,
			preview: undefined
		});

		const cropped = this.uppy.getFile(fileId);
		this.uppy.emit("thumbnail:request", cropped);
		if (this.getPluginState().currentImage?.id === fileId) this.setPluginState({ currentImage: cropped });
		this.uppy.emit("file-editor:complete", cropped);
	}
}
