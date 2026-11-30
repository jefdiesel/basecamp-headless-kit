// The kit's config file for the Node drivers: same rules as _env.sh (environment wins over the file).
import { readFileSync, existsSync } from "node:fs";
import { join } from "node:path";
const home = process.env.HOME || "";
const cfg = process.env.BASECAMP_HEADLESS_CONFIG
  || join(process.env.XDG_CONFIG_HOME || join(home, ".config"), "basecamp-headless-kit", "env");
if (existsSync(cfg)) {
  for (const line of readFileSync(cfg, "utf8").split("\n")) {
    if (!line || line.startsWith("#") || !line.includes("=")) continue;
    const k = line.slice(0, line.indexOf("=")), v = line.slice(line.indexOf("=") + 1);
    if (/^[A-Za-z0-9_]+$/.test(k) && process.env[k] === undefined) process.env[k] = v;
  }
}
process.env.HEADLESS_ROOT ||= join(process.env.TMPDIR || "/tmp", "basecamp-headless");
export const FRAMEWORK = process.env.LOGOS_INSPECTOR_FRAMEWORK
  || join(process.env.HEADLESS_ROOT, "result-mcp", "test-framework", "framework.mjs");
