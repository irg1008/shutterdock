import { Link } from "@tanstack/react-router";
import type { ReactNode } from "react";

import { Dot, Letters, WORD } from "#/components/logo";
import { SOCIALS } from "#/lib/links";
import { cn } from "#/lib/utils";
import { m } from "#/paraglide/messages";

/** The two pages people look for. Everything else is in the footer. */
export function Menu({ className }: { className?: string }) {
	const link =
		"flex min-h-12 items-center font-display text-[clamp(1.125rem,1.6vw,1.375rem)] font-semibold decoration-[3px] underline-offset-8 hover:underline aria-[current=page]:underline";
	return (
		<nav aria-label={m.nav()} className={cn("flex gap-[clamp(1.125rem,3vw,2.5rem)]", className)}>
			<Link to="/cameras" className={link}>
				{m.nav_cameras()}
			</Link>
			<Link to="/support" className={link}>
				{m.nav_support()}
			</Link>
		</nav>
	);
}

export function Header({ dot }: { dot?: string }) {
	return (
		<header className="flex items-center justify-between gap-5 px-(--edge) py-5.5">
			<Link to="/" aria-label={m.home()}>
				<svg aria-hidden viewBox={`0 -820 ${WORD.width} 1030`} className="h-9 w-auto sm:h-11.5">
					<Letters className="fill-ink" />
					<Dot {...(dot && { className: dot })} />
				</svg>
			</Link>
			<Menu />
		</header>
	);
}

export function Footer({ children }: { children?: ReactNode }) {
	const link = "flex min-h-11 items-center hover:underline underline-offset-4";
	return (
		<footer className="overflow-hidden pt-10">
			{children}
			<div className="shell flex flex-wrap gap-x-7 gap-y-2 text-base">
				<Link className={link} to="/cameras">
					{m.nav_cameras()}
				</Link>
				<Link className={link} to="/support">
					{m.nav_support()}
				</Link>
				<Link className={link} to="/privacy">
					{m.footer_privacy()}
				</Link>
				<Link className={link} to="/terms">
					{m.footer_terms()}
				</Link>
				<Link className={link} to="/brand">
					{m.footer_brand()}
				</Link>
				<a className={link} href="/new">
					{m.footer_new()}
				</a>
				<a className={link} href="/source">
					{m.footer_source()}
				</a>
				{Object.entries(SOCIALS).map(([name, address]) => (
					<a key={name} className={link} href={address} rel="me">
						{name}
					</a>
				))}
				<p className="flex min-h-11 items-center text-dim">{m.footer_note()}</p>
			</div>
			<div className="shell mt-9 pb-[max(1.5rem,env(safe-area-inset-bottom))]">
				<div className="relative">
					<svg
						role="img"
						aria-label="Sunpier"
						viewBox={`0 ${-WORD.top} ${WORD.width} ${WORD.height}`}
						className="foot-name block h-auto w-full"
					>
						<Letters />
					</svg>
					<div className="foot-dot absolute top-[1.18%] left-[67.13%] aspect-square w-[5.686%] rounded-full bg-sun" />
				</div>
			</div>
		</footer>
	);
}

/** Every page but the home page and the example: cream, with the logo on top. */
export function Page({ children, header }: { children: ReactNode; header?: ReactNode }) {
	return (
		<>
			<div className="bg-cream text-ink">
				{header ?? <Header />}
				<main id="content">{children}</main>
			</div>
			<Footer />
		</>
	);
}
