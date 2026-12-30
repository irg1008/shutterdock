import { createFileRoute } from "@tanstack/react-router";
import { type ReactNode, useState } from "react";

import { Facts } from "#/components/layout/article";
import { Page } from "#/components/layout/page";
import { Dot, Letters, WORD } from "#/components/logo";
import { Button } from "#/components/ui/button";
import { brand, COLORS, ICONS } from "#/content/brand";
import { SUPPORT_EMAIL } from "#/lib/links";
import { page } from "#/lib/page";
import { photo } from "#/lib/photos";
import { cn } from "#/lib/utils";
import { m } from "#/paraglide/messages";
import { getLocale } from "#/paraglide/runtime";

const LOGOS = [
	{ file: "name-on-dark", box: "bg-night text-cream", size: "w-[62%]" },
	{ file: "name-on-light", box: "inset-ring-2 inset-ring-ink", size: "w-[62%]" },
	{ file: "name-on-orange", box: "bg-sun", size: "w-[62%]" },
	{ file: "boat-on-dark", box: "bg-night text-cream", size: "w-[30%]" },
	{ file: "boat-and-name-on-light", box: "inset-ring-2 inset-ring-ink", size: "w-[72%]" },
	{ file: "stacked-on-dark", box: "bg-night text-cream", size: "w-[36%]" },
] as const;

const MISTAKES = [
	{ letters: "fill-ink", box: "-rotate-12" },
	{ letters: "fill-ink", box: "scale-y-50" },
	{ letters: "fill-[#3b6fd6]", box: "" },
	{ letters: "", box: "" },
] as const;

export const Route = createFileRoute("/brand")({
	head: () => page("/brand", m.footer_brand(), m.brand_text()),
	component: Brand,
});

function Section({ title, text, children }: { title: string; text?: string; children: ReactNode }) {
	return (
		<section className="shell pt-[clamp(4.5rem,9vw,8.5rem)]">
			<h2 className="text-title">{title}</h2>
			{text && <p className="mt-5 max-w-[38em]">{text}</p>}
			<div className="mt-[clamp(2rem,4vw,3.5rem)]">{children}</div>
		</section>
	);
}

function Brand() {
	const text = brand[getLocale()];
	return (
		<Page>
			<div className="shell pt-[clamp(3rem,7vw,6.5rem)]">
				<h1 className="text-huge">{text.title}</h1>
				<p className="mt-6.5 max-w-[32em] text-[clamp(1.125rem,1.6vw,1.375rem)] leading-[1.45]">
					{m.brand_text()}
				</p>
				<Button asChild variant="ink" className="mt-7.5">
					<a href="/brand/sunpier-logos.zip" download>
						{text.download}
					</a>
				</Button>
			</div>
			<Pier />
			<div className="shell pt-[clamp(3rem,6vw,5.5rem)]">
				<Facts items={text.rules} />
			</div>
			<Section title={text.logo.title} text={text.logo.text}>
				<Logos text={text.logo} />
			</Section>
			<Section title={text.color.title} text={text.color.text}>
				<Colors text={text.color} />
			</Section>
			<Section title={text.type.title} text={text.type.text}>
				<div className="grid gap-x-18 gap-y-12 lg:grid-cols-2">
					<Font name="Funnel Display" use={text.type.display} className="font-display font-bold" />
					<Font name="Funnel Sans" use={text.type.sans} className="font-sans" />
				</div>
				<p className="mt-10 max-w-[38em]">{text.type.app}</p>
			</Section>
			<Section title={text.icons.title} text={text.icons.text}>
				<ul className="grid grid-cols-3 gap-1.5 text-cream lg:grid-cols-9">
					{ICONS.map((icon) => (
						<li
							key={icon}
							className="flex flex-col items-center gap-3 rounded-[14px] bg-night px-1 py-6 text-base"
						>
							<img alt="" src={`/brand/${icon}.svg`} width="48" height="48" />
							{text.icons.names[icon]}
						</li>
					))}
				</ul>
				<p className="mt-1.5 flex items-center gap-5 rounded-[14px] bg-night p-6 text-cream">
					<img alt="" src="/brand/pro-hook.svg" width="48" height="48" />
					{text.icons.pro}
				</p>
			</Section>
			<Section title={text.photos.title} text={text.photos.text}>
				<div className="grid grid-cols-2 gap-1.5">
					{(
						[
							["original", text.photos.before],
							["matinee", text.photos.after],
						] as const
					).map(([id, caption]) => (
						<figure key={id}>
							<img
								{...photo(id)}
								alt={m.photo_alt()}
								sizes="(min-width: 81rem) 40rem, 50vw"
								loading="lazy"
								className="h-auto w-full rounded-[20px]"
							/>
							<figcaption className="mt-3 text-base">{caption}</figcaption>
						</figure>
					))}
				</div>
			</Section>
			<Section title={text.words.title} text={text.words.text}>
				<table className="w-full border-y-2 border-ink text-left">
					<thead>
						<tr className="font-display text-2xl font-semibold *:w-1/2 *:py-4 *:pr-5">
							<th scope="col">{text.words.yes}</th>
							<th scope="col">{text.words.no}</th>
						</tr>
					</thead>
					<tbody>
						{text.words.examples.map(([yes, no]) => (
							<tr key={yes} className="border-t-2 border-ink align-top *:py-5 *:pr-5">
								<td className="font-semibold">{yes}</td>
								<td className="line-through decoration-2">{no}</td>
							</tr>
						))}
					</tbody>
				</table>
			</Section>
			<Section title={text.rest.title}>
				<Facts items={text.rest.items} />
			</Section>
			<div className="shell grid gap-x-18 gap-y-14 gap-y-section lg:grid-cols-2">
				<section>
					<h2 className="text-heading">{text.press.title}</h2>
					<p className="mt-4 max-w-[30em]">{text.press.text}</p>
					<Button asChild variant="ink" className="mt-7.5">
						<a href={`mailto:${SUPPORT_EMAIL}`}>{SUPPORT_EMAIL}</a>
					</Button>
				</section>
				<section>
					<h2 className="text-heading">{text.live.title}</h2>
					<p className="mt-4 max-w-[30em]">{text.live.text}</p>
					<Button asChild variant="ink" className="mt-7.5">
						<a href="/brand/tokens.json">sunpier.app/brand/tokens.json</a>
					</Button>
				</section>
			</div>
		</Page>
	);
}

/** The sun going down behind a pier, in the brand's colors. */
function Pier() {
	return (
		<svg
			aria-hidden
			viewBox="0 0 1440 420"
			preserveAspectRatio="xMidYMid slice"
			className="mt-[clamp(3rem,6vw,5.5rem)] block h-[clamp(14rem,29vw,30rem)] w-full"
		>
			<path className="fill-sun" d="M0 0H1440V420H0Z" />
			<path className="fill-[#ffc896]" d="M960 0H1440V210H960Z" />
			<path className="fill-ink" d="M960 210H1440V420H960Z" />
			<path className="fill-night" d="M0 0H480V420H0Z" />
			<path className="fill-cream" d="M0 420A240 240 0 0 1 480 420Z" />
			<circle className="fill-[#a32b00]" cx="1200" cy="105" r="66" />
			<path className="fill-sun" d="M990 420A210 210 0 0 1 1410 420Z" />
			<path
				className="fill-ink"
				d="M590 276A130 130 0 0 1 850 276ZM480 276H960V286H480ZM530 322H910V332H530ZM590 368H850V378H590Z"
			/>
		</svg>
	);
}

function Logos({ text }: { text: (typeof brand)["en"]["logo"] }) {
	return (
		<>
			<ul className="grid gap-1.5 sm:grid-cols-2 lg:grid-cols-3">
				{LOGOS.map(({ file, box, size }, place) => {
					const name = text.uses[place] ?? file;
					return (
						<li key={file}>
							<a
								href={`/brand/${file}.svg`}
								download={`sunpier-${file}.svg`}
								aria-label={text.file.replace("{name}", name)}
								className={cn("group relative grid h-60 place-items-center rounded-[14px]", box)}
							>
								<img alt="" src={`/brand/${file}.svg`} className={size} />
								<span className="absolute bottom-4 left-5 text-base group-hover:underline">
									{name}
								</span>
								<svg
									aria-hidden
									viewBox="0 0 20 20"
									className="absolute right-5 bottom-4.5 size-5 fill-none stroke-current stroke-2"
								>
									<path d="M10 2V13M5 8.500L10 13.500L15 8.500M3 18H17" />
								</svg>
							</a>
						</li>
					);
				})}
			</ul>
			<h3 className="mt-14 text-heading">{text.no}</h3>
			<ul className="mt-6 grid grid-cols-2 gap-1.5 lg:grid-cols-4">
				{MISTAKES.map(({ letters, box }, place) => (
					<li key={text.mistakes[place]}>
						<div className="grid h-40 place-items-center overflow-hidden rounded-[14px] inset-ring-2 inset-ring-ink">
							{letters ? (
								<svg
									aria-hidden
									viewBox={`0 -820 ${WORD.width} 1030`}
									className={cn("w-[62%]", box)}
								>
									<Letters className={letters} />
									<Dot />
								</svg>
							) : (
								<span
									aria-hidden
									className="font-[Georgia,serif] text-[clamp(1.75rem,3vw,2.5rem)] font-bold"
								>
									SunPier
								</span>
							)}
						</div>
						<p className="mt-3 text-base">{text.mistakes[place]}</p>
					</li>
				))}
			</ul>
		</>
	);
}

function Colors({ text }: { text: (typeof brand)["en"]["color"] }) {
	const [copied, setCopied] = useState("");
	const copy = async (hex: string) => {
		// A browser may refuse, and then the value is still there to read.
		await navigator.clipboard.writeText(hex).then(
			() => setCopied(hex),
			() => setCopied(""),
		);
	};
	return (
		<ul className="grid grid-cols-2 gap-1.5 lg:grid-cols-3">
			{COLORS.map(({ name, hex, isDark }) => (
				<li key={name}>
					<button
						type="button"
						onClick={() => copy(hex)}
						aria-label={`${name}. ${text.copy.replace("{hex}", hex)}`}
						style={{ background: hex }}
						className={cn(
							"flex h-60 w-full cursor-pointer flex-col rounded-[14px] p-5 text-left",
							isDark ? "text-cream" : "text-ink",
							name === "Cream" && "inset-ring-2 inset-ring-ink",
						)}
					>
						<span className="font-display text-3xl font-semibold tracking-tight">{name}</span>
						<span aria-live="polite">{copied === hex ? text.copied : hex}</span>
						<span className="mt-auto text-base leading-snug">{text.uses[name]}</span>
					</button>
				</li>
			))}
		</ul>
	);
}

function Font({ name, use, className }: { name: string; use: string; className: string }) {
	return (
		<div className="min-w-0 border-t-2 border-ink pt-6">
			<p aria-hidden className={cn("text-[clamp(6rem,13vw,11rem)] leading-none", className)}>
				Aa
			</p>
			<h3 className="mt-5 text-heading">{name}</h3>
			<p className="mt-2">{use}</p>
			<p aria-hidden className={cn("mt-5 text-2xl leading-snug wrap-anywhere", className)}>
				ABCDEFGHIJKLMNÑOPQRSTUVWXYZ abcdefghijklmnñopqrstuvwxyz 0123456789
			</p>
		</div>
	);
}
