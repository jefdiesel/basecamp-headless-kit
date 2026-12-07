// rec.mjs <base-path> — capture ~10 fps PNG frames via the QML inspector's screenshot() until
// <base>.stop appears. Writes <base>.t0 (wall-clock ns), <base>.times ("index time_ns"), and
// <base>.frames/000000.png ... Works even when the macOS window is covered.
import { appendFileSync, existsSync, mkdirSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";

import { FRAMEWORK } from "../_env.mjs";
const { Inspector, App } = await import(FRAMEWORK);

const base = process.argv[2];
if (!base) {
  console.error("usage: node rec.mjs <base-path>");
  process.exit(2);
}

const framesDir = `${base}.frames`;
const stopFile = `${base}.stop`;
const timesFile = `${base}.times`;
const t0File = `${base}.t0`;
mkdirSync(framesDir, { recursive: true });

// Anchor hrtime.bigint() to Unix wall clock once at start so frame timestamps match demo.sh's
// python3 time.time_ns() clock without ever jumping backwards.
const wallStartNs = BigInt(Date.now()) * 1000000n;
const monoStartNs = process.hrtime.bigint();
const nowNs = () => wallStartNs + (process.hrtime.bigint() - monoStartNs);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let stopping = false;
process.on("SIGTERM", () => { stopping = true; });
process.on("SIGINT", () => { stopping = true; });

const t0 = nowNs();
writeFileSync(`${t0File}.tmp`, `${t0}\n`);
renameSync(`${t0File}.tmp`, t0File);

const insp = new Inspector();
const app = new App(insp);
const FRAME_NS = 100000000n; // 100 ms → ~10 fps target

let i = 0;
while (!stopping && !existsSync(stopFile)) {
  const t = nowNs();
  try {
    const r = await app.screenshot();
    const img = r && (r.image || (r.result && r.result.image));
    if (img) {
      const name = String(i).padStart(6, "0") + ".png";
      writeFileSync(join(framesDir, name), Buffer.from(img, "base64"));
      appendFileSync(timesFile, `${i} ${t}\n`);
      i++;
    }
  } catch {
    // App may be restarting (e.g. a demo.sh `run` step); drop socket and keep polling until stop.
    try { insp.disconnect(); } catch {}
  }
  const elapsedNs = nowNs() - t;
  const waitMs = Number((FRAME_NS - elapsedNs) / 1000000n);
  if (waitMs > 0) await sleep(waitMs);
}
insp.disconnect();
