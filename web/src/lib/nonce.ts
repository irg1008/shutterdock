import { createIsomorphicFn } from "@tanstack/react-start";
import { getRequestHeader } from "@tanstack/react-start/server";

/** How the code for scripts gets from the server's start to the page. A visitor's own header is replaced. */
export const NONCE = "x-script-nonce";

/** The page tells the browser's side by itself. */
export const scriptNonce = createIsomorphicFn()
	.server(() => getRequestHeader(NONCE))
	.client(() => undefined);
