/** The one place that knows where the code lives. */
const REPOSITORY = "https://github.com/sunpier-app/sunpier";

export const SUPPORT_EMAIL = "help@sunpier.app";

/** Where Sunpier posts. The footer shows them by name. */
export const SOCIALS = {
	Instagram: "https://www.instagram.com/sunpier.app/",
	TikTok: "https://www.tiktok.com/@sunpier.app",
};

/**
 * Short addresses that send people on. The iPhone app only knows these, so where they lead can change
 * without a new version of the app. It knows /cameras too, which is a page of this site.
 * Never remove one: older versions keep using it.
 */
export const REDIRECTS: Record<string, string> = {
	"/new": `${REPOSITORY}/releases`,
	"/camera-report": `${REPOSITORY}/issues/new?template=camera.yml`,
	"/problem": `${REPOSITORY}/issues/new?template=bug.yml`,
	"/source": REPOSITORY,
	// For posts and bios, so an account can get another name.
	"/instagram": SOCIALS.Instagram,
	"/tiktok": SOCIALS.TikTok,
};

export function redirectFor(path: string): string | undefined {
	const plain = path.replace(/^\/es(?=\/)/, "").replace(/\/$/, "");
	return Object.hasOwn(REDIRECTS, plain) ? REDIRECTS[plain] : undefined;
}
