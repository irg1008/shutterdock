export const LANGUAGES = ["en", "es"] as const;
export type Language = (typeof LANGUAGES)[number];

function isLanguage(text: string | undefined): text is Language {
	return LANGUAGES.some((language) => language === text);
}

/** The first language of the browser that the site has. "es-MX;q=0.9" counts as Spanish. */
export function preferredLanguage(header: string | null): Language {
	const wanted = (header ?? "")
		.split(",")
		.map((part) => {
			const [tag = "", ...settings] = part.trim().split(";");
			const weight = settings.map((s) => s.trim()).find((s) => s.startsWith("q="));
			return {
				language: tag.toLowerCase().split("-")[0],
				weight: weight ? Number(weight.slice(2)) : 1,
			};
		})
		.filter((item) => item.weight > 0)
		.toSorted((a, b) => b.weight - a.weight);
	return wanted.map((item) => item.language).find(isLanguage) ?? "en";
}

/**
 * Where to send someone who opens an address without a language, or undefined to stay.
 * An address in /es stays Spanish for everyone, so a shared link looks the same to both people.
 */
export function languageRedirect(url: URL, headers: Headers): string | undefined {
	if (url.pathname === "/es" || url.pathname.startsWith("/es/")) return undefined;
	const language = preferredLanguage(headers.get("accept-language"));
	if (language === "en") return undefined;
	return `/${language}${url.pathname === "/" ? "" : url.pathname}${url.search}`;
}
