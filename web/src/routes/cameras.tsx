import { createFileRoute } from "@tanstack/react-router";

import { Page } from "#/components/layout/page";
import { Button } from "#/components/ui/button";
import { BRANDS, COMING } from "#/lib/cameras";
import { page } from "#/lib/page";
import { m } from "#/paraglide/messages";

export const Route = createFileRoute("/cameras")({
	head: () => page("/cameras", m.cameras_page(), m.cameras_text()),
	component: Cameras,
});

function Cameras() {
	return (
		<Page>
			<div className="shell pt-[clamp(3rem,7vw,6.5rem)]">
				<h1 className="text-huge">{m.cameras_title()}</h1>
				<p className="mt-6.5 max-w-[32em] text-[clamp(1.125rem,1.6vw,1.375rem)] leading-[1.45]">
					{m.cameras_text()}
				</p>
			</div>
			<ul className="mt-[clamp(3rem,6vw,5.5rem)] grid gap-1.5 sm:grid-cols-2 xl:grid-cols-4">
				{BRANDS.map((brand) => (
					<li
						key={brand.name()}
						className="flex flex-col justify-between gap-12 bg-sun px-[clamp(1.25rem,2vw,1.875rem)] py-7 sm:min-h-85"
					>
						<h2 className="text-[clamp(2.75rem,4.3vw,3.875rem)] leading-[0.95] tracking-[-0.04em]">
							{brand.name()}
						</h2>
						<div>
							<p className="text-[1.3rem] leading-[1.4]">
								{brand.series.map((series) => (
									<span key={series()} className="block">
										{series()}
									</span>
								))}
							</p>
							<p className="mt-4 border-t-2 border-ink pt-3.5">{brand.tested()}</p>
						</div>
					</li>
				))}
			</ul>
			<div className="shell grid gap-x-18 gap-y-14 gap-y-section lg:grid-cols-2">
				<section>
					<h2 className="text-heading">{m.untested_title()}</h2>
					<p className="mt-4 max-w-[28em]">{m.untested_text()}</p>
					<Button asChild variant="ink" className="mt-7.5">
						<a href="/camera-report">{m.cameras_try()}</a>
					</Button>
				</section>
				<section>
					<h2 className="text-heading">{m.coming_title()}</h2>
					<p className="mt-4 max-w-[28em]">{m.coming_text()}</p>
					<dl className="mt-7 divide-y-2 divide-ink border-y-2 border-ink">
						{COMING.map(([brand, series]) => (
							<div key={brand} className="flex justify-between gap-5 py-3">
								<dt className="font-semibold">{brand}</dt>
								<dd className="text-right">{series}</dd>
							</div>
						))}
					</dl>
				</section>
			</div>
		</Page>
	);
}
