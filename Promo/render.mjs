// Renders promo.html frame by frame with headless Chrome and encodes the frames with ffmpeg.
// Usage: npm i puppeteer-core && node render.mjs [output.mp4]
import { spawn } from "node:child_process";
import { fileURLToPath, pathToFileURL } from "node:url";
import path from "node:path";
import puppeteer from "puppeteer-core";

const here = path.dirname(fileURLToPath(import.meta.url));
const output = process.argv[2] ?? path.join(here, "cloudmusic-promo.mp4");
const fps = 30;
const chrome = process.env.CHROME ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

const browser = await puppeteer.launch({ executablePath: chrome, headless: "new", args: ["--hide-scrollbars", "--allow-file-access-from-files"] });
const page = await browser.newPage();
await page.setViewport({ width: 1920, height: 1080, deviceScaleFactor: 1 });
await page.goto(pathToFileURL(path.join(here, "promo.html")).href, { waitUntil: "networkidle0" });
const frames = Math.round((await page.evaluate(() => window.DURATION)) * fps);

const ffmpeg = spawn("ffmpeg", ["-loglevel", "error", "-y", "-f", "image2pipe", "-framerate", String(fps), "-i", "-",
  "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-pix_fmt", "yuv420p",
  "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-movflags", "+faststart", output], { stdio: ["pipe", "inherit", "inherit"] });
for (let frame = 0; frame < frames; frame++) {
  await page.evaluate((t) => window.seek(t), frame / fps);
  const image = await page.screenshot({ type: "png" });
  if (!ffmpeg.stdin.write(image)) await new Promise((resolve) => ffmpeg.stdin.once("drain", resolve));
}
ffmpeg.stdin.end();
const status = await new Promise((resolve) => ffmpeg.on("close", resolve));
await browser.close();
if (status !== 0) {
  console.error(`ffmpeg exited with ${status}; ${output} is not usable`);
  process.exit(1);
}
console.log(`${frames} frames -> ${output}`);
