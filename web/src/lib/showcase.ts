import { WORD } from "#/components/logo";

/** How far the example scrolls, in screens. All times below are screens scrolled too. */
export const LENGTH = 11.35;

/** The moments that stand still, for people who asked their device for less motion. */
export const STOPS = [0, 1.9, 2.95, 4.2, 5.2, 6.4, 7.42, 8.25, 9.3, 11.3];

const mix = (from: number, to: number, share: number) => from + (to - from) * share;

/** 0 before `from`, 1 after `to`, and soft at both ends. */
function ease(at: number, from: number, to: number) {
	const share = Math.min(1, Math.max(0, (at - from) / (to - from)));
	return share * share * (3 - 2 * share);
}

const between = (at: number, from: number, to: number) =>
	Math.min(ease(at, from, from + 0.3), 1 - ease(at, to - 0.25, to));

/** The strip of one look, which grows from the bottom, one after another. */
export function stripClip(at: number, strip: number, strips: number) {
	const start = 8.45 + strip * 0.05;
	const part = 100 / strips;
	return `inset(${100 * (1 - ease(at, start, start + 0.4))}% ${100 - (strip + 1) * part}% 0 ${strip * part}%)`;
}

/** Where everything is at one moment of the example, on a screen of this size. */
export function scene(at: number, width: number, height: number) {
	const isSmall = width < 768;
	const reach = Math.hypot(width, height) / 2;

	// At the start the dot on the i grows into the logo. At the end the photo shrinks into the dot.
	const start = Math.min(width * (isSmall ? 0.84 : 0.66), 1040) / WORD.width;
	const logo = Math.min(width * 0.6, height * 0.42, 340);
	const isStart = at < 4.5;
	const depth = isStart ? ease(at, 0.15, 1.6) : 1 - ease(at, 9.7, 11);
	const largest = isStart ? logo / 2 : reach * 1.1;
	const scale = start * (largest / WORD.dot.radius / start) ** depth;
	const x = mix(width / 2 + (WORD.dot.x - WORD.width / 2) * start, width / 2, depth);
	const y = mix(height / 2 + (350 + WORD.dot.y) * start, height / 2, depth);

	const phoneHeight = Math.min(height * (isSmall ? 0.62 : 0.82), 760);
	const phoneWidth = phoneHeight / 2.06;
	const bezel = phoneWidth * 0.032;
	const radius = phoneWidth * 0.13;
	const inner = { width: phoneWidth - 2 * bezel, height: phoneHeight - 2 * bezel };
	const left = (width - phoneWidth) / 2;
	const top = (height - phoneHeight) / 2;

	const toIcon = ease(at, 2.1, 2.8);
	const opens = ease(at, 3.1, 3.7);
	const icon = phoneWidth * 0.2;
	const size = mix(logo, icon, toIcon);
	const screenWidth = mix(size, inner.width, opens);
	const screenHeight = mix(size, inner.height, opens);
	const middle = height / 2 + phoneHeight * 0.045 * toIcon * (1 - opens);
	const aside = Math.min(ease(at, 3.6, 4.1), 1 - ease(at, 6.7, 7.2));

	// The photo starts as the one in the editor, and grows until it is everything.
	const small = 1 - ease(at, 7.45, 8.1);
	const side = (left + bezel) * small;
	const above = (top + bezel + inner.height * 0.1115) * small;
	const below = (height - (top + bezel + inner.height * 0.679)) * small;

	return {
		/** How much of the dark background is left. The letters go with it, since they are as light as what comes. */
		dark: at < 8.7 ? 1 - ease(at, 0.95, 1.6) : 1,
		hint: 1 - ease(at, 0.05, 0.3),
		word: { x, y, scale, isShown: at < 1.9 || at > 9.6, isWhole: depth < 0.5 },
		phone: {
			isShown: at > 1.4 && at < 8.2,
			x: left,
			y: top,
			width: phoneWidth,
			height: phoneHeight,
			bezel,
			radius,
			opacity: ease(at, 2.1, 2.45),
			scale: mix(1.9, 1, toIcon),
			shiftX: isSmall ? 0 : aside * width * 0.22,
			shiftY: isSmall ? aside * height * 0.13 : 0,
		},
		screen: {
			x: (width - screenWidth) / 2,
			y: mix(middle, height / 2, opens) - screenHeight / 2,
			width: screenWidth,
			height: screenHeight,
			radius: mix(mix(size / 2, icon * 0.235, toIcon), radius - bezel, opens),
			opacity: ease(at, 1.4, 1.65),
			boat: ease(at, 1.55, 1.9) * (1 - ease(at, 3.15, 3.35)),
			app: ease(at, 3.3, 3.6),
			/** The screen of the app that shows: cameras, photos, editor. */
			page: ease(at, 4.55, 4.95) + ease(at, 5.55, 5.95),
		},
		photo: {
			opacity: at < 8.7 ? ease(at, 5.95, 6.2) : 1 - ease(at, 10.65, 11),
			clip:
				at < 9.65
					? `inset(${above}px ${side}px ${below}px ${side}px)`
					: `circle(${WORD.dot.radius * scale}px at ${x}px ${y}px)`,
		},
		names: Math.min(ease(at, 8.8, 9.1), 1 - ease(at, 9.5, 9.8)),
		caption: (from: number, to: number) => ({
			opacity: between(at, from, to),
			lift: 30 * (1 - ease(at, from, from + 0.3)) - 30 * ease(at, to - 0.25, to),
		}),
		end: ease(at, 10.95, 11.2),
	};
}
