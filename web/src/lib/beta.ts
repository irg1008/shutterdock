import { createServerFn } from "@tanstack/react-start";
import { getRequestHeader } from "@tanstack/react-start/server";
import { env, waitUntil } from "cloudflare:workers";

import { hint } from "#/lib/hint";

/** Only an email that arrives proves an address, so this just catches what was typed wrong. */
export const isEmail = (text: string) =>
	text.length <= 254 && /^[^\s@]+@[^\s@.]+(\.[^\s@.]+)+$/.test(text.trim());

const TABLE = `CREATE TABLE IF NOT EXISTS beta (
	email TEXT PRIMARY KEY,
	language TEXT NOT NULL,
	joined TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
)`;

/** Tells the owner. Runs after the answer, so a problem here only shows in the log at Cloudflare. */
async function tellOwner(email: string, language: string) {
	if (!env.OWNER_EMAIL) return;
	const count = await env.DB.prepare("SELECT COUNT(*) FROM beta").first<number>("COUNT(*)");
	await env.MAIL.send({
		from: { name: "Sunpier", email: "beta@sunpier.app" },
		to: env.OWNER_EMAIL,
		subject: `New beta tester, ${count} in total`,
		text: `${hint(email)} joined the beta, in ${language === "es" ? "Spanish" : "English"}.\n\n${count} on the list now.`,
	});
}

/** Puts someone on the list of testers. It never tells whether an address was on it before. */
export const joinBeta = createServerFn({ method: "POST" })
	.validator((data: { email: string; language: string }) => {
		if (typeof data?.email !== "string" || !isEmail(data.email)) throw new Error("No email");
		return {
			email: data.email.trim().toLowerCase(),
			language: data.language === "es" ? "es" : "en",
		};
	})
	.handler(async ({ data }) => {
		const visitor = getRequestHeader("cf-connecting-ip") ?? "local";
		const { success } = await env.BETA_LIMIT.limit({ key: visitor });
		if (!success) throw new Error("Too many");
		const [, added] = await env.DB.batch([
			env.DB.prepare(TABLE),
			env.DB.prepare(
				"INSERT INTO beta (email, language) VALUES (?, ?) ON CONFLICT DO NOTHING",
			).bind(data.email, data.language),
		]);
		if (added?.meta.changes) waitUntil(tellOwner(data.email, data.language));
	});
