import { spawnSync } from "node:child_process";
import { createRequire } from "node:module";
import { join } from "node:path";

// The browser and the fonts are the website's.
export const { chromium } = createRequire(new URL("../web/package.json", import.meta.url))(
	"@playwright/test",
);
export const FPS = 30;

/** FFMPEG can name another one than the installed ffmpeg. */
export function ffmpeg(...options) {
	const { status, stderr, error } = spawnSync(
		process.env.FFMPEG ?? "ffmpeg",
		["-y", "-loglevel", "error", ...options],
		{ encoding: "utf8" },
	);
	if (status !== 0) throw new Error(stderr || String(error));
}

export const frameName = (folder, frame) => join(folder, `${String(frame).padStart(5, "0")}.jpg`);

/** What Apple asks for, and social media takes too: H.264 High at 10 to 12 Mbps, and stereo sound, which is silent for now. */
export function encode(folder, level, out) {
	ffmpeg(
		...["-framerate", String(FPS), "-i", join(folder, "%05d.jpg")],
		...["-f", "lavfi", "-i", "anullsrc=channel_layout=stereo:sample_rate=48000", "-shortest"],
		...["-c:v", "libx264", "-profile:v", "high", "-level", level],
		...["-b:v", "11M", "-maxrate", "12M", "-bufsize", "24M", "-preset", "slow"],
		// Screenshots use all 256 levels, video players expect fewer.
		...["-vf", "scale=out_range=tv:out_color_matrix=bt709,format=yuv420p", "-color_range", "tv"],
		...["-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709"],
		...["-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", out],
	);
}
