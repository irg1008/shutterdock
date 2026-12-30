import { createRouter } from "@tanstack/react-router";

import { NotFound } from "#/components/layout/not-found";
import { deLocalizeUrl, localizeUrl } from "#/paraglide/runtime";

import { routeTree } from "./routeTree.gen";

export function getRouter() {
	return createRouter({
		routeTree,
		// Pages are written once: /es/privacy opens the route /privacy, and links get their /es back.
		rewrite: {
			input: ({ url }) => deLocalizeUrl(url),
			output: ({ url }) => localizeUrl(url),
		},
		scrollRestoration: true,
		defaultPreload: "intent",
		defaultNotFoundComponent: NotFound,
	});
}

declare module "@tanstack/react-router" {
	interface Register {
		router: ReturnType<typeof getRouter>;
	}
}
