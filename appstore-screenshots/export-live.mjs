import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";

const require = createRequire(import.meta.url);
const { chromium } = require("/opt/homebrew/lib/node_modules/playwright");

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const repoRoot = path.resolve(__dirname, "..");
const outRoot = path.join(__dirname, "output", "live");

const FPS = 30;
const DURATION_MS = 3200;
const TOTAL_FRAMES = Math.round((DURATION_MS / 1000) * FPS);

const MIME = {
  ".html": "text/html; charset=utf-8",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".jpeg": "image/jpeg",
};

function startServer() {
  return new Promise((resolve) => {
    const server = http.createServer((req, res) => {
      const urlPath = decodeURIComponent((req.url || "/").split("?")[0]);
      const safePath = path.normalize(urlPath).replace(/^(\.\.[/\\])+/, "");
      let filePath = path.join(repoRoot, safePath);
      if (!fs.existsSync(filePath)) {
        res.writeHead(404);
        res.end("Not found");
        return;
      }
      const ext = path.extname(filePath).toLowerCase();
      res.writeHead(200, { "Content-Type": MIME[ext] || "application/octet-stream" });
      fs.createReadStream(filePath).pipe(res);
    });
    server.listen(0, "127.0.0.1", () => resolve({ server, port: server.address().port }));
  });
}

async function main() {
  const args = process.argv.slice(2);
  const langArg = args.find((a) => a.startsWith("--lang="))?.split("=")[1] || "zh";
  const slidesArg = args.find((a) => a.startsWith("--slides="))?.split("=")[1];
  const slideNums = slidesArg
    ? slidesArg.split(",").map((n) => Number(n.trim())).filter(Boolean)
    : [1, 2, 3, 4, 5, 6, 7];

  const { server, port } = await startServer();
  const executablePath = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
  const browser = await chromium.launch({
    headless: true,
    ...(fs.existsSync(executablePath) ? { executablePath } : {}),
  });

  try {
    const context = await browser.newContext({
      viewport: { width: 1800, height: 2400 },
      deviceScaleFactor: 1,
    });
    const page = await context.newPage();
    const langDir = path.join(outRoot, langArg);
    fs.mkdirSync(langDir, { recursive: true });

    const url = `http://127.0.0.1:${port}/appstore-screenshots/index.html?export=1&lang=${langArg}`;
    await page.goto(url, { waitUntil: "networkidle" });
    await page.evaluate(() => document.fonts.ready);

    const posters = page.locator(".poster");
    const totalPosters = await posters.count();
    const targets = slidesArg
      ? slideNums.filter((n) => n >= 1 && n <= totalPosters)
      : Array.from({ length: totalPosters }, (_, i) => i + 1);

    for (const num of targets) {
      const framesDir = path.join(langDir, `_frames_0${num}`);
      fs.mkdirSync(framesDir, { recursive: true });
      const locator = posters.nth(num - 1);
      await locator.scrollIntoViewIfNeeded();

      for (let f = 0; f < TOTAL_FRAMES; f++) {
        const ms = Math.round((f / FPS) * 1000);
        await page.evaluate((t) => window.__setTimelineMs(t), ms);
        const framePath = path.join(framesDir, `frame_${String(f).padStart(4, "0")}.jpg`);
        await locator.screenshot({ path: framePath, type: "jpeg", quality: 94 });
      }

      const movPath = path.join(langDir, `0${num}.mov`);
      const coverPath = path.join(langDir, `0${num}_cover.jpg`);
      fs.copyFileSync(path.join(framesDir, `frame_${String(Math.floor(TOTAL_FRAMES / 2)).padStart(4, "0")}.jpg`), coverPath);

      const ff = spawnSync("ffmpeg", [
        "-y",
        "-framerate", String(FPS),
        "-i", path.join(framesDir, "frame_%04d.jpg"),
        "-vf", "scale=1080:1440:flags=lanczos,format=yuv420p",
        "-c:v", "libx264",
        "-crf", "18",
        "-preset", "medium",
        "-movflags", "+faststart",
        movPath,
      ], { stdio: "pipe" });

      if (ff.status !== 0) {
        throw new Error(`ffmpeg failed on slide ${num}: ${ff.stderr?.toString()}`);
      }

      fs.rmSync(framesDir, { recursive: true, force: true });
      console.log(`Exported Live Photo video: ${path.relative(repoRoot, movPath)}`);
    }
  } finally {
    await browser.close();
    server.close();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
