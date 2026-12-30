import { type PointerEvent, useEffect, useRef } from "react";

import { photo } from "#/lib/photos";
import { m } from "#/paraglide/messages";

/** The reflections inside a lens: how far along the line through the middle, how wide, and their color. */
const GHOSTS = [
	{ along: 0.45, size: 4.5, color: "rgb(255 190 110 / 0.34)", isRing: false },
	{ along: 0.7, size: 2.2, color: "rgb(150 220 255 / 0.42)", isRing: false },
	{ along: 1.25, size: 7, color: "rgb(255 150 70 / 0.2)", isRing: false },
	{ along: 1.55, size: 3, color: "rgb(140 255 200 / 0.26)", isRing: false },
	{ along: 1.9, size: 13, color: "rgb(255 170 90 / 0.3)", isRing: true },
];

const SAMPLE = 140;

/** How solid the mountains are at each place of the photo. Without it, the sun only never sets. */
async function readMountains() {
	const image = new Image();
	image.src = photo("front").src.replace(".webp", "-700.webp");
	await image.decode();
	const height = Math.round((SAMPLE * image.height) / image.width);
	const canvas = new OffscreenCanvas(SAMPLE, height);
	const context = canvas.getContext("2d", { willReadFrequently: true });
	context?.drawImage(image, 0, 0, SAMPLE, height);
	const pixels = context?.getImageData(0, 0, SAMPLE, height).data;
	return (x: number, y: number) => {
		const column = Math.round(x * (SAMPLE - 1));
		const row = Math.round(y * (height - 1));
		return (pixels?.[(row * SAMPLE + column) * 4 + 3] ?? 0) / 255;
	};
}

/**
 * The dot on the i is the sun. It can be dragged over the sky, with its flare, and sets behind the mountains.
 * Where it is stands in the CSS variables --sun-x, --sun-y and --shine, so nothing is drawn again by React.
 */
export function useSun() {
	const hero = useRef<HTMLElement>(null);
	const sun = useRef({ x: 0, y: 0, shine: 1 });
	const grip = useRef<{ x: number; y: number }>(null);
	const mountains = useRef<(x: number, y: number) => number>(null);

	useEffect(() => {
		async function watchMountains() {
			mountains.current = await readMountains().catch(() => null);
			// Someone was faster than the picture.
			if (grip.current) move(sun.current.x, sun.current.y);
		}
		void watchMountains();
		const home = () => move(0, 0);
		window.addEventListener("resize", home);
		return () => window.removeEventListener("resize", home);
	}, []);

	function move(x: number, y: number) {
		const area = hero.current;
		const handle = area?.querySelector<HTMLElement>("[data-sun]");
		const land = area?.querySelector<HTMLElement>("[data-land]");
		if (!area || !handle || !land) return;
		// Where the dot of the i is, whatever was moved or scrolled since.
		const frame = area.getBoundingClientRect();
		const now = handle.getBoundingClientRect();
		const dot = {
			x: now.x + now.width / 2 - frame.x - sun.current.x,
			y: now.y + now.height / 2 - frame.y - sun.current.y,
		};
		const inside = {
			x: Math.min(frame.width - 16, Math.max(16, dot.x + x)),
			y: Math.min(frame.height * 0.72, Math.max(16, dot.y + y)),
		};
		const photoFrame = land.getBoundingClientRect();
		const reach = now.width * 0.18;
		const covered = [-1, 0, 1].map(
			(step) =>
				mountains.current?.(
					(inside.x + frame.x + step * reach - photoFrame.x) / photoFrame.width,
					Math.max(0, (inside.y + frame.y + step * reach - photoFrame.y) / photoFrame.height),
				) ?? 0,
		);
		const shine = 1 - covered.reduce((sum, part) => sum + part, 0) / covered.length;
		sun.current = { x: inside.x - dot.x, y: inside.y - dot.y, shine };
		area.style.setProperty("--sun-x", `${sun.current.x}px`);
		area.style.setProperty("--sun-y", `${sun.current.y}px`);
		area.style.setProperty("--shine", `${shine}`);
	}

	function rise() {
		sun.current = { x: 0, y: 0, shine: 1 };
		for (const name of ["--sun-x", "--sun-y", "--shine"]) hero.current?.style.removeProperty(name);
	}

	const drop = () => {
		grip.current = null;
		hero.current?.removeAttribute("data-moving");
		// Nobody finds a sun again that is behind a mountain.
		if (sun.current.shine < 0.5) rise();
	};

	const handle = {
		onPointerDown(event: PointerEvent<HTMLElement>) {
			event.currentTarget.setPointerCapture(event.pointerId);
			grip.current = {
				x: event.clientX - sun.current.x,
				y: event.clientY - sun.current.y,
			};
			hero.current?.setAttribute("data-moving", "");
		},
		onPointerMove(event: PointerEvent) {
			if (grip.current) move(event.clientX - grip.current.x, event.clientY - grip.current.y);
		},
		onPointerUp: drop,
		onPointerCancel: drop,
		onDoubleClick: rise,
		onKeyDown(event: React.KeyboardEvent) {
			const step = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[
				event.key
			];
			if (event.key === "Escape") rise();
			if (!step) return;
			event.preventDefault();
			const [x = 0, y = 0] = step;
			move(sun.current.x + x * 24, sun.current.y + y * 24);
		},
	};
	return [hero, handle] as const;
}

/** Goes behind the mountains. */
export function Sun() {
	return (
		<div className="hero-name sink">
			<div className="hero-dot">
				<div className="morph-dot size-full rounded-full bg-sun" />
			</div>
		</div>
	);
}

/** Goes over everything but the text. */
export function Flare(handle: ReturnType<typeof useSun>[1]) {
	return (
		<>
			{/* As large as the first screen, since Safari cuts and shifts what sticks out of a layer that blends. */}
			<div
				aria-hidden
				className="morph-flare pointer-events-none absolute inset-0 overflow-hidden mix-blend-screen"
			>
				<div className="hero-name sink">
					<div className="flare hero-dot">
						<div className="absolute top-1/2 left-1/2 size-[58cqw] min-h-120 min-w-120 -translate-1/2 bg-[radial-gradient(closest-side,rgb(255_236_200/0.95)_0,rgb(255_190_110/0.6)_8%,rgb(255_150_60/0.26)_28%,rgb(255_130_40/0.08)_60%,transparent)]" />
						<div className="absolute top-1/2 left-1/2 h-[0.5cqw] w-[95cqw] -translate-1/2 bg-[radial-gradient(closest-side,rgb(255_214_160/0.75),transparent)]" />
					</div>
					{GHOSTS.map((ghost) => (
						<div key={ghost.along} className="flare hero-dot" style={{ "--along": ghost.along }}>
							<div
								className="absolute top-1/2 left-1/2 -translate-1/2 rounded-full"
								style={{
									width: `max(${ghost.size}cqw, ${ghost.size * 8}px)`,
									aspectRatio: 1,
									background: ghost.isRing
										? `radial-gradient(closest-side, transparent 78%, ${ghost.color} 90%, transparent)`
										: `radial-gradient(closest-side, ${ghost.color} 82%, transparent)`,
								}}
							/>
						</div>
					))}
				</div>
			</div>
			<div className="hero-name sink pointer-events-none z-1">
				<button
					type="button"
					data-sun
					aria-label={m.sun()}
					className="sun-handle hero-dot pointer-events-auto cursor-grab touch-none rounded-full active:cursor-grabbing"
					{...handle}
				/>
			</div>
		</>
	);
}
