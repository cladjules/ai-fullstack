#!/usr/bin/env node
// Checks that the skills stay wired together: every SKILL.md is named after its folder, and no two
// share a name (linkSkills.sh links each one under its folder's name), its Codex metadata names it,
// the plugin manifests list its parent folder, and the relative links and cross-skill paths in the
// Markdown files point at files that exist. Usage: node scripts/checkSkills.mjs
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { basename, dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const repositoryRoot = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const errors = [];
const fail = (file, message) => errors.push(`${relative(repositoryRoot, file)}: ${message}`);

const trackedFiles = execFileSync("git", ["ls-files"], { cwd: repositoryRoot, encoding: "utf8" })
  .split("\n")
  .filter(Boolean)
  .map((file) => join(repositoryRoot, file))
  .filter((file) => existsSync(file));

// Shared skills live under skills/. A skill inside a Hermes profile distribution (a folder holding
// distribution.yaml) belongs to that profile and is installed with it, not linked.
const insideDistribution = (file) => {
  for (let dir = dirname(file); dir.startsWith(`${repositoryRoot}/`); dir = dirname(dir)) {
    if (existsSync(join(dir, "distribution.yaml"))) return true;
  }
  return false;
};
const skillDirs = trackedFiles
  .filter((file) => basename(file) === "SKILL.md" && relative(repositoryRoot, file).startsWith("skills/"))
  .filter((file) => !insideDistribution(file))
  .map(dirname);

for (const skillDir of skillDirs) {
  const skillFile = join(skillDir, "SKILL.md");
  const frontmatter = readFileSync(skillFile, "utf8").match(/^---\n([\s\S]*?)\n---\n/)?.[1] ?? "";
  const name = frontmatter.match(/^name: (.+)$/m)?.[1]?.trim();
  const description = frontmatter.match(/^description: (.+)$/m)?.[1]?.trim();

  if (!name) fail(skillFile, "frontmatter has no name");
  if (!description) fail(skillFile, "frontmatter has no description");
  if (name && name !== basename(skillDir)) fail(skillFile, `name "${name}" does not match its folder "${basename(skillDir)}"`);

  const codexFile = join(skillDir, "agents/openai.yaml");
  if (!existsSync(codexFile)) fail(skillDir, "has no agents/openai.yaml");
  else if (name && !readFileSync(codexFile, "utf8").includes(`$${name}`)) fail(codexFile, `default_prompt does not name $${name}`);
}
// linkSkills.sh links every skill under its folder's name, so two folders with one name would replace each other's link.
const byFolderName = Map.groupBy(skillDirs, (dir) => basename(dir));
for (const [folderName, dirs] of byFolderName) {
  if (dirs.length > 1) fail(dirs[0], `shares the folder name "${folderName}" with ${dirs.slice(1).map((dir) => relative(repositoryRoot, dir)).join(", ")}`);
}

// Every JSON file parses (manifests, the plan schema, profile config).
for (const file of trackedFiles.filter((file) => file.endsWith(".json"))) {
  try {
    JSON.parse(readFileSync(file, "utf8"));
  } catch (error) {
    fail(file, `is not valid JSON (${error.message})`);
  }
}

// Build agents (coding's Parallel Build): each agents/*.md is named after its file and declares its tools and
// model; the guard's build roles and the plan schema's owners name the same agents.
const agentFiles = trackedFiles.filter((file) => relative(repositoryRoot, file).startsWith("agents/") && file.endsWith(".md"));
const agentNames = [];
for (const file of agentFiles) {
  const frontmatter = readFileSync(file, "utf8").match(/^---\n([\s\S]*?)\n---\n/)?.[1] ?? "";
  const field = (key) => frontmatter.match(new RegExp(`^${key}: (.+)$`, "m"))?.[1]?.trim();
  const name = field("name");
  for (const key of ["name", "description", "tools", "model"]) if (!field(key)) fail(file, `frontmatter has no ${key}`);
  if (name && name !== basename(file, ".md")) fail(file, `name "${name}" does not match its file`);
  if (name) agentNames.push(name);
}
const guardFile = join(repositoryRoot, "guardrails/guard.sh");
const guardText = readFileSync(guardFile, "utf8");
const roles = (variable) => guardText.match(new RegExp(`^${variable}=" ([^"]*) "$`, "m"))?.[1]?.split(" ") ?? [];
const writerRoles = roles("build_writer_roles");
const guardRoles = [...writerRoles, ...roles("build_checker_roles")];
const sameSet = (a, b) => JSON.stringify([...a].sort()) === JSON.stringify([...b].sort());
if (!sameSet(agentNames, guardRoles)) fail(guardFile, `build roles (${guardRoles.join(", ")}) differ from the agents in agents/ (${agentNames.join(", ")})`);
const schemaPath = "skills/operations/autopilot-setup/hermes/schemas/plan.json";
const owners = readJson(schemaPath).properties?.changes?.items?.properties?.owner?.enum ?? [];
if (!sameSet(owners, ["session", ...writerRoles])) fail(join(repositoryRoot, schemaPath), `owners (${owners.join(", ")}) differ from session plus the guard's writer roles (${writerRoles.join(", ")})`);

// Plugin manifests (Claude Code and Codex): one name and version, the same skill folders, and every skill's
// parent folder listed. Neither tool finds a skill nested below a listed folder's direct children.
function readJson(path) {
  try {
    return JSON.parse(readFileSync(join(repositoryRoot, path), "utf8"));
  } catch (error) {
    fail(join(repositoryRoot, path), `is not readable JSON (${error.message})`);
    return {};
  }
}
const manifests = { ".claude-plugin/plugin.json": readJson(".claude-plugin/plugin.json"), ".codex-plugin/plugin.json": readJson(".codex-plugin/plugin.json") };
const [first, ...others] = Object.entries(manifests);
for (const [path, manifest] of others) {
  for (const key of ["name", "version"]) {
    if (manifest[key] !== first[1][key]) fail(join(repositoryRoot, path), `${key} "${manifest[key]}" differs from ${first[0]} ("${first[1][key]}")`);
  }
  if (JSON.stringify(manifest.skills) !== JSON.stringify(first[1].skills)) fail(join(repositoryRoot, path), `skills differs from ${first[0]}`);
}
for (const [path, manifest] of Object.entries(manifests)) {
  const listed = (manifest.skills ?? []).map((dir) => resolve(repositoryRoot, dir));
  for (const dir of listed) if (!existsSync(dir)) fail(join(repositoryRoot, path), `lists ${relative(repositoryRoot, dir)}, which does not exist`);
  for (const skillDir of skillDirs) {
    if (!listed.includes(dirname(skillDir))) fail(join(repositoryRoot, path), `does not list ${relative(repositoryRoot, dirname(skillDir))}, so ${basename(skillDir)} would not load`);
  }
  if (manifest.hooks && !existsSync(resolve(repositoryRoot, manifest.hooks))) fail(join(repositoryRoot, path), `hooks ${manifest.hooks} does not exist`);
}
const pluginName = first[1].name;
for (const path of [".claude-plugin/marketplace.json", ".agents/plugins/marketplace.json"]) {
  const names = (readJson(path).plugins ?? []).map((plugin) => plugin.name);
  if (!names.includes(pluginName)) fail(join(repositoryRoot, path), `does not offer the plugin "${pluginName}"`);
}

// Links and paths in Markdown, outside fenced code blocks. A Markdown link target is checked when it
// looks like a path (has a slash or an extension); a backticked path is checked when it starts with
// ../ inside a skill, or with skills/ anywhere, where it may be relative to the repository or to the
// skill's own folder (the coding skill keeps references in its own skills/ folder).
const isPath = (target) => /\/|\.[a-z]+$/i.test(target);
const skillRootOf = (file) => skillDirs.filter((dir) => file.startsWith(`${dir}/`)).sort((a, b) => b.length - a.length)[0];
for (const file of trackedFiles.filter((file) => file.endsWith(".md"))) {
  const prose = readFileSync(file, "utf8").replace(/^```[\s\S]*?^```/gm, "");
  const skillRoot = skillRootOf(file);
  const candidates = [
    ...[...prose.matchAll(/\]\(([^)\s]+)\)/g)]
      .map(([, target]) => target.split("#")[0])
      .filter((target) => target && !/^[a-z]+:/i.test(target) && isPath(target))
      .map((target) => [target, [resolve(dirname(file), target)]]),
    ...[...prose.matchAll(/`((?:\.\.\/)+[^`\s]+)`/g)]
      .filter(([, target]) => skillRoot && !target.includes("node_modules"))
      .map(([, target]) => [target, [resolve(dirname(file), target)]]),
    ...[...prose.matchAll(/`(skills\/[^`\s]+)`/g)].map(([, target]) => [
      target,
      [resolve(repositoryRoot, target), ...(skillRoot ? [resolve(skillRoot, target)] : [])],
    ]),
  ];
  for (const [target, paths] of new Map(candidates)) {
    if (!paths.some((path) => existsSync(path))) fail(file, `points at ${target}, which does not exist`);
  }
}

if (errors.length > 0) {
  console.error(errors.join("\n"));
  console.error(`${errors.length} problem(s) in ${skillDirs.length} skills`);
  process.exit(1);
}
console.log(`${skillDirs.length} skills checked: names, metadata, manifests, and links are consistent`);
