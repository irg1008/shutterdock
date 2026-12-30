import { compile, type CompilerOptions } from "@inlang/paraglide-js";

/** English at /, Spanish at /es. Vite uses it too, so both ways of compiling give the same code. */
export const i18n: CompilerOptions = {
	project: "./project.inlang",
	outdir: "./src/paraglide",
	strategy: ["url", "baseLocale"],
	emitTsDeclarations: true,
	// By default Vite writes other files here than compile() does, and each would break the site for the other.
	outputStructure: "message-modules",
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
