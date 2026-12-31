import { createFileRoute, Link } from "@tanstack/react-router";

import { Editing } from "#/components/editing";
import { Flare, Sun, useSun } from "#/components/hero-sun";
import { BetaButton } from "#/components/layout/beta-button";
import { Footer, Menu } from "#/components/layout/page";
import { Letters, WORD } from "#/components/logo";
import { PhoneTop } from "#/components/phone";
import { Questions } from "#/components/questions";
import { Button } from "#/components/ui/button";
import { BRANDS } from "#/lib/cameras";
import { about, page } from "#/lib/page";
import { LOOKS, photo } from "#/lib/photos";
import { m } from "#/paraglide/messages";

export const Route = createFileRoute("/")({
	head: () => ({
		...page("/"),
		scripts: [{ type: "application/ld+json", children: JSON.stringify(about()) }],
	}),
	component: Home,
});

const QUESTIONS = [
	[m.faq_camera_q, m.faq_camera_a],
	[m.faq_when_q, m.faq_when_a],
	[m.faq_android_q, m.faq_android_a],
	[m.faq_remote_q, m.faq_remote_a],
] as const;

function Hero() {
	const wide = "max(100vw, 45rem)";
	const [hero, handle] = useSun();
	return (
		<div className="@container">
			<header ref={hero} className="hero relative overflow-hidden">
				<img
					draggable={false}
					{...photo("original")}
					sizes={wide}
					alt={m.photo_alt()}
					fetchPriority="high"
					decoding="sync"
					className="hero-photo"
				/>
				<div className="hero-shade" />
				<h1 className="hero-name sink morph-name">
					<svg
						role="img"
						aria-label="Sunpier"
						viewBox={`0 -820 ${WORD.width} 1030`}
						className="block h-auto w-full overflow-visible"
					>
						<Letters className="fill-[#17110b]" />
					</svg>
				</h1>
				<Sun />
				{/* The same photo without its sky, so that the name stands behind the mountains. */}
				<div className="morph-land pointer-events-none absolute inset-0 overflow-hidden">
					<img
						draggable={false}
						{...photo("front")}
						sizes={wide}
						data-land
						alt=""
						fetchPriority="high"
						decoding="sync"
						className="hero-photo"
					/>
					{/* As dark as the photo behind, so that nobody sees them come and go. */}
					<div className="hero-photo hero-land-shade">
						<div className="hero-shade" />
					</div>
				</div>
				<Flare {...handle} />
				{/* In the same place as on the other pages. */}
				<Menu className="absolute top-5.5 right-(--edge) text-[#17110b]" />
				<div className="morph-words absolute inset-x-(--edge) bottom-[clamp(1.75rem,4vw,3.5rem)] flex flex-wrap items-end justify-between gap-x-15 gap-y-6">
					<p className="max-w-[11em] font-display text-[clamp(2.375rem,5vw,4.5rem)] leading-none font-semibold tracking-[-0.035em] text-balance">
						{m.hero_title()}
					</p>
					<div className="max-w-[27em]">
						<p className="text-[clamp(1.0625rem,1.4vw,1.25rem)] leading-[1.45]">{m.hero_text()}</p>
						<div className="mt-5.5 flex flex-wrap gap-3">
							<BetaButton opensByLink />
							<Button asChild variant="cream">
								<Link to="/example">{m.example()}</Link>
							</Button>
						</div>
					</div>
				</div>
			</header>
		</div>
	);
}

function Cameras() {
	return (
		<section className="overflow-hidden bg-sun pt-[clamp(4.5rem,9vw,8.5rem)] text-ink">
			<div className="shell grid items-end gap-x-18 gap-y-12 lg:grid-cols-2">
				<div className="lg:pb-28">
					<h2 className="text-title">{m.transfer_title()}</h2>
					<p className="mt-5.5 max-w-[30em] text-[clamp(1.125rem,1.5vw,1.3rem)]">
						{m.transfer_text()}
					</p>
					<ul className="mt-11 grid grid-cols-2 border-t-2 border-ink">
						{BRANDS.map((brand) => (
							<li
								key={brand.name()}
								className="flex min-h-44 flex-col justify-between gap-8 border-b-2 border-ink py-4.5 pr-3 odd:border-r-2 even:pl-[clamp(0.75rem,1.5vw,1.4rem)]"
							>
								<h3 className="text-[clamp(1.55rem,2.9vw,2.6rem)] leading-none tracking-[-0.03em]">
									{brand.name()}
								</h3>
								<p className="text-[clamp(1.0625rem,1.5vw,1.3rem)] leading-[1.4]">
									{brand.series.map((series) => (
										<span key={series()} className="block">
											{series()}
										</span>
									))}
								</p>
							</li>
						))}
					</ul>
					<p className="mt-5">
						<strong>{m.next()}</strong> {m.next_brands()}{" "}
						<Link to="/cameras" className="font-semibold underline underline-offset-4">
							{m.cameras_more()}
						</Link>
					</p>
				</div>
				<div className="flex justify-center">
					<PhoneTop>
						<img
							src="/screens/gallery.webp"
							alt={m.gallery_alt()}
							width={750}
							height={1625}
							loading="lazy"
							className="aspect-[750/1330] w-full rounded-t-[3rem] object-cover object-top"
						/>
					</PhoneTop>
				</div>
			</div>
		</section>
	);
}

function Looks() {
	return (
		<section className="pt-[clamp(4.5rem,9vw,8.5rem)]">
			<div className="shell flex flex-wrap items-end justify-between gap-x-15 gap-y-5">
				<h2 className="text-title">
					<span className="block">{m.looks_one()}</span> {m.looks_eight()}
				</h2>
				<p className="max-w-[24em]">{m.looks_text()}</p>
			</div>
			<div className="relative mt-[clamp(2.25rem,5vw,4.5rem)]">
				<img
					{...photo("strips")}
					sizes="100vw"
					alt={m.looks_alt()}
					loading="lazy"
					className="h-auto w-full"
				/>
				<ul className="absolute inset-0 grid grid-cols-8">
					{LOOKS.map((look) => (
						<li
							key={look.id}
							className="mb-[1vw] ml-[8%] rotate-180 justify-self-start font-display text-[clamp(0.9375rem,3.6vw,3.25rem)] leading-none font-semibold [writing-mode:vertical-rl] text-shadow-[0_1px_16px_rgb(0_0_0/0.65)]"
						>
							{look.name}
						</li>
					))}
				</ul>
			</div>
		</section>
	);
}

function Home() {
	return (
		<>
			<Hero />
			<main id="content">
				<Cameras />
				<Editing />
				<Looks />
				<section className="bg-cream gap-y-section text-ink">
					<div className="shell grid items-start gap-x-18 gap-y-14 lg:grid-cols-2">
						<div>
							<h2 className="text-title">{m.privacy_title()}</h2>
							<p className="mt-5.5 max-w-[28em] text-[clamp(1.125rem,1.5vw,1.3rem)]">
								{m.privacy_text()}
							</p>
							<p className="mt-5.5">
								<Link to="/privacy" className="font-semibold underline underline-offset-4">
									{m.privacy_link()}
								</Link>
							</p>
						</div>
						<Questions items={QUESTIONS.map(([question, answer]) => [question(), answer()])} />
					</div>
				</section>
			</main>
			<Footer>
				<section className="shell mb-[clamp(3.5rem,7vw,6.25rem)] flex flex-wrap items-center justify-between gap-7 pt-[clamp(3rem,8vw,7rem)]">
					<h2 className="text-[clamp(2rem,3.6vw,3.25rem)] leading-[1.05] tracking-[-0.03em]">
						{m.soon()}
					</h2>
					<div className="flex flex-wrap gap-3">
						<BetaButton />
						<Button asChild variant="outline">
							<Link to="/example">{m.example()}</Link>
						</Button>
					</div>
				</section>
			</Footer>
		</>
	);
}
