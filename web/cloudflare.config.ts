import { defineConfig } from "cf/config";

export default defineConfig({
	worker: {
		name: "sunpier",
		compatibilityDate: "2026-12-08",
		compatibilityFlags: ["nodejs_compat"],
		entrypoint: "./src/server.ts",
		domains: ["sunpier.app", "www.sunpier.app"],
		observability: { enabled: true },
	},
});
