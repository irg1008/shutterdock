import { compile, type CompilerOptions } from "@inlang/paraglide-js";

/** English at /, Spanish at /es. Vite uses it too, so both ways of compiling give the same code. */
export const i18n: CompilerOptions = {
	project: "./project.inlang",
	outdir: "./src/paraglide",
	strategy: ["url", "baseLocale"],
	emitTsDeclarations: true,
	urlPatterns: [
		{
			pattern: "/:path(.*)?",
			localized: [
				["es", "/es/:path(.*)?"],
				["en", "/:path(.*)?"],
			],
		},
	],
};

if (import.meta.main) await compile(i18n);
