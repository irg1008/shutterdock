import { bindings, defineConfig } from "cf/config";

/** A second website to try things on, with a beta list of its own. */
const isStaging = process.env.STAGE === "staging";
/** Hears about new testers. Kept out of this public file, and has to be a verified address at Cloudflare. */
const owner = process.env.OWNER_EMAIL ?? "";

export default defineConfig({
	worker: {
		name: isStaging ? "sunpier-staging" : "sunpier",
		compatibilityDate: "2026-12-08",
		compatibilityFlags: ["nodejs_compat"],
		entrypoint: "./src/server.ts",
		domains: isStaging ? ["stg.sunpier.app"] : ["sunpier.app", "www.sunpier.app"],
		observability: { enabled: true },
		env: {
			// Made by the first upload. Where it is can't be changed later.
			DB: bindings.d1({ name: isStaging ? "sunpier-staging" : "sunpier", jurisdiction: "eu" }),
			BETA_LIMIT: bindings.rateLimit({
				namespace: isStaging ? "2" : "1",
				simple: { limit: 10, period: 60 },
			}),
			OWNER_EMAIL: bindings.text(owner),
			MAIL: bindings.sendEmail({ allowedSenderAddresses: ["beta@sunpier.app"] }),
		},
	},
});
