import { createRootRoute, HeadContent, Outlet, Scripts } from "@tanstack/react-router";
import { type ReactNode, useEffect } from "react";

import { m } from "#/paraglide/messages";
import { getLocale } from "#/paraglide/runtime";

import appCss from "#/styles.css?url";

export const Route = createRootRoute({
	head: () => ({
		meta: [
			{ charSet: "utf-8" },
			{ name: "viewport", content: "width=device-width, initial-scale=1, viewport-fit=cover" },
		],
		links: [
			{ rel: "stylesheet", href: appCss },
			{ rel: "icon", href: "/icon.png", type: "image/png" },
			{ rel: "apple-touch-icon", href: "/apple-touch-icon.png" },
		],
	}),
	shellComponent: Document,
	component: Layout,
});

function Document({ children }: { children: ReactNode }) {
	return (
		<html lang={getLocale()}>
			<head>
				<HeadContent />
			</head>
			<body>
				{children}
				<Scripts />
			</body>
		</html>
	);
}

function Layout() {
	// The browser tests wait for this before they touch anything.
	useEffect(() => {
		document.documentElement.dataset.hydrated = "true";
	}, []);
	return (
		<>
			<a
				href="#content"
				className="fixed top-2 left-2 z-60 -translate-y-20 rounded-full bg-cream px-5 py-3 text-ink focus:translate-y-0"
			>
				{m.skip()}
			</a>
			<Outlet />
		</>
	);
}
