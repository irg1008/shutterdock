import { defineConfig, devices } from "@playwright/test";

/** Runs against the built site, as visitors get it. On a computer without Playwright's browsers: CHANNEL=msedge. */
export default defineConfig({
	testDir: "./e2e",
	fullyParallel: true,
	forbidOnly: !!process.env.CI,
	reporter: process.env.CI ? [["list"], ["html", { open: "never" }]] : "list",
	use: {
		baseURL: "http://localhost:4173",
		trace: "retain-on-failure",
		...(process.env.CHANNEL && { channel: process.env.CHANNEL }),
	},
	projects: [
		{ name: "computer", use: { ...devices["Desktop Chrome"] } },
		{ name: "phone", use: { ...devices["Pixel 7"] } },
	],
	webServer: {
		command: "bun run build && bun run preview --port 4173 --strictPort",
		url: "http://localhost:4173",
		reuseExistingServer: !process.env.CI,
		timeout: 120_000,
	},
});
