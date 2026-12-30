import { createFileRoute } from "@tanstack/react-router";

import { Header, Page } from "#/components/layout/page";
import { Questions } from "#/components/questions";
import { Button } from "#/components/ui/button";
import { support } from "#/content/support";
import { SUPPORT_EMAIL } from "#/lib/links";
import { page } from "#/lib/page";
import { m } from "#/paraglide/messages";
import { getLocale } from "#/paraglide/runtime";

export const Route = createFileRoute("/support")({
	head: () => page("/support", m.nav_support(), m.support_text()),
	component: Support,
});

function Support() {
	const { steps, still, answers } = support[getLocale()];
	return (
		<Page
			header={
				<div className="bg-sun">
					<Header dot="fill-cream" />
					<div className="shell pt-[clamp(3rem,7vw,6.5rem)] pb-[clamp(3.5rem,7vw,6.5rem)]">
						<h1 className="text-huge">{m.support_title()}</h1>
						<p className="mt-6.5 max-w-[30em] text-[clamp(1.125rem,1.6vw,1.375rem)] leading-[1.45]">
							{m.support_text()}
						</p>
						<div className="mt-7.5 flex flex-wrap gap-3">
							<Button asChild variant="ink">
								<a href={`mailto:${SUPPORT_EMAIL}`}>{SUPPORT_EMAIL}</a>
							</Button>
							<Button asChild variant="cream">
								<a href="/problem">{m.footer_report()}</a>
							</Button>
						</div>
					</div>
				</div>
			}
		>
			<div className="shell grid items-start gap-x-18 gap-y-14 gap-y-section lg:grid-cols-2">
				<section>
					<h2 className="text-heading">{m.support_connect()}</h2>
					<ol className="mt-7 divide-y-2 divide-ink border-y-2 border-ink">
						{steps.map((step, place) => (
							<li key={step} className="grid grid-cols-[3.25rem_1fr] py-4.5">
								<span aria-hidden className="font-display text-[1.6rem] leading-none font-semibold">
									{place + 1}
								</span>
								{step}
							</li>
						))}
					</ol>
					<p className="mt-5.5">{still}</p>
				</section>
				<section>
					<h2 className="mb-7 text-heading">{m.support_other()}</h2>
					<Questions items={answers} isFirstOpen />
				</section>
			</div>
		</Page>
	);
}
