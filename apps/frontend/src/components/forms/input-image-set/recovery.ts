import GoldenRetriever from "@uppy/golden-retriever";

// Keeps picked files across a reload. Its notes go in localStorage on every change to a file, and
// it lets a full one throw into whatever made that change, which fails the upload itself.
export default class Recovery extends GoldenRetriever<any, any> {
	// Upload tokens don't survive a reload, so an interrupted upload has to start over.
	public override restoreState(): void {
		super.restoreState();

		if (!this.uppy.getState().recoveredState) return;
		this.uppy.setState({ currentUploads: {}, recoveredState: null });

		for (const { id, size } of this.uppy.getFiles()) {
			this.uppy.setFileState(id, {
				error: null,
				isPaused: false,
				tus: undefined,
				progress: {
					uploadStarted: null,
					uploadComplete: false,
					percentage: 0,
					bytesUploaded: false,
					bytesTotal: size
				}
			});
		}
	}

	// The parent's constructor binds and throttles this.
	public override saveFilesStateToLocalStorage(): void {
		try {
			super.saveFilesStateToLocalStorage();
		}
		catch (reason) {
			if (!(reason instanceof DOMException) || reason.name !== "QuotaExceededError") throw reason;

			// Without room for the current state, an older one would restore the wrong files.
			localStorage.removeItem(`uppyState:${this.uppy.getID()}`);
		}
	}
}
