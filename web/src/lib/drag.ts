import type { KeyboardEvent, PointerEvent } from "react";

/** Tells how far the finger or mouse went from where it was put down, until it lets go. */
export function follow(event: PointerEvent, move: (x: number, y: number) => void) {
	const { currentTarget: target, pointerId, clientX, clientY } = event;
	const { signal, abort } = stoppable();
	target.setPointerCapture(pointerId);
	target.addEventListener(
		"pointermove",
		(moved) => {
			if (moved instanceof globalThis.PointerEvent && moved.pointerId === pointerId) {
				move(moved.clientX - clientX, moved.clientY - clientY);
			}
		},
		{ signal },
	);
	// Comes after letting go, and after the browser took over to scroll.
	target.addEventListener("lostpointercapture", abort, { signal });
}

function stoppable() {
	const controller = new AbortController();
	return { signal: controller.signal, abort: () => controller.abort() };
}

const ARROWS: Record<string, readonly [x: number, y: number]> = {
	ArrowLeft: [-1, 0],
	ArrowRight: [1, 0],
	ArrowUp: [0, -1],
	ArrowDown: [0, 1],
};

/** Moves with the arrow keys, for those who don't drag. */
export function step(event: KeyboardEvent, move: (x: number, y: number) => void) {
	const arrow = ARROWS[event.key];
	if (!arrow) return;
	event.preventDefault();
	move(...arrow);
}

export const clamp = (value: number, least: number, most: number) =>
	Math.min(Math.max(value, least), most);
