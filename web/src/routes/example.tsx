import { createFileRoute, Link } from "@tanstack/react-router";
import { useCallback, useEffect, useLayoutEffect, useRef, useState } from "react";

import { BetaButton } from "#/components/layout/beta-button";
import { Boat, Letters, WORD } from "#/components/logo";
import { Button } from "#/components/ui/button";
import { page } from "#/lib/page";
import { LOOKS, photo } from "#/lib/photos";
import { LENGTH, scene, STOPS, stripClip } from "#/lib/showcase";
import { cn } from "#/lib/utils";
import { m } from "#/paraglide/messages";

export const Route = createFileRoute("/example")({
	head: () => page("/example", m.example(), m.example_text()),
	component: Example,
});

const useBrowserLayoutEffect = typeof window === "undefined" ? useEffect : useLayoutEffect;

/** How many screens the page was scrolled, following the finger softly, and how large a screen is. */
function useScroll() {
	const stage = useRef<HTMLDivElement>(null);
	const [state, setState] = useState<{ at: number; width: number; height: number }>();

	const measure = useCallback(() => {
		const { clientWidth: width = 0, clientHeight: height = 1 } = stage.current ?? {};
		setState((old) => ({ at: old?.at ?? window.scrollY / height, width, height }));
	}, []);

	useBrowserLayoutEffect(measure, [measure]);

	useEffect(() => {
		const still = matchMedia("(prefers-reduced-motion: reduce)");
		let frame = 0;
		let last = 0;
		const follow = (now: number) => {
			frame = 0;
			// As soft on a fast screen as on a slow one.
			const share = 1 - Math.exp(-Math.min(now - last, 50) / 130);
			last = now;
			setState((old) => {
				if (!old) return old;
				const goal = window.scrollY / old.height;
				if (still.matches) {
					// No flight through the picture, only its places one after another.
					const at = STOPS.findLast((stop) => stop <= goal + 0.3) ?? 0;
					return at === old.at ? old : { ...old, at };
				}
				const away = goal - old.at;
				if (away === 0) return old;
				if (Math.abs(away) < 0.002) return { ...old, at: goal };
				frame ||= requestAnimationFrame(follow);
				return { ...old, at: old.at + away * share };
			});
		};
		const start = () => (frame ||= requestAnimationFrame(follow));
		window.addEventListener("scroll", start, { passive: true });
		window.addEventListener("resize", measure);
		return () => {
			cancelAnimationFrame(frame);
			window.removeEventListener("scroll", start);
			window.removeEventListener("resize", measure);
		};
	}, [measure]);

	return [stage, state] as const;
}

const CAPTIONS = [
	{ title: m.show_connect_title, text: m.show_connect, from: 3.8, to: 4.8 },
	{ title: m.show_get_title, text: m.show_get, from: 4.8, to: 5.7 },
	{ title: m.show_tools_title, text: m.show_tools, from: 5.85, to: 6.95 },
	{ title: m.show_edit_title, text: m.show_edit, from: 7.85, to: 8.65, isOverPhoto: true },
];

const whole = "absolute inset-0 size-full object-cover object-[50%_42%]";
const place = "absolute top-0 left-0";

function Example() {
	const [stage, state] = useScroll();
	const s = scene(state?.at ?? 0, state?.width ?? 1440, state?.height ?? 900);
	const { phone, screen } = s;
	return (
		<main id="content" style={{ height: `${(LENGTH + 1) * 100}lvh` }}>
			<h1 className="sr-only">{m.example()}</h1>
			<div
				ref={stage}
				className={cn("sticky top-0 h-lvh overflow-hidden", !state && "*:invisible")}
				style={{ background: `color-mix(in oklab, var(--color-night) ${s.dark * 100}%, #ffe9cc)` }}
			>
				{s.word.isShown && (
					<>
						<svg
							aria-hidden
							viewBox={`0 ${-WORD.top} ${WORD.width} ${WORD.height}`}
							className={cn("absolute", s.word.isWhole && "morph-name")}
							style={{
								opacity: s.dark,
								left: s.word.x - WORD.dot.x * s.word.scale,
								top: s.word.y - (WORD.dot.y + WORD.top) * s.word.scale,
								width: WORD.width * s.word.scale,
								height: WORD.height * s.word.scale,
							}}
						>
							<Letters />
						</svg>
						<div
							className={cn(
								"absolute -translate-1/2 rounded-full bg-sun",
								s.word.isWhole && "morph-dot",
							)}
							style={{
								left: s.word.x,
								top: s.word.y,
								width: 2 * WORD.dot.radius * s.word.scale,
								height: 2 * WORD.dot.radius * s.word.scale,
							}}
						/>
					</>
				)}

				<div
					className="absolute inset-0"
					style={{
						visibility: phone.isShown ? "visible" : "hidden",
						transform: `translate(${phone.shiftX}px, ${phone.shiftY}px)`,
					}}
				>
					<div
						className={cn(
							place,
							"bg-[#0b0a0a] shadow-[0_0_0_1.5px_#55504a,0_40px_90px_rgb(40_18_0/0.35)]",
						)}
						style={{
							width: phone.width,
							height: phone.height,
							borderRadius: phone.radius,
							opacity: phone.opacity,
							transform: `translate(${phone.x}px, ${phone.y}px) scale(${phone.scale})`,
						}}
					>
						<div
							className={cn("absolute overflow-hidden", screen.app === 1 && "invisible")}
							style={{ inset: phone.bezel, borderRadius: phone.radius - phone.bezel }}
						>
							<img
								{...photo("original")}
								sizes="24rem"
								alt=""
								className={cn(whole, "object-[62%_30%]")}
							/>
							<div className="absolute inset-x-[9%] top-[11%] grid grid-cols-4 gap-x-[9%] gap-y-[7%]">
								{Array.from({ length: 12 }, (_, icon) => (
									<div key={icon} className="aspect-square rounded-[24%] bg-white/34" />
								))}
							</div>
							<p
								className="absolute inset-x-0 top-[60.2%] text-center font-medium text-white"
								style={{ fontSize: phone.width * 0.036 }}
							>
								Sunpier
							</p>
						</div>
					</div>
					{/* The dot, then the logo, then the app's icon, then the app itself. */}
					<div
						className={cn(
							place,
							"overflow-hidden text-cream",
							// The logo's color would show as a thin line around the app.
							screen.app < 1 ? "bg-linear-150 from-[#ff9a2b] to-[#f2541a]" : "bg-[#0b0a0a]",
						)}
						style={{
							width: screen.width,
							height: screen.height,
							borderRadius: screen.radius,
							opacity: screen.opacity,
							transform: `translate(${screen.x}px, ${screen.y}px)`,
						}}
					>
						<div style={{ opacity: screen.boat }}>
							<Boat className="absolute top-[20%] left-[19%] h-[60%] w-[62%]" />
						</div>
						<div
							className="absolute inset-0 flex w-[300%] *:h-full *:w-1/3 *:object-cover"
							style={{ opacity: screen.app, transform: `translateX(${-screen.page * 33.334}%)` }}
						>
							<img src="/screens/cameras.webp" alt={m.cameras_alt()} width={750} height={1625} />
							<img src="/screens/gallery.webp" alt={m.gallery_alt()} width={750} height={1625} />
							<img
								src="/screens/editor.webp"
								alt={m.editor_alt()}
								width={750}
								height={1625}
								className="bg-black"
							/>
						</div>
					</div>
				</div>

				<div
					className="absolute inset-0"
					style={{
						opacity: s.photo.opacity,
						clipPath: s.photo.clip,
						transform: `translate(${phone.shiftX}px, ${phone.shiftY}px)`,
					}}
				>
					<img {...photo("original")} sizes="max(100vw, 92vh)" alt="" className={whole} />
					<div className="absolute inset-0 bg-linear-to-t from-[rgb(8_10_8/0.6)] to-transparent to-70%" />
					{LOOKS.map((look, strip) => (
						<div
							key={look.id}
							className="absolute inset-0"
							style={{ clipPath: stripClip(state?.at ?? 0, strip, LOOKS.length) }}
						>
							<img {...photo(look.id)} sizes="max(100vw, 92vh)" alt="" className={whole} />
							<p
								className="absolute bottom-[max(1.75rem,12lvh-3rem)] rotate-180 font-display text-[clamp(1.5rem,4.4vw,4rem)] leading-none font-semibold [writing-mode:vertical-rl] text-shadow-[0_1px_18px_rgb(0_0_0/0.55)]"
								style={{
									left: `calc(${(strip * 100) / LOOKS.length}% + clamp(6px, 1vw, 16px))`,
									opacity: s.names,
								}}
							>
								{look.name}
							</p>
						</div>
					))}
				</div>

				{CAPTIONS.map(({ title, text, from, to, isOverPhoto }) => {
					const { opacity, lift } = s.caption(from, to);
					return (
						<div
							key={title()}
							className={cn(
								"pointer-events-none absolute left-[clamp(1.25rem,7vw,7rem)]",
								isOverPhoto
									? "top-1/2 w-[88%] md:top-[58%] md:w-[70%]"
									: "top-[9%] w-[88%] text-ink md:top-[36%] md:w-[44%]",
							)}
							style={{ opacity, transform: `translateY(${lift}px)` }}
						>
							<h2 className="text-[clamp(2.375rem,6vw,5.5rem)] leading-none tracking-[-0.03em]">
								{title()}
							</h2>
							<p className="mt-5 max-w-[25em] text-[clamp(1.0625rem,1.5vw,1.3rem)] leading-[1.45]">
								{text()}
							</p>
						</div>
					);
				})}

				<div
					className="absolute inset-x-0 bottom-[16lvh] flex flex-wrap justify-center gap-3 px-5"
					style={{ opacity: s.end, visibility: s.end > 0 ? "visible" : "hidden" }}
				>
					<BetaButton />
					<Button asChild variant="outline">
						<Link to="/">{m.example_back()}</Link>
					</Button>
				</div>
				<p
					aria-hidden
					className="absolute inset-x-0 bottom-[14lvh] text-center text-[#cbbba6]"
					style={{ opacity: s.hint }}
				>
					{m.example_scroll()}
				</p>
			</div>
			<Link
				to="/"
				aria-label={m.example_close()}
				className="fixed top-4 right-4 grid size-12 place-items-center rounded-full bg-night/60 text-cream backdrop-blur-md hover:bg-night"
			>
				<svg aria-hidden viewBox="0 0 20 20" className="size-5 stroke-current">
					<path d="M3 3 17 17M17 3 3 17" strokeWidth="2.5" strokeLinecap="round" />
				</svg>
			</Link>
		</main>
	);
}
