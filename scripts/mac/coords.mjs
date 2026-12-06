// coords.mjs <selector> — macOS coordinate helper for demo.sh's centre().
// On Wayland, item.mapToGlobal(w/2, h/2) returns window coordinates. On macOS it returns screen
// coordinates in points while screenshots are in pixels (Retina: 2x).
// Prints "<x> <y>" in window-pixel coordinates: (globalPt - windowOriginPt) * (shotPxW / windowPtW).
import { FRAMEWORK } from "../_env.mjs";
const { Inspector, App } = await import(FRAMEWORK);

const sel = process.argv[2];
if (!sel) {
  console.error("usage: node coords.mjs <selector>");
  process.exit(2);
}

const insp = new Inspector();
const app = new App(insp);

const evalOn = async (id, expression) => {
  const r = await insp.send("evaluate", id ? { objectId: id, expression } : { expression });
  if (r.error) throw new Error(r.error);
  return r.result !== undefined ? r.result : r;
};

// Same selector rules as scripts/ui.mjs: name%text, name@N, or plain objectName.
const firstVisible = async (s) => {
  const pc = s.indexOf("%");
  if (pc > 0) {
    const nm = s.slice(0, pc), want = s.slice(pc + 1);
    for (const m of (await app.findByProperty("objectName", nm)).matches || []) {
      try {
        if ((await evalOn(m.id, "visible")) === true && (await evalOn(m.id, "String(text)")) === want) return m.id;
      } catch { /* not an Item */ }
    }
    throw new Error(`no visible ${nm} with text ${want}`);
  }
  const at = s.lastIndexOf("@");
  const name = at > 0 ? s.slice(0, at) : s;
  let skip = at > 0 ? +s.slice(at + 1) : 0;
  const ms = (await app.findByProperty("objectName", name)).matches || [];
  for (const m of ms) {
    try {
      if ((await evalOn(m.id, "visible")) === true) { if (skip === 0) return m.id; skip--; }
    } catch { /* not an Item */ }
  }
  if (at > 0) throw new Error(`no visible match ${s}`);
  if (ms.length) return ms[0].id;
  throw new Error(`no object named ${name}`);
};

// getProperties returns either an object map (as in ui.mjs) or a [{name, value}] array (as in framework.mjs).
const propMap = (res) => {
  const p = (res && res.properties) || res || {};
  if (Array.isArray(p)) {
    const out = {};
    for (const entry of p) out[entry.name] = entry.value;
    return out;
  }
  return p;
};

try {
  const id = await firstVisible(sel);
  const raw = await evalOn(
    id,
    `(function(){
      var p = this.mapToGlobal(this.width / 2, this.height / 2);
      var w = (typeof Window !== "undefined" && Window.window) ? Window.window : null;
      return JSON.stringify({
        gx: p.x, gy: p.y,
        wx: w ? w.x : null, wy: w ? w.y : null,
        ww: w ? w.width : null
      });
    }).call(this)`
  );
  const info = typeof raw === "string" ? JSON.parse(raw) : raw;
  if (typeof info.gx !== "number" || typeof info.gy !== "number") {
    throw new Error(`mapToGlobal did not return numeric coordinates for ${sel}`);
  }

  // Prefer Basecamp's top-level QMainWindow ("logosMainWindow", from app/window.cpp) for the
  // window origin and width in points; fall back to QML Window.window if it isn't exposed.
  let winX = null, winY = null, winW = null;
  try {
    const mw = await app.findByProperty("objectName", "logosMainWindow");
    if (mw.matches && mw.matches.length) {
      const q = propMap(await app.getProperties(mw.matches[0].id));
      if (typeof q.x === "number" && typeof q.y === "number" && typeof q.width === "number" && q.width > 0) {
        winX = q.x; winY = q.y; winW = q.width;
      } else if (q.geometry && typeof q.geometry.x === "number" && q.geometry.width > 0) {
        winX = q.geometry.x; winY = q.geometry.y; winW = q.geometry.width;
      }
    }
  } catch { /* fall back to QML Window.window */ }

  if (winX === null || winY === null) {
    if (typeof info.wx === "number" && typeof info.wy === "number") {
      winX = info.wx; winY = info.wy; winW = info.ww;
    } else {
      throw new Error("could not determine window origin from logosMainWindow or Window.window");
    }
  }

  const shot = await app.screenshot();
  let shotW = shot.width || (shot.result && shot.result.width) || 0;
  if (!shotW) {
    const img = shot.image || (shot.result && shot.result.image);
    if (img) {
      const buf = Buffer.from(img, "base64");
      if (buf.length >= 24) shotW = buf.readUInt32BE(16); // PNG IHDR width
    }
  }
  const scale = winW > 0 && shotW > 0 ? shotW / winW : 1;
  const x = Math.round((info.gx - winX) * scale * 10) / 10;
  const y = Math.round((info.gy - winY) * scale * 10) / 10;
  console.log(`${x} ${y}`);
} catch (e) {
  console.error("ERR", e.message);
  process.exitCode = 1;
}
insp.disconnect();
