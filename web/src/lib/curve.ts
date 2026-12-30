export type Point = readonly [x: number, y: number];

/** Draws a smooth curve through the points that never overshoots them, like Curve.swift in the app. */
export function curve(points: readonly Point[]): (x: number) => number {
	const at = (i: number) => points[i] ?? ([0, 0] as const);
	const steps = points.slice(1).map((point, i) => {
		const from = at(i);
		return (point[1] - from[1]) / Math.max(point[0] - from[0], 1e-4);
	});
	const step = (i: number) => steps[i] ?? 0;
	const slopes = points.map((_, i) => {
		if (i === 0) return step(0);
		if (i === points.length - 1) return step(i - 1);
		return step(i - 1) * step(i) <= 0 ? 0 : (step(i - 1) + step(i)) / 2;
	});
	const slope = (i: number) => slopes[i] ?? 0;
	for (let i = 0; i < steps.length; i++) {
		if (step(i) === 0) {
			slopes[i] = slopes[i + 1] = 0;
			continue;
		}
		const length = Math.hypot(slope(i) / step(i), slope(i + 1) / step(i));
		if (length > 3) {
			slopes[i] = (slope(i) * 3) / length;
			slopes[i + 1] = (slope(i + 1) * 3) / length;
		}
	}
	return (x) => {
		const next = points.findIndex((point) => point[0] >= x);
		const i = Math.min(Math.max((next < 0 ? points.length : next) - 1, 0), points.length - 2);
		const [x0, y0] = at(i);
		const [x1, y1] = at(i + 1);
		const width = x1 - x0;
		const t = Math.min(Math.max((x - x0) / width, 0), 1);
		const y =
			(2 * t ** 3 - 3 * t ** 2 + 1) * y0 +
			(t ** 3 - 2 * t ** 2 + t) * width * slope(i) +
			(3 * t ** 2 - 2 * t ** 3) * y1 +
			(t ** 3 - t ** 2) * width * slope(i + 1);
		return Math.min(Math.max(y, 0), 1);
	};
}

const SAMPLES = 64;

/** The curve as evenly spaced values, for an SVG filter or a line. */
export function samples(of: (x: number) => number): number[] {
	return Array.from({ length: SAMPLES + 1 }, (_, i) => of(i / SAMPLES));
}
