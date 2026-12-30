import { createFileRoute } from "@tanstack/react-router";

import { Article } from "#/components/layout/article";
import { privacy, PRIVACY_UPDATED } from "#/content/privacy";
import { page } from "#/lib/page";
import { getLocale } from "#/paraglide/runtime";

export const Route = createFileRoute("/privacy")({
	head: () => page("/privacy", privacy[getLocale()].title),
	component: Privacy,
});

function Privacy() {
	const { heading, body } = privacy[getLocale()];
	return (
		<Article title={heading} updated={PRIVACY_UPDATED}>
			{body}
		</Article>
	);
}
