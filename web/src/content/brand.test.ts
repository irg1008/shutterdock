import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";

import tokens from "../../../design/brand/tokens.json";
import { brandFiles } from "../../scripts/brand";
import { COLORS } from "./brand";

const color = (name: string) => tokens.color.tokens.find((token) => token.name === name)?.value;

test("the site has the files of the brand guide", () => {
	for (const [file, content] of brandFiles()) {
		const here = readFileSync(join(import.meta.dir, "../../public/brand", file));
		// Git may change the line ends of texts on Windows.
		const same = /\.(woff2|png)$/.test(file)
			? here.equals(content)
			: here.toString().replaceAll("\r\n", "\n") === content.toString();
		expect(same, `${file} differs. Run: bun scripts/brand.ts`).toBe(true);
	}
});

test("the brand page and the site's own colors are those of the guide", () => {
	for (const { name, hex } of COLORS) expect(color(name.toLowerCase())).toBe(hex);
	const css = readFileSync(join(import.meta.dir, "../styles.css"), "utf8");
	for (const name of ["night", "ink", "cream", "sun", "dim"]) {
		expect(css).toContain(`--color-${name}: ${color(name)};`);
	}
});
