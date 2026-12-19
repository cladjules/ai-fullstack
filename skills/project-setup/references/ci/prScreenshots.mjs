// Takes before/after screenshots of each route at desktop and mobile width, and writes the PR comment that shows
// them. Run by pr-screenshots.yml from the default branch, never from the PR. It only loads pages: no clicks, no sign-in.
//
// Env: ROUTES (one per line), AFTER_URL (the preview), BEFORE_URL (optional: staging, never production),
// BEFORE_HTTP_BASIC_AUTH (optional "user:password", sent to BEFORE_URL only), AFTER_HTTP_BASIC_AUTH (optional
// "user:password" for a preview behind the app's own basic auth, sent to AFTER_URL only),
// VERCEL_AUTOMATION_BYPASS_SECRET (optional, sent to AFTER_URL only), OUT_DIR, IMAGE_BASE (the URL the images will be
// served from), SHA.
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

const sides = [
  { name: "after", base: env.AFTER_URL },
  { name: "before", base: env.BEFORE_URL },
].filter((s) => s.base);

const slug = (route) => route.replace(/[^A-Za-z0-9]+/g, "-").replace(/^-|-$/g, "") || "home";

async function contextFor(browser, side, viewport) {
  const origin = new URL(side.base).origin;
  const options = { viewport: { width: viewport.width, height: viewport.height }, reducedMotion: "reduce" };
  // Each side's credentials go to its own origin only.
  const basicAuth = side.name === "before" ? env.BEFORE_HTTP_BASIC_AUTH : env.AFTER_HTTP_BASIC_AUTH;
  if (basicAuth) {
    const [username, ...rest] = basicAuth.split(":");
    options.httpCredentials = { username, password: rest.join(":"), origin };
  }
  const context = await browser.newContext(options);
  if (side.name === "after" && env.VERCEL_AUTOMATION_BYPASS_SECRET) {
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

async function shoot(context, base, route, file) {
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
    const entry = { route, viewport: viewport.name, show: viewport.show };
    for (const side of sides) {
      const context = await contextFor(browser, side, viewport);
      entry[side.name] = await shoot(context, side.base, route, `${slug(route)}-${viewport.name}-${side.name}.png`);
      await context.close();
    }
    results.push(entry);
  }
}
await browser.close();
writeFileSync(join(outDir, "manifest.json"), JSON.stringify(results, null, 2));

// The comment: one section per route, before and after side by side.
const cell = (shot, width) => {
  if (!shot) return "not taken";
  if (!shot.file) return `failed: ${shot.error}`;
  const note = shot.status >= 400 ? `<br>HTTP ${shot.status}` : "";
  return `<img src="${env.IMAGE_BASE}/${shot.file}?raw=true" width="${width}">${note}`;
};
const lines = [
  "<!-- pr-screenshots -->",
  `### Screenshots for \`${(env.SHA ?? "").slice(0, 7)}\``,
  sides.length === 2
    ? "Before: the base environment. After: this PR's preview. Taken by CI; the agent cannot edit them."
    : "This PR's preview (no base environment is set, so there is no before). Taken by CI; the agent cannot edit them.",
];
for (const route of routes) {
  lines.push("", `#### \`${route}\``, "", "| | Before | After |", "| --- | --- | --- |");
  for (const entry of results.filter((e) => e.route === route)) {
    const before = entry.before?.status === 404 ? "new page" : cell(entry.before, entry.show);
    lines.push(`| ${entry.viewport} | ${before} | ${cell(entry.after, entry.show)} |`);
  }
}
writeFileSync(join(outDir, "comment.md"), `${lines.join("\n")}\n`);
console.log(`${results.length} screenshot pairs for ${routes.length} route(s)`);
