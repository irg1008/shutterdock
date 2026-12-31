import { expect, type Page, test } from "@playwright/test";

const PAGES = ["/", "/cameras", "/example", "/support", "/brand", "/privacy", "/terms"];

async function open(page: Page, path: string) {
	const problems: string[] = [];
	page.on("console", (message) => {
		if (message.type() === "error") problems.push(message.text());
	});
	page.on("pageerror", (error) => problems.push(error.message));
	await page.goto(path);
	await page.waitForSelector("html[data-hydrated]");
	return problems;
}

for (const path of PAGES) {
	test(`${path} opens in both languages and fits the screen`, async ({ page }) => {
		for (const [address, language] of [
			[path, "en"],
			[`/es${path}`.replace(/\/$/, ""), "es"],
		] as const) {
			const problems = await open(page, address);
			await expect(page.locator("html")).toHaveAttribute("lang", language);
			await expect(page.locator("h1")).toHaveCount(1);
			// What search engines and shared links read.
			await expect(page).toHaveTitle(/Sunpier/);
			await expect(page.locator('meta[name="description"]')).toHaveAttribute("content", /.{40,}/);
			await expect(page.locator('link[rel="canonical"]')).toHaveAttribute(
				"href",
				`https://sunpier.app${address}`,
			);
			await expect(page.locator('link[rel="alternate"]')).toHaveCount(3);
			// Not window.innerWidth: a phone zooms out to show a page that is too wide.
			const all = await page.evaluate(() => document.documentElement.scrollWidth);
			expect(all).toBeLessThanOrEqual(page.viewportSize()?.width ?? 0);
			expect(problems).toEqual([]);
		}
	});
}

test.describe("with a Spanish browser", () => {
	test.use({ locale: "es-ES" });

	test("the site is in Spanish, and stays so", async ({ page }) => {
		await open(page, "/");
		await expect(page).toHaveURL(/\/es\/?$/);
		await page.getByRole("navigation").getByRole("link", { name: "Ayuda" }).click();
		await expect(page).toHaveURL(/\/es\/support$/);
		await expect(page.getByRole("heading", { level: 1 })).toHaveText("¿Qué ha fallado?");
	});
});

test("a script that isn't ours can't run", async ({ page }) => {
	await open(page, "/");
	const ran = await page.evaluate(() => {
		const script = document.createElement("script");
		script.textContent = "window.stranger = true";
		document.body.appendChild(script);
		return "stranger" in window;
	});
	expect(ran).toBe(false);
});

test("addresses that the app knows lead on", async ({ request }) => {
	for (const path of ["/new", "/camera-report", "/problem", "/source", "/es/problem"]) {
		const answer = await request.get(path, { maxRedirects: 0 });
		expect(answer.status()).toBe(302);
		expect(answer.headers().location).toMatch(/^https:\/\/github\.com\/sunpier-app\/sunpier/);
	}
	const sitemap = await (await request.get("/sitemap.xml")).text();
	for (const path of PAGES) expect(sitemap).toContain(`<loc>https://sunpier.app${path}</loc>`);
	expect((await request.get("/social.jpg")).ok()).toBe(true);
	const guide = await request.get("/brand/tokens.json");
	expect(guide.headers()["access-control-allow-origin"]).toBe("*");
	const { colors, logos } = await guide.json();
	expect(colors.sun).toBe("#ff7a1a");
	for (const url of [
		...Object.values<string>(logos),
		"https://sunpier.app/brand/sunpier-logos.zip",
	]) {
		expect((await request.get(new URL(url).pathname)).ok()).toBe(true);
	}
	const missing = await request.get("/nothing-here");
	expect(missing.status()).toBe(404);
});

test("the sun moves, and rises again after setting behind the mountains", async ({ page }) => {
	await page.emulateMedia({ reducedMotion: "reduce" });
	await open(page, "/");
	const sun = page.getByRole("button", { name: "Move the sun" });
	const middle = async () => {
		const box = await sun.boundingBox();
		if (!box) throw new Error("The sun isn't there");
		return { x: box.x + box.width / 2, y: box.y + box.height / 2 };
	};
	const home = await middle();
	await page.mouse.move(home.x, home.y);
	await page.mouse.down();
	await page.mouse.move(home.x - 120, home.y - 20, { steps: 4 });
	await page.mouse.up();
	const moved = await middle();
	expect(moved.x).toBeCloseTo(home.x - 120, 0);
	expect(moved.y).toBeCloseTo(home.y - 20, 0);

	const mountain = await page.locator("[data-land]").evaluate((image: HTMLImageElement) => {
		const box = image.getBoundingClientRect();
		return { x: box.x + box.width * 0.62, y: box.y + box.height * 0.36 };
	});
	const shine = () =>
		sun.evaluate((it) => Number(getComputedStyle(it).getPropertyValue("--shine")));
	await page.mouse.move(moved.x, moved.y);
	await page.mouse.down();
	await page.mouse.move(mountain.x, mountain.y, { steps: 4 });
	await expect.poll(shine).toBeLessThan(0.1);
	await page.mouse.up();
	await expect.poll(async () => Math.round((await middle()).x - home.x)).toBe(0);
	await expect.poll(shine).toBe(1);

	await sun.focus();
	await page.keyboard.press("ArrowLeft");
	await expect.poll(async () => Math.round((await middle()).x - home.x)).toBe(-24);
	await page.keyboard.press("Escape");
	await expect.poll(async () => Math.round((await middle()).x - home.x)).toBe(0);
});

test("the example goes from the name to the app and back to the start", async ({ page }) => {
	await open(page, "/");
	await page.getByRole("link", { name: "See an example" }).first().click();
	await expect(page).toHaveURL(/\/example$/);
	const scrollTo = (screens: number) =>
		page.evaluate((to) => {
			const stage = document.querySelector("main > div")?.clientHeight ?? 0;
			window.scrollTo({ top: to * stage, behavior: "instant" });
		}, screens);
	const opacity = (text: string) =>
		page
			.getByRole("heading", { name: text })
			.evaluate((title) => Number(getComputedStyle(title.parentElement ?? title).opacity));

	expect(await opacity("Get every new photo.")).toBe(0);
	await scrollTo(5.2);
	await expect.poll(() => opacity("Get every new photo.")).toBeGreaterThan(0.95);
	await expect.poll(() => opacity("Pick your camera.")).toBe(0);
	// The editor stands still beside its text before the looks take the photo over.
	await scrollTo(6.4);
	await expect.poll(() => opacity("Edit every detail.")).toBeGreaterThan(0.95);
	await expect.poll(() => opacity("Get every new photo.")).toBe(0);
	await scrollTo(20);
	await page.getByRole("link", { name: "Back to the start" }).click();
	await expect(page).toHaveURL(/:\d+\/$/);
});

test("answers open one at a time", async ({ page }) => {
	await open(page, "/support");
	await expect(page.getByText("RESIZE IMAGE FOR SMARTPHONE")).toBeVisible();
	await page.getByText("Refunds and cancelling").click();
	await expect(page.getByText("Apple handles both.")).toBeVisible();
	await expect(page.getByText("RESIZE IMAGE FOR SMARTPHONE")).toBeHidden();
});

test("the curve, the light and the crop work", async ({ page }) => {
	await page.emulateMedia({ reducedMotion: "reduce" });
	await open(page, "/");
	const drag = async (name: string, x: number, y: number) => {
		const it = page.getByRole("button", { name, exact: true });
		await it.evaluate((button) => button.scrollIntoView({ block: "center", behavior: "instant" }));
		const box = await it.boundingBox();
		if (!box) throw new Error(`${name} isn't there`);
		const from = { x: box.x + box.width / 2, y: box.y + box.height / 2 };
		await page.mouse.move(from.x, from.y);
		await page.mouse.down();
		await page.mouse.move(from.x + x, from.y + y, { steps: 4 });
		await page.mouse.up();
		const now = await it.boundingBox();
		return { x: (now?.x ?? 0) - box.x, y: (now?.y ?? 0) - box.y };
	};

	const filter = () =>
		page.locator("[data-curved]").evaluate((image) => getComputedStyle(image).filter);
	const before = await filter();
	const point = await drag("Point 3 of the curve", 20, 60);
	expect(point.x).toBeCloseTo(20, 0);
	expect(point.y).toBeCloseTo(60, 0);
	expect(await filter()).not.toBe(before);

	const light = await drag("Move the light", -80, 40);
	expect(light.x).toBeCloseTo(-80, 0);
	expect(light.y).toBeCloseTo(40, 0);

	const crop = page.locator("[data-crop]");
	const whole = await crop.boundingBox();
	await drag("Top left corner", 90, 50);
	const smaller = await crop.boundingBox();
	expect((whole?.width ?? 0) - (smaller?.width ?? 0)).toBeCloseTo(90, 0);
	expect((whole?.height ?? 0) - (smaller?.height ?? 0)).toBeCloseTo(50, 0);
	await drag("Move the crop", -500, 0);
	const moved = await crop.boundingBox();
	expect(moved?.x).toBeCloseTo(whole?.x ?? 0, 0);
	expect(moved?.width).toBeCloseTo(smaller?.width ?? 0, 0);
});

test("the beta takes an email, also twice, and nothing else", async ({ page }) => {
	await open(page, "/");
	const join = () =>
		page.getByRole("dialog").getByRole("button", { name: "Join the beta" }).click();
	for (let time = 0; time < 2; time++) {
		await page.reload();
		await page.waitForSelector("html[data-hydrated]");
		await page.getByRole("button", { name: "Join the beta" }).first().click();
		await page.getByLabel("Email").fill("not an email");
		await join();
		await expect(page.getByRole("alert")).toHaveText(/doesn't look like/);
		await page.getByLabel("Email").fill("Tester@Example.com");
		await join();
		await expect(page.getByRole("dialog")).toContainText("You're on the list.");
	}
	await page.getByRole("button", { name: "Close" }).click();
	await expect(page.getByRole("dialog")).toBeHidden();
});

test("sunpier.app/beta opens the dialog, once", async ({ page }) => {
	await open(page, "/beta");
	const dialog = page.getByRole("dialog");
	await expect(dialog.getByLabel("Email")).toBeVisible();
	await page.getByRole("button", { name: "Close" }).click();
	await expect(dialog).toBeHidden();
	await expect(page).not.toHaveURL(/#/);
	await page.reload();
	await page.waitForSelector("html[data-hydrated]");
	await expect(dialog).toBeHidden();
});

test("the beta dialog stays above the keyboard", async ({ page }) => {
	await open(page, "/");
	await page.getByRole("button", { name: "Join the beta" }).first().click();
	const dialog = page.getByRole("dialog");
	await expect(dialog).toBeVisible();
	// No browser here has a keyboard on the screen, so this says that one takes the lower part.
	const free = await page.evaluate(() => {
		const seen = window.visualViewport;
		if (!seen) return 0;
		const height = innerHeight * 0.62;
		Object.defineProperty(seen, "height", { value: height });
		seen.dispatchEvent(new Event("resize"));
		return height;
	});
	await expect
		.poll(async () => {
			const box = await dialog.boundingBox();
			return box ? Math.abs(box.y + box.height / 2 - free / 2) : 999;
		})
		.toBeLessThan(2);
	const box = await dialog.boundingBox();
	expect((box?.y ?? 0) + (box?.height ?? 999)).toBeLessThanOrEqual(free);
});

test.describe("with a browser in Spanish", () => {
	test.use({ locale: "es-ES" });

	test("sunpier.app/beta opens the dialog in Spanish", async ({ page }) => {
		await open(page, "/beta");
		await expect(page).toHaveURL(/\/es\/?#beta$/);
		await expect(page.getByRole("dialog").getByLabel("Correo")).toBeVisible();
	});

	test("the beta takes an email", async ({ page }) => {
		await open(page, "/");
		await expect(page).toHaveURL(/\/es\/?$/);
		await page.getByRole("button", { name: "Probar la beta" }).first().click();
		await page.getByLabel("Correo").fill("prueba@example.com");
		await page.getByRole("dialog").getByRole("button", { name: "Probar la beta" }).click();
		await expect(page.getByRole("dialog")).toContainText("Ya estás en la lista.");
	});
});

test("the name moves to the example and back, and the first screen opens at the top", async ({
	page,
}) => {
	const problems = await open(page, "/");
	await page.getByRole("link", { name: "See an example" }).first().click();
	await expect(page).toHaveURL(/\/example$/);
	await page.evaluate(() => scrollTo(0, 3 * innerHeight));
	await page.getByRole("link", { name: "Close the example" }).click();
	await expect(page).toHaveURL(/\/$/);
	await expect.poll(() => page.evaluate(() => scrollY)).toBe(0);
	expect(problems).toEqual([]);
});

test("a color of the brand page can be copied", async ({ page, context }) => {
	await context.grantPermissions(["clipboard-read", "clipboard-write"]);
	await open(page, "/brand");
	await page.getByRole("button", { name: "Copy #ff7a1a" }).click();
	await expect(page.getByText("Copied")).toBeVisible();
	expect(await page.evaluate(() => navigator.clipboard.readText())).toBe("#ff7a1a");
});
