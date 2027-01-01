// Takes screenshots of each route on the PR's preview, at desktop and mobile width, and writes the PR comment that
// shows them. Run by pr-preview.yml from the default branch, never from the PR. It only loads pages: no clicks, no
// sign-in.
//
// Env: ROUTES (one per line), AFTER_URL (the preview), AFTER_HTTP_BASIC_AUTH (optional "user:password" for a preview
// behind the app's own basic auth), VERCEL_AUTOMATION_BYPASS_SECRET (optional), both sent to the preview only,
// OUT_DIR, IMAGE_BASE (the URL the images will be served from), SHA.
import { chromium } from "playwright";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const env = process.env;
const routes = (env.ROUTES ?? "").split("\n").map((r) => r.trim()).filter(Boolean);
const outDir = env.OUT_DIR ?? "shots";
const maxHeight = 2400;
const viewports = [
  { name: "desktop", width: 1280, height: 800, show: 420 },
  { name: "mobile", width: 390, height: 844, show: 190 },
];

const base = env.AFTER_URL;

const slug = (route) => route.replace(/[^A-Za-z0-9]+/g, "-").replace(/^-|-$/g, "") || "home";

async function contextFor(browser, viewport) {
  const origin = new URL(base).origin;
  const options = { viewport: { width: viewport.width, height: viewport.height }, reducedMotion: "reduce" };
  // The preview's credentials go to its own origin only.
  if (env.AFTER_HTTP_BASIC_AUTH) {
    const [username, ...rest] = env.AFTER_HTTP_BASIC_AUTH.split(":");
    options.httpCredentials = { username, password: rest.join(":"), origin };
  }
  const context = await browser.newContext(options);
  if (env.VERCEL_AUTOMATION_BYPASS_SECRET) {
    // The bypass header goes to the preview only, never to third-party hosts the page loads.
    await context.route("**/*", (route) => {
      const request = route.request();
      if (new URL(request.url()).origin !== origin) return route.continue();
      return route.continue({
        headers: {
          ...request.headers(),
          "x-vercel-protection-bypass": env.VERCEL_AUTOMATION_BYPASS_SECRET,
          "x-vercel-set-bypass-cookie": "true",
        },
      });
    });
  }
  return context;
}

async function shoot(context, route, file) {
  const page = await context.newPage();
  try {
    const response = await page.goto(new URL(route, base).toString(), { waitUntil: "networkidle", timeout: 45_000 });
    const status = response?.status() ?? 0;
    const height = await page.evaluate(() => document.documentElement.scrollHeight);
    const width = page.viewportSize().width;
    await page.screenshot({
      path: join(outDir, file),
      fullPage: true,
      clip: { x: 0, y: 0, width, height: Math.min(height, maxHeight) },
      animations: "disabled",
    });
    return { file, status };
  } catch (error) {
    return { file: null, status: 0, error: String(error.message ?? error).split("\n")[0].slice(0, 120) };
  } finally {
    await page.close();
  }
}

mkdirSync(outDir, { recursive: true });
const browser = await chromium.launch();
const results = [];
for (const route of routes) {
  for (const viewport of viewports) {
    const context = await contextFor(browser, viewport);
    const shot = await shoot(context, route, `${slug(route)}-${viewport.name}.png`);
    await context.close();
    results.push({ route, viewport: viewport.name, show: viewport.show, shot });
  }
}
await browser.close();
writeFileSync(join(outDir, "manifest.json"), JSON.stringify(results, null, 2));

// The comment: one row per route, desktop and mobile side by side.
const cell = (shot, width) => {
  if (!shot) return "not taken";
  if (!shot.file) return `failed: ${shot.error}`;
  const note = shot.status >= 400 ? `<br>HTTP ${shot.status}` : "";
  return `<img src="${env.IMAGE_BASE}/${shot.file}?raw=true" width="${width}">${note}`;
};
const lines = [
  "<!-- pr-screenshots -->",
  `### Screenshots for \`${(env.SHA ?? "").slice(0, 7)}\``,
  "This PR's preview, taken by CI; the agent cannot edit them.",
  "",
  "| Page | Desktop | Mobile |",
  "| --- | --- | --- |",
];
for (const route of routes) {
  const of = (name) => results.find((e) => e.route === route && e.viewport === name);
  const desktop = of("desktop");
  const mobile = of("mobile");
  lines.push(`| \`${route}\` | ${cell(desktop.shot, desktop.show)} | ${cell(mobile.shot, mobile.show)} |`);
}
writeFileSync(join(outDir, "comment.md"), `${lines.join("\n")}\n`);
console.log(`${results.length} screenshots for ${routes.length} route(s)`);
