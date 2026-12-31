import type Uppy from "@uppy/core";
import Tus from "@uppy/tus";
import type { TusOpts } from "@uppy/tus";

// The server forgets an upload once it has all of it. When its answer is lost, as when Android
// suspends the app, the browser sends the last chunk again and gets a 404. Trying again asks what
// arrived first: a finished upload succeeds, and a missing one starts over.
const shouldRetry: NonNullable<TusOpts<any, any>["onShouldRetry"]> = (error, attempt, options, next) => {
	const forgotten = error.originalRequest?.getMethod() === "PATCH" && error.originalResponse?.getStatus() === 404;
	return forgotten || next(error);
};

// Our upload server can't delete an unfinished upload: it answers 404, which Uppy leaves as an
// unhandled rejection. Stop sending instead, and let the server expire what it has.
export default class ResumableUpload extends Tus<any, any> {
	public constructor(uppy: Uppy<any, any>, options: TusOpts<any, any>) {
		super(uppy, { ...options, onShouldRetry: shouldRetry });
	}

	public override resetUploaderReferences(fileId: string): void {
		super.resetUploaderReferences(fileId);
	}
}
