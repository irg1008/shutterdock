// Films the website's example for TikTok, Reels and Shorts: node videos/social.mjs <en|es> <out.mp4>
// The website has to run on localhost:3000, or at the address in SITE.
import { mkdirSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

import { chromium, encode, FPS, frameName } from "./video.mjs";

const TEXTS = {
	en: {
		page: "/example",
		hook: ["Your best photos are stuck in your camera."],
		end: ["Get them out.", "Join the beta at sunpier.app", "Film looks are part of Pro"],
	},
	es: {
		page: "/es/example",
		hook: ["Tus mejores fotos siguen dentro de la cámara."],
		end: [
			"Sácalas de ahí.",
			"Prueba la beta en sunpier.app",
			"Los looks de película son parte de Pro",
		],
	},
};
const [language, out] = process.argv.slice(2);
const texts = TEXTS[language];
if (!texts || !out) throw new Error("Needs a language, en or es, and a name for the video");

// Seconds of the video, and how many screens the example is scrolled then. The example ends as it starts, with the
// name, and the video starts and ends with the eight looks. So it can play in a loop without a visible cut.
const OPENING = [
	[0, 9.3],
	[2.3, 9.42],
	[4, 11.35],
];
const TOUR = [
	[4, 0],
	[4.3, 0],
	[5.7, 1.9],
	[6.4, 2.95],
	[7.3, 4.2],
	[8.7, 4.42],
	[9.4, 5.2],
	[10.8, 5.42],
	[11.5, 6.25],
	[13.2, 6.7],
	[14.3, 8.15],
	[15.2, 8.35],
	[16.2, 9.25],
	[18.6, 9.3],
];
const LENGTH = 18.6;

function scrolled(keys, time) {
	const next = Math.max(
		1,
		keys.findIndex(([seconds]) => seconds >= time),
	);
	const [from, start] = keys[next - 1];
	const [to, end] = keys[next];
	const share = Math.min(1, Math.max(0, (time - from) / (to - from)));
	return start + (end - start) * share * share * (3 - 2 * share);
}

const soft = (share) => {
	const part = Math.min(1, Math.max(0, share));
	return part * part * (3 - 2 * part);
};
/** Darkens the photo under the texts. It stays on at the end, since the start has it too. */
const shadeShows = (time) => Math.max(hookShows(time), soft((time - 16.1) / 0.35));
/** The hook is there from the first frame, since that one is the preview picture too. */
const hookShows = (time) => 1 - soft((time - 2.1) / 0.3);
const endShows = (time) => soft((time - 16.1) / 0.35) * (1 - soft((time - LENGTH + 0.2) / 0.2));

// The apps put their buttons over the edges, so what matters stays away from them.
const STYLE = `
	main > a, main a[href], main button, main p[aria-hidden] { display: none !important }
	::-webkit-scrollbar { display: none }
	p[class*="vertical-rl"] { bottom: 190px !important }
	.said { position: fixed; z-index: 9; inset: 0; padding: 150px 74px 0 30px; color: #fff3e0; opacity: 0 }
	#said-shade { background: linear-gradient(rgb(20 16 12 / 0.78), rgb(20 16 12 / 0.45) 58%, transparent 82%) }
	.said b { display: block; font: 600 50px/1.02 "Funnel Display Variable"; letter-spacing: -0.035em; text-wrap: balance }
	.said span { display: block; margin-top: 18px; font: 600 23px/1.25 "Funnel Display Variable"; color: #ff9a4d }
	.said small { display: block; margin-top: 10px; font: 500 14px/1.3 "Funnel Sans Variable" }
`;

const work = mkdtempSync(join(tmpdir(), "sunpier-video-"));
const pictures = join(work, "frames");
mkdirSync(pictures);

/** Films a part of the video. The page's clock only runs from frame to frame, so a slow computer films the same. */
async function film(browser, keys, first, last) {
	const page = await browser.newPage({
		viewport: { width: 432, height: 768 },
		deviceScaleFactor: 2.5,
		locale: language,
	});
	await page.clock.install();
	await page.goto((process.env.SITE ?? "http://localhost:3000") + texts.page);
	await page.clock.runFor(1000);
	await page.waitForSelector("html[data-hydrated]");
	await page.addStyleTag({ content: STYLE });
	await page.evaluate(async ({ hook, end }) => {
		const tags = ["b", "span", "small"];
		for (const [name, lines] of Object.entries({ shade: [], hook, end })) {
			const said = document.createElement("div");
			said.className = "said";
			said.id = `said-${name}`;
			said.append(
				...lines.map((line, index) =>
					Object.assign(document.createElement(tags[index]), { textContent: line }),
				),
			);
			document.body.append(said);
		}
		await document.fonts.ready;
	}, texts);
	const show = (time) =>
		page.evaluate(
			async ([screens, shade, hook, end]) => {
				const stage = document.querySelector("main > div");
				scrollTo({ top: screens * stage.clientHeight, behavior: "instant" });
				document.querySelector("#said-shade").style.opacity = shade;
				document.querySelector("#said-hook").style.opacity = hook;
				document.querySelector("#said-end").style.opacity = end;
				// The page hears of the scrolling before the next frame is drawn.
				await new Promise((ready) => {
					const { port1, port2 } = new MessageChannel();
					port1.onmessage = ready;
					port2.postMessage(0);
				});
			},
			[scrolled(keys, time), shadeShows(time), hookShows(time), endShows(time)],
		);
	await show(first / FPS);
	await page.evaluate(() => Promise.all([...document.images].map((image) => image.decode())));
	for (let step = 0; step < 60; step++) await page.clock.runFor(33);
	for (let frame = first; frame < last; frame++) {
		await show(frame / FPS);
		await page.clock.runFor(33);
		await page.screenshot({ path: frameName(pictures, frame), type: "jpeg", quality: 95 });
	}
	await page.close();
}

try {
	const browser = await chromium.launch({ channel: process.env.CHANNEL });
	const cut = TOUR[0][0] * FPS;
	const total = Math.round(LENGTH * FPS);
	const third = Math.ceil((total - cut) / 3);
	await Promise.all([
		film(browser, OPENING, 0, cut),
		...[0, 1, 2].map((part) =>
			film(browser, TOUR, cut + part * third, Math.min(total, cut + (part + 1) * third)),
		),
	]);
	await browser.close();
	encode(pictures, "4.2", out);
} finally {
	rmSync(work, { recursive: true, force: true });
}
