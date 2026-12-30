import { createFileRoute } from "@tanstack/react-router";

import { Article } from "#/components/layout/article";
import { terms, TERMS_UPDATED } from "#/content/terms";
import { page } from "#/lib/page";
import { getLocale } from "#/paraglide/runtime";

export const Route = createFileRoute("/terms")({
	head: () => page("/terms", terms[getLocale()].title),
	component: Terms,
});

function Terms() {
	const { title, body } = terms[getLocale()];
	return (
		<Article title={title} updated={TERMS_UPDATED}>
			{body}
		</Article>
	);
}
