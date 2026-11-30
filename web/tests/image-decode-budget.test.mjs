/**
 * Spec for uncapped bitmap decoding of pictures embedded in an .excalidraw file.
 *
 * Quick Look (thumbnail and preview) and the editor all hand the file's `files`
 * table to Excalidraw 0.18.1. exportToCanvas / the editor image cache set an
 * HTMLImageElement's src to those bytes and decode them at their own pixel size.
 * The preview scale is applied later, when the bitmap is drawn.
 *
 * These tests fail while that decode is uncapped. They pass once a picture is
 * dropped before decode when either edge exceeds MAX_IMAGE_EDGE, or when
 * accepting it would push the scene over MAX_DECODED_PIXELS. Other elements,
 * including pictures inside the budget, must still render.
 *
 * A tighter budget also passes. Checking a dimension and then still assigning
 * the original bytes to an image (or decoding them through createImageBitmap)
 * does not.
 *
 * ThumbnailProvider and PreviewProvider both read the file as text and call
 * window.macdrawRender with that JSON. Those two extensions are covered by the
 * macdrawRender cases. SVG export is not covered: exportToSvg writes the data
 * URL into the markup and does not decode a bitmap.
 *
 * Run:
 *   cd web && npm ci && node tests/image-decode-budget.test.mjs
 */

import { spawn } from "node:child_process";
import { once } from "node:events";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { deflateSync, crc32 } from "node:zlib";

const webRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

/** Largest width or height, in pixels, an embedded picture may decode to. */
const MAX_IMAGE_EDGE = 4096;
/** Largest total decoded pixels of the pictures kept in one scene. */
const MAX_DECODED_PIXELS = 4096 * 4096;

const RECT = [255, 0, 255];
const SAFE = [0, 255, 0];
const BOMB_BLUE = [0, 0, 255];
const BOMB_RED = [255, 0, 0];
const BULK_A = [0, 255, 255];
const BULK_B = [255, 255, 0];

const HOOK = `
(() => {
  const decoded = [];
  const desc = Object.getOwnPropertyDescriptor(HTMLImageElement.prototype, "src");
  Object.defineProperty(HTMLImageElement.prototype, "src", {
    configurable: true,
    enumerable: desc.enumerable,
    get() { return desc.get.call(this); },
    set(value) {
      const url = String(value);
      this.addEventListener("load", () => {
        decoded.push({
          width: this.naturalWidth,
          height: this.naturalHeight,
          src: url,
        });
      }, { once: true });
      desc.set.call(this, value);
    },
  });
  const nativeCreateImageBitmap = window.createImageBitmap?.bind(window);
  if (nativeCreateImageBitmap) {
    window.createImageBitmap = async function (source, ...args) {
      const bitmap = await nativeCreateImageBitmap(source, ...args);
      let src = "";
      if (typeof source === "string") src = source;
      else if (source && typeof source.src === "string") src = source.src;
      decoded.push({ width: bitmap.width, height: bitmap.height, src });
      return bitmap;
    };
  }
  window.__decodedImages = decoded;
})();
`;

function chunk(type, data) {
  const length = Buffer.alloc(4);
  length.writeUInt32BE(data.length, 0);
  const name = Buffer.from(type);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(Buffer.concat([name, data])) >>> 0, 0);
  return Buffer.concat([length, name, data, crc]);
}

/** Solid RGB PNG. The file stays small; the IHDR dimensions are the decoded size. */
function solidPng(width, height, [r, g, b]) {
  const row = Buffer.alloc(1 + width * 3);
  for (let x = 0; x < width; x++) {
    row[1 + x * 3] = r;
    row[2 + x * 3] = g;
    row[3 + x * 3] = b;
  }
  const raw = Buffer.alloc(row.length * height);
  for (let y = 0; y < height; y++) row.copy(raw, y * row.length);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = 2;
  const png = Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk("IHDR", ihdr),
    chunk("IDAT", deflateSync(raw, { level: 1 })),
    chunk("IEND", Buffer.alloc(0)),
  ]);
  return `data:image/png;base64,${png.toString("base64")}`;
}

function pngSize(dataUrl) {
  const bytes = Buffer.from(dataUrl.slice(dataUrl.indexOf(",") + 1), "base64");
  return { width: bytes.readUInt32BE(16), height: bytes.readUInt32BE(20) };
}

function element(id, type, extra) {
  return {
    id,
    type,
    x: 0,
    y: 0,
    width: 120,
    height: 120,
    angle: 0,
    strokeColor: "#000000",
    backgroundColor: "transparent",
    fillStyle: "solid",
    strokeWidth: 1,
    strokeStyle: "solid",
    roughness: 0,
    opacity: 100,
    groupIds: [],
    frameId: null,
    roundness: null,
    seed: 1,
    version: 1,
    versionNonce: 1,
    isDeleted: false,
    boundElements: null,
    updated: 1,
    link: null,
    locked: false,
    index: null,
    ...extra,
  };
}

function file(id, dataURL, mimeType = "image/png") {
  return { id, mimeType, dataURL, created: 1 };
}

/** Uncompressed 24-bit BMP, so the budget check cannot special-case PNG. */
function solidBmp(width, height, [r, g, b]) {
  const rowStride = Math.ceil((width * 3) / 4) * 4;
  const pixels = Buffer.alloc(rowStride * height);
  for (let y = 0; y < height; y++) {
    const row = (height - 1 - y) * rowStride;
    for (let x = 0; x < width; x++) {
      const offset = row + x * 3;
      pixels[offset] = b;
      pixels[offset + 1] = g;
      pixels[offset + 2] = r;
    }
  }
  const header = Buffer.alloc(54);
  header.write("BM", 0, "ascii");
  header.writeUInt32LE(54 + pixels.length, 2);
  header.writeUInt32LE(54, 10);
  header.writeUInt32LE(40, 14);
  header.writeInt32LE(width, 18);
  header.writeInt32LE(height, 22);
  header.writeUInt16LE(1, 26);
  header.writeUInt16LE(24, 28);
  return `data:image/bmp;base64,${Buffer.concat([header, pixels]).toString("base64")}`;
}

function scene(parts) {
  const elements = [
    element("rect-marker", "rectangle", {
      x: 0,
      y: 0,
      backgroundColor: "#ff00ff",
      strokeColor: "#ff00ff",
    }),
  ];
  const files = {};
  let x = 160;
  for (const part of parts) {
    const id = part.id;
    elements.push(
      element(id, "image", {
        x,
        y: 0,
        fileId: id,
        status: "saved",
        scale: [1, 1],
        crop: part.crop ?? null,
      }),
    );
    files[id] = file(id, part.dataURL, part.mimeType);
    x += 160;
  }
  return {
    type: "excalidraw",
    version: 2,
    source: "macdraw-image-budget-test",
    elements,
    appState: { viewBackgroundColor: "#ffffff", gridSize: null },
    files,
  };
}

function account(decoded, dataUrls) {
  const wanted = new Set(dataUrls);
  const bySrc = new Map();
  for (const item of decoded) {
    if (!wanted.has(item.src) || !item.width || !item.height) continue;
    const pixels = item.width * item.height;
    const prev = bySrc.get(item.src);
    if (!prev || pixels > prev.pixels) {
      bySrc.set(item.src, { width: item.width, height: item.height, pixels });
    }
  }
  let total = 0;
  let maxEdge = 0;
  for (const item of bySrc.values()) {
    total += item.pixels;
    maxEdge = Math.max(maxEdge, item.width, item.height);
  }
  return { bySrc, total, maxEdge };
}

const PAGE = `
window.__sample = async (dataUrl) => {
  const mark = window.__decodedImages.length;
  const img = new Image();
  await new Promise((resolve, reject) => {
    img.onload = () => resolve();
    img.onerror = () => reject(new Error("output png failed to decode"));
    img.src = dataUrl.startsWith("data:") ? dataUrl : "data:image/png;base64," + dataUrl;
  });
  const canvas = document.createElement("canvas");
  canvas.width = img.naturalWidth;
  canvas.height = img.naturalHeight;
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  ctx.drawImage(img, 0, 0);
  const { data } = ctx.getImageData(0, 0, canvas.width, canvas.height);
  window.__decodedImages.splice(mark);
  const counts = { magenta: 0, green: 0, blue: 0, red: 0, cyan: 0, yellow: 0 };
  for (let i = 0; i < data.length; i += 4) {
    const r = data[i], g = data[i + 1], b = data[i + 2], a = data[i + 3];
    if (a < 200) continue;
    if (r > 200 && b > 200 && g < 40) counts.magenta++;
    else if (g > 200 && r < 40 && b < 40) counts.green++;
    else if (b > 200 && r < 40 && g < 40) counts.blue++;
    else if (r > 200 && g < 40 && b < 40) counts.red++;
    else if (g > 200 && b > 200 && r < 40) counts.cyan++;
    else if (r > 200 && g > 200 && b < 40) counts.yellow++;
  }
  return { width: canvas.width, height: canvas.height, counts };
};

window.__render = async (json, maxSize) => {
  const mark = window.__decodedImages.length;
  const png = await window.macdrawRender(json, maxSize);
  return { png, decoded: window.__decodedImages.slice(mark) };
};

window.__load = async (json, safeSrc) => {
  const mark = window.__decodedImages.length;
  window.macdraw.load(json, null);
  const deadline = Date.now() + 20000;
  let stable = 0;
  let last = -1;
  while (Date.now() < deadline) {
    const decoded = window.__decodedImages.slice(mark);
    const ready = decoded.some((item) => item.src === safeSrc && item.width > 0);
    const serialized = window.macdraw.serialize ? window.macdraw.serialize() : "";
    if (ready && serialized.includes("rect-marker")) {
      if (window.__decodedImages.length === last) stable++;
      else stable = 0;
      if (stable >= 4) return decoded;
    } else {
      stable = 0;
    }
    last = window.__decodedImages.length;
    await new Promise((resolve) => setTimeout(resolve, 50));
  }
  return { timeout: true, decoded: window.__decodedImages.slice(mark) };
};

window.__export = async () => {
  const mark = window.__decodedImages.length;
  const png = await window.macdraw.exportImage({
    format: "png",
    scale: 1,
    background: true,
    embedScene: false,
    selectionOnly: false,
    darkMode: false,
  });
  return { png, decoded: window.__decodedImages.slice(mark) };
};
`;

function assertBudget(label, decoded, drawing, colors) {
  const urls = Object.values(drawing.files).map((item) => item.dataURL);
  const usage = account(decoded, urls);
  const problems = [];
  if (usage.maxEdge > MAX_IMAGE_EDGE) {
    const oversized = [...usage.bySrc.entries()].filter(
      ([, item]) => item.width > MAX_IMAGE_EDGE || item.height > MAX_IMAGE_EDGE,
    );
    problems.push(
      `decoded ${oversized
        .map(([, item]) => `${item.width}x${item.height}`)
        .join(", ")} which is over the ${MAX_IMAGE_EDGE}px edge budget`,
    );
  }
  if (usage.total > MAX_DECODED_PIXELS) {
    problems.push(
      `decoded ${usage.total} pixels across embedded pictures, over the ${MAX_DECODED_PIXELS} pixel budget`,
    );
  }
  const safe = drawing.files.safe.dataURL;
  if (!usage.bySrc.has(safe)) {
    problems.push("dropped the in-budget picture as well (no decode of the small PNG)");
  }
  if (!colors || colors.counts.magenta < 20) {
    problems.push("the rest of the drawing was not rendered (magenta rectangle missing)");
  }
  if (!colors || colors.counts.green < 20) {
    problems.push("the in-budget picture was not painted");
  }
  for (const [name, count] of Object.entries(colors?.forbidden ?? {})) {
    if ((colors.counts[name] ?? 0) > 0) {
        problems.push(`painted the rejected picture (${colors.counts[name]} ${name} pixels in the output)`);
    }
  }
  if (problems.length) {
    const detail = decoded
      .filter((item) => urls.includes(item.src))
      .map((item) => `${item.width}x${item.height}`)
      .join(", ");
    const output = colors?.width ? ` Output preview ${colors.width}x${colors.height}.` : "";
    throw new Error(`${label}: ${problems.join("; ")}.${output} Embedded decodes: [${detail || "none"}]`);
  }
}

class Cdp {
  constructor(ws) {
    this.ws = ws;
    this.next = 0;
    this.pending = new Map();
    this.listeners = new Map();
    ws.addEventListener("message", (event) => {
      const message = JSON.parse(event.data);
      if (message.id && this.pending.has(message.id)) {
        const { resolve, reject } = this.pending.get(message.id);
        this.pending.delete(message.id);
        if (message.error) reject(new Error(JSON.stringify(message.error)));
        else resolve(message.result);
      } else if (message.method) {
        for (const listener of this.listeners.get(message.method) ?? []) listener(message.params);
      }
    });
  }

  send(method, params = {}) {
    const id = ++this.next;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }

  on(method, listener) {
    const list = this.listeners.get(method) ?? [];
    list.push(listener);
    this.listeners.set(method, list);
  }
}

function spawnLogged(command, args, options) {
  const child = spawn(command, args, { ...options, stdio: ["ignore", "pipe", "pipe"] });
  let log = "";
  const collect = (chunk) => {
    log += chunk.toString();
    if (log.length > 200_000) log = log.slice(-100_000);
  };
  child.stdout.on("data", collect);
  child.stderr.on("data", collect);
  child.log = () => log;
  return child;
}

async function waitForHttp(url, child) {
  const deadline = Date.now() + 30_000;
  while (Date.now() < deadline) {
    if (child.exitCode != null) {
      throw new Error(`server exited ${child.exitCode}\n${child.log()}`);
    }
    try {
      const response = await fetch(url);
      if (response.ok) return;
    } catch {
      // not up yet
    }
    await new Promise((resolve) => setTimeout(resolve, 200));
  }
  throw new Error(`timed out waiting for ${url}\n${child.log()}`);
}

function chromePath() {
  return process.env.CHROME_PATH || "/usr/bin/google-chrome";
}

async function launchChrome() {
  const profile = mkdtempSync(path.join(tmpdir(), "macdraw-chrome-"));
  const child = spawnLogged(chromePath(), [
    "--headless=new",
    "--no-sandbox",
    "--disable-dev-shm-usage",
    "--disable-gpu",
    "--remote-debugging-port=0",
    `--user-data-dir=${profile}`,
    "about:blank",
  ]);
  const deadline = Date.now() + 20_000;
  let port = null;
  while (Date.now() < deadline) {
    const match = child.log().match(/DevTools listening on ws:\/\/127\.0\.0\.1:(\d+)\//);
    if (match) {
      port = match[1];
      break;
    }
    if (child.exitCode != null) break;
    await new Promise((resolve) => setTimeout(resolve, 50));
  }
  if (!port) throw new Error(`Chrome did not open a debugging port\n${child.log()}`);
  return {
    port,
    async close() {
      child.kill("SIGKILL");
      await once(child, "exit").catch(() => {});
      for (let attempt = 0; attempt < 5; attempt++) {
        try {
          rmSync(profile, { recursive: true, force: true });
          return;
        } catch {
          await new Promise((resolve) => setTimeout(resolve, 100));
        }
      }
    },
  };
}

async function connectPage(port, url) {
  const created = await fetch(`http://127.0.0.1:${port}/json/new?${encodeURIComponent(url)}`, {
    method: "PUT",
  });
  if (!created.ok) {
    throw new Error(`opening a tab failed: ${created.status} ${await created.text()}`);
  }
  const target = await created.json();
  if (!target.webSocketDebuggerUrl) {
    throw new Error(`tab has no debugger url: ${JSON.stringify(target)}`);
  }
  const ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    ws.addEventListener("open", resolve, { once: true });
    ws.addEventListener("error", () => reject(new Error("devtools socket failed")), { once: true });
  });
  const cdp = new Cdp(ws);
  await cdp.send("Page.enable");
  await cdp.send("Runtime.enable");
  await cdp.send("Page.addScriptToEvaluateOnNewDocument", { source: HOOK });
  const loaded = new Promise((resolve) => cdp.on("Page.loadEventFired", resolve));
  const separator = url.includes("?") ? "&" : "?";
  await cdp.send("Page.navigate", { url: `${url}${separator}budgetTest=1` });
  await loaded;
  return {
    cdp,
    async evaluate(expression) {
      const result = await cdp.send("Runtime.evaluate", {
        expression,
        awaitPromise: true,
        returnByValue: true,
      });
      if (result.exceptionDetails) {
        const text = result.exceptionDetails.exception?.description
          || result.exceptionDetails.text
          || JSON.stringify(result.exceptionDetails);
        throw new Error(text);
      }
      return result.result?.value;
    },
    close() {
      ws.close();
    },
  };
}

async function installHelpers(page) {
  await page.evaluate(PAGE);
}

const failures = [];

function report(name, fn) {
  return fn()
    .then(() => {
      console.log(`PASS ${name}`);
    })
    .catch((error) => {
      failures.push(name);
      console.log(`FAIL ${name}`);
      console.log(String(error?.stack || error));
    });
}

async function main() {
  const build = spawnLogged("npx", ["vite", "build"], { cwd: webRoot });
  const buildExit = await once(build, "exit");
  if (buildExit[0] !== 0) throw new Error(`vite build failed\n${build.log()}`);

  const preview = spawnLogged("npx", ["vite", "preview", "--host", "127.0.0.1", "--port", "4173", "--strictPort"], {
    cwd: webRoot,
  });
  let chrome;
  try {
    chrome = await launchChrome();
    await waitForHttp("http://127.0.0.1:4173/render.html", preview);

    const safe = solidPng(16, 16, SAFE);
    const wide = solidPng(MAX_IMAGE_EDGE + 1, 4, BOMB_BLUE);
    const wideBmp = solidBmp(MAX_IMAGE_EDGE + 1, 2, BOMB_BLUE);
    const tall = solidPng(4, MAX_IMAGE_EDGE + 1, BOMB_RED);
    const bulkEdge = 2900;
    const bulkA = solidPng(bulkEdge, bulkEdge, BULK_A);
    const bulkB = solidPng(bulkEdge, bulkEdge, BULK_B);
    if (pngSize(wide).width !== MAX_IMAGE_EDGE + 1) throw new Error("fixture IHDR width mismatch");
    if (pngSize(tall).height !== MAX_IMAGE_EDGE + 1) throw new Error("fixture IHDR height mismatch");
    const oneBulk = bulkEdge * bulkEdge;
    const twoBulk = oneBulk * 2;
    if (oneBulk > MAX_DECODED_PIXELS || twoBulk <= MAX_DECODED_PIXELS) {
      throw new Error(`fixture pixel counts ${oneBulk} / ${twoBulk} do not straddle the budget`);
    }
    console.log(
      `fixtures: wide png ${pngSize(wide).width}x${pngSize(wide).height} ` +
        `(${wide.length} chars) decoded ${pngSize(wide).width * pngSize(wide).height} pixels; ` +
        `two ${bulkEdge}px pictures are ${twoBulk} pixels`,
    );

    const wideScene = scene([
      { id: "safe", dataURL: safe },
      { id: "wide", dataURL: wide },
    ]);
    const tallScene = scene([
      { id: "safe", dataURL: safe },
      { id: "tall", dataURL: tall },
    ]);
    const bmpScene = scene([
      { id: "safe", dataURL: safe },
      { id: "wide-bmp", dataURL: wideBmp, mimeType: "image/bmp" },
    ]);
    const cropScene = scene([
      { id: "safe", dataURL: safe },
      {
        id: "cropped",
        dataURL: wide,
        crop: {
          x: 0,
          y: 0,
          width: 1,
          height: 1,
          naturalWidth: MAX_IMAGE_EDGE + 1,
          naturalHeight: 4,
        },
      },
    ]);
    const bulkScene = scene([
      { id: "safe", dataURL: safe },
      { id: "bulk-a", dataURL: bulkA },
      { id: "bulk-b", dataURL: bulkB },
    ]);

    const renderPage = await connectPage(chrome.port, "http://127.0.0.1:4173/render.html");
    await installHelpers(renderPage);
    await renderPage.evaluate(`
      (async () => {
        const deadline = Date.now() + 20000;
        while (!window.macdrawRender) {
          if (Date.now() > deadline) throw new Error("macdrawRender was not installed");
          await new Promise((resolve) => setTimeout(resolve, 20));
        }
      })()
    `);

    async function renderCase(name, drawing, maxSize, forbidden) {
      await report(name, async () => {
        const json = JSON.stringify(drawing);
        const result = await renderPage.evaluate(
          `window.__render(${JSON.stringify(json)}, ${maxSize})`,
        );
        if (!result?.png) throw new Error(`${name}: renderer returned no PNG for a non-empty drawing`);
        const colors = await renderPage.evaluate(`window.__sample(${JSON.stringify(result.png)})`);
        if (Math.max(colors.width, colors.height) > maxSize) {
          throw new Error(`${name}: output longest side ${colors.width}x${colors.height} exceeds maxSize ${maxSize}`);
        }
        assertBudget(name, result.decoded, drawing, { ...colors, forbidden });
      });
    }

    // ThumbnailProvider passes the requested thumbnail size; PreviewProvider passes 2400.
    // Neither value may be applied as a decode cap after the fact.
    await renderCase("quickLook thumbnail rejects an image wider than the edge budget", wideScene, 64, {
      blue: "blue",
    });
    await renderCase("quickLook preview rejects an image wider than the edge budget", wideScene, 2400, {
      blue: "blue",
    });
    await renderCase("quickLook thumbnail rejects an image taller than the edge budget", tallScene, 64, {
      red: "red",
    });
    await renderCase("quickLook thumbnail rejects a BMP whose bitmap exceeds the edge budget", bmpScene, 64, {
      blue: "blue",
    });
    await renderCase(
      "quickLook thumbnail rejects a cropped image whose bitmap exceeds the edge budget",
      cropScene,
      64,
      { blue: "blue" },
    );
    await renderCase(
      "quickLook thumbnail rejects pictures whose decoded pixels exceed the scene budget",
      bulkScene,
      64,
      {},
    );

    const editor = await connectPage(chrome.port, "http://127.0.0.1:4173/");
    await installHelpers(editor);
    await editor.evaluate(`
      (async () => {
        const deadline = Date.now() + 30000;
        while (!window.macdraw?.load || !window.macdraw.exportImage) {
          if (Date.now() > deadline) throw new Error("editor bridge was not installed");
          await new Promise((resolve) => setTimeout(resolve, 20));
        }
      })()
    `);

    async function editorCase(name, drawing, forbidden) {
      await report(`${name} on editor load`, async () => {
        const json = JSON.stringify(drawing);
        const decoded = await editor.evaluate(
          `window.__load(${JSON.stringify(json)}, ${JSON.stringify(drawing.files.safe.dataURL)})`,
        );
        if (decoded?.timeout) {
          throw new Error(`${name}: editor load did not finish. Decodes: ${JSON.stringify(decoded.decoded)}`);
        }
        const exported = await editor.evaluate("window.__export()");
        const colors = await editor.evaluate(`window.__sample(${JSON.stringify(exported.png)})`);
        assertBudget(`${name} on editor load`, decoded, drawing, { counts: colors.counts, forbidden });
      });
      await report(`${name} on editor export`, async () => {
        const exported = await editor.evaluate("window.__export()");
        if (!exported?.png) throw new Error(`${name}: export returned no PNG`);
        const colors = await editor.evaluate(`window.__sample(${JSON.stringify(exported.png)})`);
        assertBudget(`${name} on editor export`, exported.decoded, drawing, { ...colors, forbidden });
      });
    }

    await editorCase("editor rejects an image wider than the edge budget", wideScene, { blue: "blue" });
    await editorCase("editor rejects an image taller than the edge budget", tallScene, { red: "red" });
    await editorCase("editor rejects a BMP whose bitmap exceeds the edge budget", bmpScene, { blue: "blue" });
    await editorCase("editor rejects a cropped image at its full pixel size", cropScene, { blue: "blue" });
    await editorCase("editor rejects pictures whose decoded pixels exceed the scene budget", bulkScene, {});

    renderPage.close();
    editor.close();
  } finally {
    preview.kill("SIGKILL");
    await chrome?.close().catch((error) => console.error("chrome cleanup:", error));
  }

  if (failures.length) {
    console.log(`\n${failures.length} test(s) failed`);
    process.exit(1);
  }
  console.log("\nall tests passed");
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
