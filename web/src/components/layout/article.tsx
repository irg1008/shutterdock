import type { ReactNode } from "react";

import { Page } from "#/components/layout/page";
import { m } from "#/paraglide/messages";
import { getLocale } from "#/paraglide/runtime";

/** A page of plain text. The date is a day such as 2026-12-30. */
export function Article({
	title,
	updated,
	children,
}: {
	title: string;
	updated: string;
	children: ReactNode;
}) {
	const date = new Date(updated).toLocaleDateString(getLocale(), {
		dateStyle: "long",
		timeZone: "UTC",
	});
	return (
		<Page>
			<article className="shell gap-y-section pt-[clamp(3rem,7vw,6.5rem)]">
				<h1 className="text-huge">{title}</h1>
				<p className="mt-6 text-xl">{m.updated({ date })}</p>
				<div className="mt-[clamp(3rem,6vw,5.5rem)] space-y-5 [&_a]:font-semibold [&_a]:underline [&_a]:underline-offset-4 [&_h2]:pt-10 [&_h2]:text-heading [&_li]:pl-1 [&_ol]:list-decimal [&_ul]:max-w-[40em] [&_ul]:list-disc [&_ul]:space-y-2 [&_ul]:pl-6 [&>ol]:pl-6 [&>p]:max-w-[40em]">
					{children}
				</div>
			</article>
		</Page>
	);
}

/** What goes where, one line for each. */
export function Facts({ items }: { items: readonly (readonly [what: string, where: string])[] }) {
	return (
		<dl className="divide-y-2 divide-ink border-y-2 border-ink">
			{items.map(([what, where]) => (
				<div key={what} className="grid gap-x-18 gap-y-1.5 py-6 md:grid-cols-2">
					<dt className="font-display text-2xl leading-tight font-semibold tracking-tight">
						{what}
					</dt>
					<dd>{where}</dd>
				</div>
			))}
		</dl>
	);
}
