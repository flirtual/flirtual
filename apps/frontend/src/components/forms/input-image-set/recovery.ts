import GoldenRetriever from "@uppy/golden-retriever";

// Keeps picked files across a reload. Its notes go in localStorage on every change to a file, and
// it lets a full one throw into whatever made that change, which fails the upload itself.
export default class Recovery extends GoldenRetriever<any, any> {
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
