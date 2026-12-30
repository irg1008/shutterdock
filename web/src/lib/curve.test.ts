import { describe, expect, test } from "bun:test";

import { curve, type Point, samples } from "./curve";

const straight: Point[] = [
	[0, 0],
	[0.25, 0.25],
	[0.5, 0.5],
	[0.75, 0.75],
	[1, 1],
];

describe("curve", () => {
	test("a straight one changes nothing", () => {
		const line = curve(straight);
		for (const x of [0, 0.1, 0.33, 0.5, 0.9, 1]) expect(line(x)).toBeCloseTo(x, 6);
	});

	test("goes through its points", () => {
		const points: Point[] = [
			[0, 0.05],
			[0.25, 0.15],
			[0.5, 0.55],
			[0.75, 0.9],
			[1, 0.95],
		];
		const line = curve(points);
		for (const [x, y] of points) expect(line(x)).toBeCloseTo(y, 6);
	});

	test("never goes back down between rising points", () => {
		const steep = samples(
			curve([
				[0, 0],
				[0.25, 0.01],
				[0.5, 0.98],
				[0.75, 0.99],
				[1, 1],
			]),
		);
		for (let i = 1; i < steep.length; i++) {
			expect(steep[i] ?? 0).toBeGreaterThanOrEqual((steep[i - 1] ?? 0) - 1e-9);
		}
	});

	test("stays between black and white", () => {
		const wild = samples(
			curve([
				[0, 1],
				[0.25, 0],
				[0.5, 1],
				[0.75, 0],
				[1, 1],
			]),
		);
		expect(Math.min(...wild)).toBeGreaterThanOrEqual(0);
		expect(Math.max(...wild)).toBeLessThanOrEqual(1);
	});
});
