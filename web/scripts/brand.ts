/** Copies design/brand into the site, where every file keeps its address. Run it after changing the guide: bun scripts/brand.ts */
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

import tokens from "../../design/brand/tokens.json";

const GUIDE = join(import.meta.dir, "../../design/brand");
const SITE = join(import.meta.dir, "../public/brand");
const URL = "https://sunpier.app/brand/";

const read = (path: string) => readFileSync(join(GUIDE, path));
const values = (list: { name: string; value: string }[], prefix = "") =>
	Object.fromEntries(list.map(({ name, value }) => [name.replace(prefix, ""), value]));
const svgs = (group: string) =>
	readdirSync(join(GUIDE, "assets", group))
		.filter((name) => name.endsWith(".svg"))
		.toSorted();
const addresses = (files: string[]) =>
	Object.fromEntries(files.map((file) => [file.replace(/\.\w+$/, ""), URL + file]));

/** Every file of the site's brand folder that comes from the guide. Other apps read tokens.json, so only add to it. */
export function brandFiles(): Map<string, Buffer> {
	const lines = (path: string) => Buffer.from(read(path).toString().replaceAll("\r\n", "\n"));
	const { families, fonts, groups } = tokens.type;
	const answer = {
		version: tokens.version,
		colors: values(tokens.color.tokens),
		spacing: values(tokens.spacing.tokens, "space-"),
		radius: values(tokens.radius.tokens, "radius-"),
		fonts: {
			families,
			files: Object.fromEntries(fonts.map(({ family, file }) => [family, URL + file])),
			styles: Object.fromEntries(
				groups.flatMap(({ family, styles }) =>
					styles.map(({ name, sample: _, usage: __, ...style }) => [name, { family, ...style }]),
				),
			),
		},
		logos: addresses(svgs("Logos")),
		icons: addresses(svgs("Icons")),
		appIcon: `${URL}app-icon.png`,
	};
	return new Map([
		...["Logos", "Icons"].flatMap((group) =>
			svgs(group).map((file) => [file, lines(`assets/${group}/${file}`)] as const),
		),
		...fonts.map(({ file }) => [file, read(file)] as const),
		["fonts/OFL.txt", lines("fonts/OFL.txt")],
		["app-icon.png", read("assets/App icons/orange.png")],
		["tokens.json", Buffer.from(`${JSON.stringify(answer, null, "\t")}\n`)],
	]);
}

if (import.meta.main) {
	mkdirSync(join(SITE, "fonts"), { recursive: true });
	for (const [file, content] of brandFiles()) writeFileSync(join(SITE, file), content);
}
