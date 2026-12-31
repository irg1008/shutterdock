import { createRouter } from "@tanstack/react-router";

import { NotFound } from "#/components/layout/not-found";
import { scriptNonce } from "#/lib/nonce";
import { deLocalizeUrl, localizeUrl } from "#/paraglide/runtime";

import { routeTree } from "./routeTree.gen";

/** Between the first screen and the example the name moves from one to the other. The styles say how, for each case. */
function morph({ fromLocation, toLocation }: { fromLocation?: Place; toLocation: Place }) {
	const [from, to] = [fromLocation?.pathname, toLocation.pathname];
	if (from === "/" && to === "/example") {
		return [window.scrollY < window.innerHeight / 2 ? "sunset" : "footer"];
	}
	if (from !== "/example" || to !== "/") return false;
	// In the middle of the example there is no name that could move.
	return [document.querySelector(".morph-name") ? "sunrise" : "fade"];
}

type Place = { pathname: string };

export function getRouter() {
	const nonce = scriptNonce();
	return createRouter({
		...(nonce && { ssr: { nonce } }),
		routeTree,
		// Pages are written once: /es/privacy opens the route /privacy, and links get their /es back.
		rewrite: {
			input: ({ url }) => deLocalizeUrl(url),
			output: ({ url }) => localizeUrl(url),
		},
		scrollRestoration: true,
		defaultPreload: "intent",
		defaultViewTransition: { types: morph },
		defaultNotFoundComponent: NotFound,
	});
}

declare module "@tanstack/react-router" {
	interface Register {
		router: ReturnType<typeof getRouter>;
	}
}
