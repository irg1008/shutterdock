import { WORD } from "#/components/logo";

/** How far the example scrolls, in screens. All times below are screens scrolled too. */
export const LENGTH = 10.65;

/** The moments that stand still, for people who asked their device for less motion. */
export const STOPS = [0, 2.4, 3.45, 4.7, 5.7, 6.72, 7.55, 8.6, 10.6];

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
	const start = 7.75 + strip * 0.05;
	const part = 100 / strips;
	return `inset(${100 * (1 - ease(at, start, start + 0.4))}% ${100 - (strip + 1) * part}% 0 ${strip * part}%)`;
}

/** Where everything is at one moment of the example, on a screen of this size. */
export function scene(at: number, width: number, height: number) {
	const isSmall = width < 768;
	const reach = Math.hypot(width, height) / 2;

	// Into the dot on the i at the start, and out of it at the end.
	const start = Math.min(width * (isSmall ? 0.84 : 0.66), 1040) / WORD.width;
	const depth = at < 5 ? ease(at, 0.2, 1.5) : 1 - ease(at, 9, 10.3);
	const scale = start * ((reach * 1.1) / WORD.dot.radius / start) ** depth;
	const x = mix(width / 2 + (WORD.dot.x - WORD.width / 2) * start, width / 2, depth);
	const y = mix(height / 2 + (350 + WORD.dot.y) * start, height / 2, depth);

	const phoneHeight = Math.min(height * (isSmall ? 0.62 : 0.82), 760);
	const phoneWidth = phoneHeight / 2.06;
	const bezel = phoneWidth * 0.032;
	const radius = phoneWidth * 0.13;
	const inner = { width: phoneWidth - 2 * bezel, height: phoneHeight - 2 * bezel };
	const left = (width - phoneWidth) / 2;
	const top = (height - phoneHeight) / 2;

	const toLogo = ease(at, 1.6, 2.3);
	const toIcon = ease(at, 2.6, 3.3);
	const opens = ease(at, 3.6, 4.2);
	const icon = phoneWidth * 0.2;
	const size = mix(
		mix(reach * 2.1, Math.min(width * 0.6, height * 0.42, 340), toLogo),
		icon,
		toIcon,
	);
	const screenWidth = mix(size, inner.width, opens);
	const screenHeight = mix(size, inner.height, opens);
	const middle = height / 2 + phoneHeight * 0.045 * toIcon * (1 - opens);
	const aside = Math.min(ease(at, 4.1, 4.6), 1 - ease(at, 6, 6.5));

	// The photo starts as the one in the editor, and grows until it is everything.
	const small = 1 - ease(at, 6.75, 7.4);
	const side = (left + bezel) * small;
	const above = (top + bezel + inner.height * 0.1115) * small;
	const below = (height - (top + bezel + inner.height * 0.679)) * small;

	return {
		isDark: at < 1.55 || at > 8,
		hint: 1 - ease(at, 0.05, 0.3),
		word: { x, y, scale, opacity: at < 1.6 || at > 8.9 ? 1 : 0 },
		phone: {
			isShown: at > 1.5 && at < 7.5,
			x: left,
			y: top,
			width: phoneWidth,
			height: phoneHeight,
			bezel,
			radius,
			scale: toIcon > 0 ? mix(1.9, 1, toIcon) : 0,
			shiftX: isSmall ? 0 : aside * width * 0.22,
			shiftY: isSmall ? aside * height * 0.13 : 0,
		},
		screen: {
			x: (width - screenWidth) / 2,
			y: mix(middle, height / 2, opens) - screenHeight / 2,
			width: screenWidth,
			height: screenHeight,
			radius: mix(mix(size / 2, icon * 0.235, toIcon), radius - bezel, opens),
			boat: ease(at, 1.95, 2.3) * (1 - ease(at, 3.65, 3.85)),
			app: ease(at, 3.8, 4.1),
			/** The screen of the app that shows: cameras, photos, editor. */
			page: ease(at, 5.05, 5.45) + ease(at, 6.05, 6.45),
		},
		photo: {
			opacity: at < 8 ? ease(at, 6.45, 6.7) : 1 - ease(at, 9.95, 10.3),
			clip:
				at < 8.95
					? `inset(${above}px ${side}px ${below}px ${side}px)`
					: `circle(${WORD.dot.radius * scale}px at ${x}px ${y}px)`,
		},
		names: Math.min(ease(at, 8.1, 8.4), 1 - ease(at, 8.8, 9.1)),
		caption: (from: number, to: number) => ({
			opacity: between(at, from, to),
			lift: 30 * (1 - ease(at, from, from + 0.3)) - 30 * ease(at, to - 0.25, to),
		}),
		end: ease(at, 10.25, 10.5),
	};
}
