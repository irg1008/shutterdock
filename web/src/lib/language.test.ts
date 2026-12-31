import { describe, expect, test } from "bun:test";

import { languageRedirect, preferredLanguage } from "./language";
import { redirectFor } from "./links";

const open = (path: string, headers: Record<string, string>) =>
	languageRedirect(new URL(path, "https://sunpier.app"), new Headers(headers));

describe("preferredLanguage", () => {
	test("takes the first language that the site has", () => {
		expect(preferredLanguage("es-MX,es;q=0.9,en;q=0.8")).toBe("es");
		expect(preferredLanguage("fr-FR,fr;q=0.9,es;q=0.5,en;q=0.4")).toBe("es");
		expect(preferredLanguage("en-US,en;q=0.9,es;q=0.8")).toBe("en");
	});

	test("goes by weight, not by order, and ignores refused ones", () => {
		expect(preferredLanguage("en;q=0.2, es;q=0.7")).toBe("es");
		expect(preferredLanguage("es;q=0, en")).toBe("en");
	});

	test("is English when nothing fits or nothing is said", () => {
		expect(preferredLanguage("ja")).toBe("en");
		expect(preferredLanguage(null)).toBe("en");
	});
});

describe("languageRedirect", () => {
	test("sends a Spanish browser to the Spanish page", () => {
		expect(open("/", { "accept-language": "es-ES" })).toBe("/es");
		expect(open("/privacy?from=app", { "accept-language": "es-ES" })).toBe("/es/privacy?from=app");
	});

	test("leaves a shared Spanish link alone", () => {
		expect(open("/es", { "accept-language": "en-US" })).toBeUndefined();
		expect(open("/es/support", { "accept-language": "en-US" })).toBeUndefined();
	});
});

describe("redirectFor", () => {
	test("the short addresses for posts and bios", () => {
		expect(redirectFor("/instagram")).toStartWith("https://www.instagram.com/");
		expect(redirectFor("/tiktok/")).toStartWith("https://www.tiktok.com/@");
		expect(redirectFor("/beta")).toBe("/#beta");
	});

	test("knows every address in the app's settings", () => {
		for (const path of ["/new", "/camera-report", "/problem", "/source"]) {
			expect(redirectFor(path)).toStartWith("https://github.com/");
			expect(redirectFor(`/es${path}`)).toBe(redirectFor(path));
			expect(redirectFor(`${path}/`)).toBe(redirectFor(path));
		}
	});

	test("leaves the site's own pages alone", () => {
		for (const path of [
			"/",
			"/es",
			"/cameras",
			"/es/cameras",
			"/privacy",
			"/es/terms",
			"/constructor",
			"/newest",
		]) {
			expect(redirectFor(path)).toBeUndefined();
		}
	});
});
