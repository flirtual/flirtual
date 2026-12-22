// The generated client parses an empty 200 as `{}`. Retry GETs in case the browser cached it.
export async function fetchWithBody(request: Request, send: (request: Request) => Promise<Response>): Promise<Response> {
	const response = await send(request);
	if (!(await isMissingBody(response))) return response;

	if (request.method === "GET") {
		const fresh = await send(new Request(request, { cache: "reload" }));
		if (!(await isMissingBody(fresh))) return fresh;
	}

	throw new Error("The API answered without a body");
}

async function isMissingBody(response: Response) {
	return response.ok && response.status !== 204 && !(await response.clone().text());
}
