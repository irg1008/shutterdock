import { bindings, defineConfig } from "cf/config";

export default defineConfig({
	worker: {
		name: "sunpier",
		compatibilityDate: "2026-12-08",
		compatibilityFlags: ["nodejs_compat"],
		entrypoint: "./src/server.ts",
		domains: ["sunpier.app", "www.sunpier.app"],
		observability: { enabled: true },
		env: {
			// Made by the first upload. Where it is can't be changed later.
			DB: bindings.d1({ name: "sunpier", jurisdiction: "eu" }),
			BETA_LIMIT: bindings.rateLimit({ namespace: "1", simple: { limit: 10, period: 60 } }),
		},
	},
});
