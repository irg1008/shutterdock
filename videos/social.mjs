// Renders the video for TikTok, Reels and Shorts with HyperFrames: node videos/social.mjs <en|es> <out.mp4>
import { spawnSync } from "node:child_process";
import { copyFileSync, cpSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

// English is written in the video itself.
const TEXTS = {
	en: {},
	es: {
		shot: "Hecha.",
		sent: "Enviada.",
		sent_sub: "A tamaño completo, directa de la cámara.",
		edited: "Editada.",
		looks: "Ocho looks de película.",
		light: "La luz, donde tú quieras.",
		posted: "Publicada.",
		posted_sub: "Y te acordarás de dónde.",
		end: "De la cámara a tus redes.",
		beta: "Prueba la beta en sunpier.app",
		pro: "Los looks de película son parte de Pro",
		word_size: "208px",
	},
};
const [language, out] = process.argv.slice(2);
const texts = TEXTS[language];
if (!texts || !out) throw new Error("Needs a language, en or es, and a name for the video");

const here = (path) => fileURLToPath(new URL(path, import.meta.url));
const project = mkdtempSync(join(tmpdir(), "sunpier-social-"));
try {
	cpSync(here("social"), project, { recursive: true });
	cpSync(here("../web/public/photos"), join(project, "assets"), { recursive: true });
	cpSync(here("../web/public/screens"), join(project, "assets"), { recursive: true });
	copyFileSync(here("../web/public/icon.png"), join(project, "assets/icon.png"));
	copyFileSync(
		here(
			"../web/node_modules/@fontsource-variable/funnel-display/files/funnel-display-latin-wght-normal.woff2",
		),
		join(project, "assets/funnel.woff2"),
	);
	const variables = join(project, "texts.json");
	writeFileSync(variables, JSON.stringify(texts));
	const { status } = spawnSync(
		`npx --yes hyperframes@0.10.82 render "${project}" --quality delivery --variables "${variables}" --output "${resolve(out)}"`,
		{
			shell: true,
			stdio: "inherit",
			env: { ...process.env, HYPERFRAMES_NO_TELEMETRY: "1" },
		},
	);
	if (status !== 0) throw new Error("HyperFrames could not render the video");
} finally {
	rmSync(project, { recursive: true, force: true });
}
