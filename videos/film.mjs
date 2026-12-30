// Cuts a video from clips of the app: node videos/film.mjs <plan.json> <folder with clips> <en|es> <out.mp4>
// The folder has one recording for each clip in the plan, such as gallery.mov. FFMPEG can name another ffmpeg.
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync } from "node:fs";
import { createServer } from "node:http";
import { createRequire } from "node:module";
import { tmpdir } from "node:os";
import { join, parse } from "node:path";

const { chromium } = createRequire(new URL("../web/package.json", import.meta.url))(
	"@playwright/test",
);
const FONT = new URL(
	"../web/node_modules/@fontsource-variable/funnel-display/files/funnel-display-latin-wght-normal.woff2",
	import.meta.url,
);
const FPS = 30;
const PAGES = 4;
const [planFile, folder, language, out] = process.argv.slice(2);
if (!out) throw new Error("Needs a plan, a folder with clips, a language and a name for the video");
const plan = JSON.parse(readFileSync(planFile, "utf8"));
const [width, height] = plan.size;
const work = mkdtempSync(join(tmpdir(), "sunpier-video-"));

function ffmpeg(...options) {
	const { status, stderr, error } = spawnSync(
		process.env.FFMPEG ?? "ffmpeg",
		["-y", "-loglevel", "error", ...options],
		{ encoding: "utf8" },
	);
	if (status !== 0) throw new Error(stderr || String(error));
}

try {
	const files = readdirSync(folder);
	const counts = {};
	for (const { clip } of plan.scenes) {
		const file = files.find((name) => parse(name).name === clip);
		if (!file) throw new Error(`There is no recording called ${clip} in ${folder}`);
		const frames = join(work, "clips", clip);
		mkdirSync(frames, { recursive: true });
		const shape = `fps=${FPS},scale=${width}:${height}:force_original_aspect_ratio=increase:flags=lanczos,crop=${width}:${height}`;
		ffmpeg("-i", join(folder, file), "-vf", shape, "-q:v", "2", join(frames, "%05d.jpg"));
		counts[clip] = readdirSync(frames).length;
	}

	const logo = readFileSync(new URL("../web/src/components/logo.tsx", import.meta.url), "utf8");
	const letters = /LETTERS =\s*"([^"]+)"/.exec(logo)?.[1];
	const fixed = {
		"/": [new URL("scene.html", import.meta.url), "text/html"],
		"/font.woff2": [FONT, "font/woff2"],
	};
	const server = createServer((request, response) => {
		const { pathname } = new URL(request.url, "http://localhost");
		if (pathname === "/setup.json") {
			return response.end(JSON.stringify({ plan, language, letters, counts }));
		}
		const clip = /^\/clips\/(\w+)\/(\d+\.jpg)$/.exec(pathname);
		const [file, type] = clip
			? [join(work, "clips", clip[1], clip[2]), "image/jpeg"]
			: (fixed[pathname] ?? []);
		if (!file) return response.writeHead(404).end();
		response.writeHead(200, { "content-type": type }).end(readFileSync(file));
	});
	await new Promise((ready) => server.listen(0, "127.0.0.1", ready));

	const pictures = join(work, "frames");
	mkdirSync(pictures);
	const browser = await chromium.launch({ channel: process.env.CHANNEL });
	await Promise.all(
		Array.from({ length: PAGES }, async (_, turn) => {
			const page = await browser.newPage({ viewport: { width, height } });
			await page.goto(`http://127.0.0.1:${server.address().port}/`);
			await page.waitForFunction(() => window.draw);
			const total = Math.round((await page.evaluate(() => window.length)) * FPS);
			for (let frame = turn; frame < total; frame += PAGES) {
				await page.evaluate((time) => window.draw(time), frame / FPS);
				const path = join(pictures, `${String(frame).padStart(5, "0")}.jpg`);
				await page.screenshot({ path, type: "jpeg", quality: 95 });
			}
		}),
	);
	await browser.close();
	server.close();

	// What Apple asks for: H.264 High 4.0 at 10 to 12 Mbps, and stereo sound, which is silent for now.
	ffmpeg(
		...["-framerate", String(FPS), "-i", join(pictures, "%05d.jpg")],
		...["-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=48000", "-shortest"],
		...["-c:v", "libx264", "-profile:v", "high", "-level", "4.0"],
		...["-b:v", "11M", "-maxrate", "12M", "-bufsize", "24M", "-preset", "slow"],
		// Screenshots use all 256 levels, video players expect fewer.
		...["-vf", "scale=out_range=tv:out_color_matrix=bt709,format=yuv420p", "-color_range", "tv"],
		...["-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709"],
		...["-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", out],
	);
} finally {
	rmSync(work, { recursive: true, force: true });
}
