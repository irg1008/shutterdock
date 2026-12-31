import startEntry from "@tanstack/react-start/server-entry";

import { languageRedirect } from "#/lib/language";
import { redirectFor } from "#/lib/links";
import { paraglideMiddleware } from "#/paraglide/server";

const HEADERS = {
	"content-security-policy": "frame-ancestors 'none'; base-uri 'self'; form-action 'self'",
	"permissions-policy": "camera=(), microphone=(), geolocation=()",
	"referrer-policy": "strict-origin-when-cross-origin",
	"strict-transport-security": "max-age=31536000",
	"x-content-type-options": "nosniff",
};

/** Always temporary, since a browser remembers a permanent one forever. */
function sendTo(location: string, status = 302) {
	return new Response(null, {
		status,
		headers: { ...HEADERS, location, "cache-control": "no-store" },
	});
}

export default {
	async fetch(request) {
		const url = new URL(request.url);
		if (url.hostname === "www.sunpier.app") {
			return sendTo(`https://sunpier.app${url.pathname}${url.search}`);
		}

		const away = redirectFor(url.pathname);
		if (away) return sendTo(away);

		// Only opening a page. A form that is sent would lose its data on the way.
		const translated = request.method === "GET" && languageRedirect(url, request.headers);
		if (translated) return sendTo(translated);

		const page = await paraglideMiddleware(request, () => startEntry.fetch(request));
		const response = new Response(page.body, page);
		for (const [name, value] of Object.entries(HEADERS)) response.headers.set(name, value);
		response.headers.append("vary", "accept-language");
		// Search engines should only find the real website.
		if (url.hostname === "stg.sunpier.app") response.headers.set("x-robots-tag", "noindex");
		return response;
	},
} satisfies ExportedHandler<Env>;
