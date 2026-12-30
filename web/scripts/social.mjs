/** Makes public/social.jpg, the picture of shared links, from the first screen: node scripts/social.mjs, with the site at port 3000. */
import { chromium } from "@playwright/test";

const browser = await chromium.launch({ channel: process.env.CHANNEL });
const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, locale: "en-US" });
await page.goto("http://localhost:3000/");
await page.waitForSelector("html[data-hydrated]");
await page.addStyleTag({ content: ".hero nav, .hero a, .hero p { visibility: hidden }" });
await page.waitForLoadState("networkidle");
await page.screenshot({ path: "public/social.jpg", quality: 88 });
await browser.close();
