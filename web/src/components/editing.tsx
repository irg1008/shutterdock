import { type PointerEvent, type ReactNode, useId, useRef, useState } from "react";

import { curve, type Point, samples } from "#/lib/curve";
import { clamp, follow, step } from "#/lib/drag";
import { photo } from "#/lib/photos";
import { cn } from "#/lib/utils";
import { m } from "#/paraglide/messages";

const cover = "absolute inset-0 size-full object-cover";
const half = {
	sizes: "(min-width: 768px) 50vw, 100vw",
	loading: "lazy",
	draggable: false,
} as const;
/** Something small to drag, with enough room for a finger around it. */
const grip =
	"absolute cursor-grab touch-none after:absolute after:top-1/2 after:left-1/2 after:size-11 after:-translate-1/2 active:cursor-grabbing";

function Tile({ title, text, children }: { title: string; text: string; children: ReactNode }) {
	return (
		<li className="@container relative h-140 overflow-hidden bg-[#0b0a0a]">
			{children}
			<div className="pointer-events-none absolute inset-0 bg-linear-to-t from-[rgb(8_10_14/0.8)] to-transparent to-48%" />
			<div className="absolute inset-x-[clamp(1.25rem,3vw,2.5rem)] bottom-8">
				<h3 className="text-[clamp(1.75rem,2.6vw,2.4rem)] leading-[1.1] tracking-[-0.02em]">
					{title}
				</h3>
				<p className="mt-2 max-w-[28em]">{text}</p>
			</div>
		</li>
	);
}

const SIDE = 300;

function moved(all: readonly Point[], index: number, x: number, y: number) {
	const [fromX, fromY] = all[index] ?? [0, 0];
	// The ends stay at the sides, and no point passes the next one.
	const before = all[index - 1];
	const after = all[index + 1];
	const place: Point = [
		before && after ? clamp(fromX + x, before[0] + 0.04, after[0] - 0.04) : fromX,
		clamp(fromY + y, 0, 1),
	];
	return all.with(index, place);
}

/** Works like the curve in the app: drag a point, touch the line for a new one, double-click to take one away. */
function Curves() {
	const [points, setPoints] = useState<readonly Point[]>([
		[0, 0],
		[0.25, 0.17],
		[0.5, 0.55],
		[1, 0.96],
	]);
	const [chosen, setChosen] = useState(2);
	const graph = useRef<HTMLDivElement>(null);
	const values = samples(curve(points));
	// Safari keeps the old picture when only the inside of a filter changes, so a new curve gets a new name.
	const filter = `${useId()}${points
		.flat()
		.map((value) => Math.round(value * 1000))
		.join("-")}`;

	function drag(event: PointerEvent, all: readonly Point[], index: number) {
		const size = graph.current?.clientWidth ?? SIDE;
		setPoints(all);
		setChosen(index);
		follow(event, (x, y) => setPoints(moved(all, index, x / size, -y / size)));
	}

	function add(event: PointerEvent) {
		const box = graph.current?.getBoundingClientRect();
		if (!box) return;
		const x = (event.clientX - box.x) / box.width;
		const index = points.findIndex((point) => point[0] > x);
		const [before, after] = [points[index - 1], points[index]];
		if (!before || !after || x - before[0] < 0.04 || after[0] - x < 0.04) return;
		drag(event, points.toSpliced(index, 0, [x, curve(points)(x)]), index);
	}

	function remove(index: number) {
		if (index === 0 || index === points.length - 1) return;
		setPoints(points.toSpliced(index, 1));
		setChosen(index - 1);
	}

	const line = values
		.map((y, i) => `${(i / (values.length - 1)) * SIDE} ${(1 - y) * SIDE}`)
		.join("L");
	return (
		<>
			<svg aria-hidden className="absolute size-0">
				<filter id={filter} colorInterpolationFilters="sRGB">
					<feComponentTransfer>
						<feFuncR type="table" tableValues={values.join(" ")} />
						<feFuncG type="table" tableValues={values.join(" ")} />
						<feFuncB type="table" tableValues={values.join(" ")} />
					</feComponentTransfer>
				</filter>
			</svg>
			<img
				{...photo("original")}
				{...half}
				alt=""
				data-curved
				className={`${cover} object-[60%_30%]`}
				style={{ filter: `url("#${filter}")` }}
			/>
			<div ref={graph} className="absolute top-11 left-1/2 z-1 size-75 -translate-x-1/2">
				<svg
					aria-hidden
					viewBox={`0 0 ${SIDE} ${SIDE}`}
					fill="none"
					stroke="#fff"
					className="pointer-events-none absolute inset-0 size-full overflow-visible"
				>
					<path
						d="M0 0H300V300H0ZM75 0V300M150 0V300M225 0V300M0 75H300M0 150H300M0 225H300"
						strokeOpacity=".38"
					/>
					<path className="draw" pathLength="1" strokeWidth="3.5" d={`M${line}`} />
					<path
						d={`M${line}`}
						strokeWidth="32"
						strokeOpacity="0"
						className="[pointer-events:stroke] cursor-copy touch-none"
						onPointerDown={add}
					/>
				</svg>
				{points.map(([x, y], index) => (
					<button
						key={index}
						type="button"
						aria-label={m.curve_point({ number: index + 1 })}
						onPointerDown={(event) => drag(event, points, index)}
						onDoubleClick={() => remove(index)}
						onFocus={() => setChosen(index)}
						onKeyDown={(event) => {
							if (event.key === "Delete" || event.key === "Backspace") remove(index);
							step(event, (right, down) =>
								setPoints(moved(points, index, right * 0.03, down * -0.03)),
							);
						}}
						className={cn(
							grip,
							"size-5 -translate-1/2 rounded-full border-[3.5px] border-white",
							index === chosen ? "bg-sun" : "bg-night",
						)}
						style={{ left: `${x * 100}%`, top: `${(1 - y) * 100}%` }}
					/>
				))}
			</div>
		</>
	);
}

function Light() {
	const [place, setPlace] = useState({ x: 0.74, y: 0.2 });
	const area = useRef<HTMLDivElement>(null);

	const move = (x: number, y: number) =>
		setPlace({ x: clamp(place.x + x, 0.04, 0.96), y: clamp(place.y + y, 0.05, 0.66) });

	const spot = { left: `${place.x * 100}%`, top: `${place.y * 100}%` };
	return (
		<div ref={area} className="absolute inset-0">
			<img {...photo("harbor")} {...half} alt="" className={`${cover} object-[30%_12%]`} />
			{/* The glow has a place of its own: what moves inside of it would keep it from mixing with the photo. */}
			<div className="absolute size-0 mix-blend-screen" style={spot}>
				<div className="travel">
					<div className="pointer-events-none absolute size-[60rem] -translate-1/2 bg-[radial-gradient(closest-side,rgb(255_244_214)_0,rgb(255_214_140/0.85)_7%,rgb(255_170_70/0.42)_30%,transparent_85%)]" />
				</div>
			</div>
			<div className="absolute size-0" style={spot}>
				<div className="travel">
					<button
						type="button"
						aria-label={m.move_light()}
						onPointerDown={(event) => {
							const size = area.current?.getBoundingClientRect();
							if (size) follow(event, (x, y) => move(x / size.width, y / size.height));
						}}
						onKeyDown={(event) => step(event, (x, y) => move(x * 0.03, y * 0.03))}
						className={cn(
							grip,
							"size-10 -translate-1/2 rounded-full border-3 border-white shadow-[0_0_0_1px_rgb(0_0_0/0.4)] after:size-18",
						)}
					/>
				</div>
			</div>
		</div>
	);
}

/** The sides of the crop, as parts of the photo. */
type Sides = { left: number; top: number; right: number; bottom: number };

const CORNERS = [
	{
		x: "left",
		y: "top",
		label: m.corner_top_left,
		look: "-top-px -left-px border-t-6 border-l-6 cursor-nwse-resize",
	},
	{
		x: "right",
		y: "top",
		label: m.corner_top_right,
		look: "-top-px -right-px border-t-6 border-r-6 cursor-nesw-resize",
	},
	{
		x: "left",
		y: "bottom",
		label: m.corner_bottom_left,
		look: "-bottom-px -left-px border-b-6 border-l-6 cursor-nesw-resize",
	},
	{
		x: "right",
		y: "bottom",
		label: m.corner_bottom_right,
		look: "-bottom-px -right-px border-b-6 border-r-6 cursor-nwse-resize",
	},
] as const;

const SMALLEST = 0.24;
/** 4:3, from the bottom of the photo. */
const WHOLE: Sides = { left: 0, top: 1 - (0.75 * 1400) / 1531, right: 1, bottom: 1 };

function Crop() {
	const [sides, setSides] = useState(WHOLE);
	const area = useRef<HTMLDivElement>(null);
	const isChanged = sides !== WHOLE;

	/** The photo can be higher than the tile, and a corner that is out of sight can't be pulled back. */
	function highest() {
		const box = area.current?.getBoundingClientRect();
		const tile = area.current?.closest("li")?.getBoundingClientRect();
		return box && tile ? Math.max(0, (tile.y + 12 - box.y) / box.height) : 0;
	}

	function pull({ x: side, y: end }: (typeof CORNERS)[number], x: number, y: number) {
		setSides({
			...sides,
			[side]:
				side === "left"
					? clamp(sides.left + x, 0, sides.right - SMALLEST)
					: clamp(sides.right + x, sides.left + SMALLEST, 1),
			[end]:
				end === "top"
					? clamp(sides.top + y, highest(), sides.bottom - SMALLEST)
					: clamp(sides.bottom + y, sides.top + SMALLEST, 1),
		});
	}

	function shift(x: number, y: number) {
		const right = clamp(x, -sides.left, 1 - sides.right);
		const down = clamp(y, highest() - sides.top, 1 - sides.bottom);
		setSides({
			left: sides.left + right,
			right: sides.right + right,
			top: sides.top + down,
			bottom: sides.bottom + down,
		});
	}

	function drag(event: PointerEvent, move: (x: number, y: number) => void) {
		const size = area.current?.getBoundingClientRect();
		if (size) follow(event, (x, y) => move(x / size.width, y / size.height));
	}

	const inset = [sides.top, 1 - sides.right, 1 - sides.bottom, sides.left]
		.map((part) => `${part * 100}%`)
		.join(" ");
	return (
		<>
			<img
				{...photo("daybreak")}
				{...half}
				alt=""
				className={`${cover} object-[50%_80%] opacity-35`}
			/>
			<div
				ref={area}
				className="absolute bottom-[calc(100%-21.5rem)] left-1/2 z-1 aspect-[1400/1531] w-[min(25rem,84%)] -translate-x-1/2"
			>
				<div
					className={cn(
						"absolute inset-0 bg-[#0b0a0a] transition-opacity",
						!isChanged && "opacity-0",
					)}
				>
					<img {...photo("daybreak")} {...half} alt="" className={`${cover} opacity-45`} />
				</div>
				<img
					{...photo("daybreak")}
					{...half}
					alt=""
					className={cover}
					style={{ clipPath: `inset(${inset})` }}
				/>
				<div data-crop className="absolute outline-[1.5px] outline-white" style={{ inset }}>
					<button
						type="button"
						aria-label={m.crop_move()}
						onPointerDown={(event) => drag(event, shift)}
						onDoubleClick={() => setSides(WHOLE)}
						onKeyDown={(event) => step(event, (x, y) => shift(x * 0.03, y * 0.03))}
						// Untouched, it lets a finger scroll the page.
						className={cn("absolute inset-0 cursor-move", isChanged ? "touch-none" : "touch-pan-y")}
					>
						<svg
							aria-hidden
							viewBox="0 0 3 3"
							preserveAspectRatio="none"
							stroke="#fff"
							className="absolute inset-0 size-full"
						>
							<path
								d="M1 0V3M2 0V3M0 1H3M0 2H3"
								strokeOpacity=".5"
								vectorEffect="non-scaling-stroke"
							/>
						</svg>
					</button>
					{CORNERS.map((corner) => (
						<button
							key={corner.x + corner.y}
							type="button"
							aria-label={corner.label()}
							onPointerDown={(event) => drag(event, (x, y) => pull(corner, x, y))}
							onKeyDown={(event) => step(event, (x, y) => pull(corner, x * 0.03, y * 0.03))}
							className={cn(grip, "size-9 border-white", corner.look)}
						/>
					))}
				</div>
			</div>
		</>
	);
}

function Frame() {
	return (
		<>
			<img
				{...photo("attic")}
				{...half}
				alt=""
				className={`${cover} object-[50%_60%] opacity-42`}
			/>
			<div className="absolute top-8 left-1/2 z-1 h-85 w-68 -translate-x-1/2 bg-white p-3.25 pb-0 text-center text-[#111] shadow-[0_20px_50px_rgb(0_0_0/0.4)]">
				<img
					{...photo("attic")}
					{...half}
					alt=""
					sizes="16rem"
					className="h-66 w-full object-cover object-[50%_80%]"
				/>
				<p className="mt-3.25 text-[0.9375rem] leading-tight font-semibold">Fujifilm X30</p>
				<p className="mt-1.5 text-[0.8125rem] leading-tight whitespace-pre text-[#595959]">
					{"1/500 s   ƒ/5.6   ISO 200   7.1 mm"}
				</p>
			</div>
		</>
	);
}

/** Four tools of the app. The first three work here too. */
export function Editing() {
	return (
		<section className="pt-[clamp(4.5rem,9vw,8.5rem)]">
			<h2 className="shell text-title">
				<span className="block max-w-[12em]">{m.edit_title()}</span>
			</h2>
			<ul className="mt-[clamp(2.25rem,5vw,4.5rem)] grid gap-1.5 md:grid-cols-2">
				<Tile title={m.edit_curves_title()} text={m.edit_curves()}>
					<Curves />
				</Tile>
				<Tile title={m.edit_lens_title()} text={m.edit_lens()}>
					<Light />
				</Tile>
				<Tile title={m.edit_crop_title()} text={m.edit_crop()}>
					<Crop />
				</Tile>
				<Tile title={m.edit_frame_title()} text={m.edit_frame()}>
					<Frame />
				</Tile>
			</ul>
		</section>
	);
}
