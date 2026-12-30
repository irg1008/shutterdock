import { SOCIALS } from "#/lib/links";
import { m } from "#/paraglide/messages";
import { getLocale, type Locale, localizeHref } from "#/paraglide/runtime";

const SITE = "https://sunpier.app";

const address = (path: string, locale: Locale) =>
	SITE + localizeHref(path, { locale }).replace(/(.)\/$/, "$1");

/** What search engines and shared links show for a page, with the same page in the other language. */
export function page(path: string, title?: string, description = m.site_description()) {
	const name = title ? `${title} · Sunpier` : m.site_title();
	const here = address(path, getLocale());
	return {
		meta: [
			{ title: name },
			{ name: "description", content: description },
			{ property: "og:title", content: name },
			{ property: "og:description", content: description },
			{ property: "og:url", content: here },
			{ property: "og:site_name", content: "Sunpier" },
			{ property: "og:type", content: "website" },
			{ property: "og:locale", content: getLocale() === "es" ? "es_ES" : "en_US" },
			{ property: "og:locale:alternate", content: getLocale() === "es" ? "en_US" : "es_ES" },
			{ property: "og:image", content: `${SITE}/social.jpg` },
			{ property: "og:image:width", content: "1200" },
			{ property: "og:image:height", content: "630" },
			{ property: "og:image:alt", content: m.photo_alt() },
			{ name: "twitter:card", content: "summary_large_image" },
		],
		links: [
			{ rel: "canonical", href: here },
			{ rel: "alternate", hrefLang: "en", href: address(path, "en") },
			{ rel: "alternate", hrefLang: "es", href: address(path, "es") },
			{ rel: "alternate", hrefLang: "x-default", href: address(path, "en") },
		],
	};
}

/** Tells search engines what Sunpier is. Prices, ratings and the store link come once it is in the App Store. */
export function about() {
	return {
		"@context": "https://schema.org",
		"@graph": [
			{ "@type": "WebSite", name: "Sunpier", url: SITE, inLanguage: ["en", "es"] },
			{
				"@type": "MobileApplication",
				name: "Sunpier",
				url: SITE,
				sameAs: Object.values(SOCIALS),
				description: m.site_description(),
				image: `${SITE}/apple-touch-icon.png`,
				operatingSystem: "iOS 26",
				applicationCategory: "PhotographyApplication",
				inLanguage: ["en", "es"],
			},
		],
	};
}
