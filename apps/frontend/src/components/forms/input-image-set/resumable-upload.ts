import Tus from "@uppy/tus";

// Our upload server can't delete an unfinished upload: it answers 404, which Uppy leaves as an
// unhandled rejection. Stop sending instead, and let the server expire what it has.
export default class ResumableUpload extends Tus<any, any> {
	public override resetUploaderReferences(fileId: string): void {
		super.resetUploaderReferences(fileId);
	}
}
