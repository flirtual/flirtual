// A failure the person caused or chose, such as declining a permission: worth telling them
// about, but nothing for us to fix, so it isn't reported.
export class ExpectedError extends Error {
	public override name = "ExpectedError";
}
