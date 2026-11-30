// Caps the bitmaps a scene can make the browser decode. Excalidraw decodes every embedded picture
// at its own pixel size before any preview scale applies, so a few small, highly compressed files
// can allocate gigabytes. Sizes are read from each picture's header without decoding it; pictures
// that are too large, push the scene over budget, or can't be measured are held back.
import type { BinaryFileData, BinaryFiles } from "@excalidraw/excalidraw/types";

/** Largest width or height, in pixels, an embedded picture may decode to. */
export const MAX_IMAGE_EDGE = 4096;
/** Largest total decoded pixels of the pictures kept in one scene. */
export const MAX_DECODED_PIXELS = 4096 * 4096;

type Size = { width: number; height: number; pixels: number };

type SceneElement = { type?: unknown; fileId?: unknown; isDeleted?: unknown };

const SVG_NS = "http://www.w3.org/2000/svg";

/**
 * Splits `files` into pictures Excalidraw may decode and pictures it must not see.
 * `alreadyDecoded` are files the editor already holds; they count against the budget and are
 * never re-added by Excalidraw.
 */
export function limitImageFiles(
  elements: readonly SceneElement[] | null | undefined,
  files: BinaryFiles | readonly BinaryFileData[] | null | undefined,
  alreadyDecoded: BinaryFiles = {},
): { kept: BinaryFiles; withheld: BinaryFiles } {
  const kept: BinaryFiles = {};
  const withheld: BinaryFiles = {};

  // Excalidraw's editor files by each entry's `id`, not the key it was stored under.
  const byId = new Map<string, BinaryFileData>();
  const entries = Array.isArray(files) ? files : Object.values(files ?? {});
  for (const file of entries as unknown[]) {
    if (!file || typeof file !== "object") continue;
    const id = (file as { id?: unknown }).id;
    if (typeof id === "string" && !byId.has(id)) byId.set(id, file as BinaryFileData);
  }

  let used = 0;
  for (const file of Object.values(alreadyDecoded)) used += decodedImageSize(file?.dataURL)?.pixels ?? 0;

  const visible = new Set<string>();
  for (const element of elements ?? []) {
    if (element && element.type === "image" && !element.isDeleted && typeof element.fileId === "string") {
      visible.add(element.fileId);
    }
  }

  for (const [id, file] of byId) {
    if (Object.prototype.hasOwnProperty.call(alreadyDecoded, id)) {
      kept[id] = file;
      continue;
    }
    if (!visible.has(id)) {
      withheld[id] = file;
      continue;
    }
    const size = decodedImageSize(file.dataURL);
    if (
      !size ||
      size.width > MAX_IMAGE_EDGE ||
      size.height > MAX_IMAGE_EDGE ||
      used + size.pixels > MAX_DECODED_PIXELS
    ) {
      withheld[id] = file;
      continue;
    }
    used += size.pixels;
    kept[id] = file;
  }
  return { kept, withheld };
}

/** The size a browser would decode `dataURL` to, or null if it can't be measured safely. */
export function decodedImageSize(dataURL: unknown): Size | null {
  const parsed = parseDataURL(dataURL);
  if (!parsed) return null;
  const { mimeType, bytes } = parsed;
  if (mimeType === "image/svg+xml") return svgSize(bytes);
  const raster = rasterSize(bytes);
  if (!raster || !RASTER_MIME_TYPES[raster.format].includes(mimeType)) return null;
  const { width, height, pixels } = raster;
  if (!(width > 0 && height > 0 && pixels > 0)) return null;
  return { width, height, pixels };
}

// --- data: URLs, parsed the way the URL and fetch specs do ---

function parseDataURL(value: unknown): { mimeType: string; bytes: Uint8Array } | null {
  if (typeof value !== "string") return null;
  const url = value.replace(/^[\u0000-\u0020]+|[\u0000-\u0020]+$/g, "").replace(/[\t\n\r]/g, "");
  if (url.slice(0, 5).toLowerCase() !== "data:") return null;
  const hash = url.indexOf("#");
  const rest = url.slice(5, hash === -1 ? undefined : hash);
  const comma = rest.indexOf(",");
  if (comma === -1) return null;
  let meta = rest.slice(0, comma).trim();
  const body = percentDecode(rest.slice(comma + 1));
  const base64 = /;[\u0020]*base64$/i.test(meta);
  if (base64) meta = meta.slice(0, meta.lastIndexOf(";"));
  const mimeType = meta.split(";")[0].trim().toLowerCase();
  if (!base64) return { mimeType, bytes: body };
  let binary = "";
  for (let i = 0; i < body.length; i += 0x8000) binary += String.fromCharCode(...body.subarray(i, i + 0x8000));
  try {
    binary = atob(binary.replace(/[\t\n\f\r ]/g, ""));
  } catch {
    return null;
  }
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return { mimeType, bytes };
}

function percentDecode(input: string): Uint8Array {
  const raw = new TextEncoder().encode(input);
  const out = new Uint8Array(raw.length);
  let n = 0;
  for (let i = 0; i < raw.length; i++) {
    const hi = hexValue(raw[i + 1]);
    const lo = hexValue(raw[i + 2]);
    if (raw[i] === 0x25 && hi >= 0 && lo >= 0) {
      out[n++] = hi * 16 + lo;
      i += 2;
    } else {
      out[n++] = raw[i];
    }
  }
  return out.subarray(0, n);
}

function hexValue(c: number | undefined): number {
  if (c === undefined) return -1;
  if (c >= 0x30 && c <= 0x39) return c - 0x30;
  if (c >= 0x41 && c <= 0x46) return c - 0x37;
  if (c >= 0x61 && c <= 0x66) return c - 0x57;
  return -1;
}

// --- Raster formats: browsers pick the decoder from the bytes, so sniff them ---

type RasterFormat = "png" | "jpeg" | "gif" | "webp" | "bmp" | "ico";

const RASTER_MIME_TYPES: Record<RasterFormat, string[]> = {
  png: ["image/png", "image/apng"],
  jpeg: ["image/jpeg", "image/jpg", "image/jfif", "image/pjpeg"],
  gif: ["image/gif"],
  webp: ["image/webp"],
  bmp: ["image/bmp", "image/x-bmp", "image/x-ms-bmp"],
  ico: ["image/x-icon", "image/vnd.microsoft.icon", "image/ico", "image/icon"],
};

const u16be = (b: Uint8Array, i: number) => (b[i] << 8) | b[i + 1];
const u16le = (b: Uint8Array, i: number) => b[i] | (b[i + 1] << 8);
const u24le = (b: Uint8Array, i: number) => b[i] | (b[i + 1] << 8) | (b[i + 2] << 16);
const u32be = (b: Uint8Array, i: number) => ((b[i] << 24) | (b[i + 1] << 16) | (b[i + 2] << 8) | b[i + 3]) >>> 0;
const u32le = (b: Uint8Array, i: number) => (b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24)) >>> 0;
const i32le = (b: Uint8Array, i: number) => b[i] | (b[i + 1] << 8) | (b[i + 2] << 16) | (b[i + 3] << 24);
const ascii = (b: Uint8Array, i: number, s: string) => {
  if (i + s.length > b.length) return false;
  for (let k = 0; k < s.length; k++) if (b[i + k] !== s.charCodeAt(k)) return false;
  return true;
};

function rasterSize(b: Uint8Array): (Size & { format: RasterFormat }) | null {
  const sized = (format: RasterFormat, s: { width: number; height: number; pixels?: number } | null) =>
    s ? { format, width: s.width, height: s.height, pixels: s.pixels ?? s.width * s.height } : null;
  if (ascii(b, 0, "\x89PNG\r\n\x1a\n")) return sized("png", pngSize(b));
  if (b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff) return sized("jpeg", jpegSize(b));
  if (ascii(b, 0, "GIF87a") || ascii(b, 0, "GIF89a")) return sized("gif", gifSize(b));
  if (ascii(b, 0, "RIFF") && ascii(b, 8, "WEBP")) return sized("webp", webpSize(b));
  if (ascii(b, 0, "BM")) return sized("bmp", bmpSize(b));
  if (b.length >= 6 && b[0] === 0 && b[1] === 0 && (b[2] === 1 || b[2] === 2) && b[3] === 0) {
    return sized("ico", icoSize(b));
  }
  return null;
}

function pngSize(b: Uint8Array) {
  if (b.length < 24 || !ascii(b, 12, "IHDR")) return null;
  return { width: u32be(b, 16), height: u32be(b, 20) };
}

function jpegSize(b: Uint8Array) {
  let i = 2;
  while (i + 1 < b.length) {
    if (b[i] !== 0xff) return null;
    const marker = b[i + 1];
    if (marker === 0xff) {
      i++;
      continue;
    }
    if (marker === 0x01 || (marker >= 0xd0 && marker <= 0xd8)) {
      i += 2;
      continue;
    }
    if (marker === 0xd9 || marker === 0xda || i + 4 > b.length) return null;
    const isFrame = marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc;
    if (isFrame) {
      if (i + 9 > b.length) return null;
      const height = u16be(b, i + 5);
      const width = u16be(b, i + 7);
      return height && width ? { width, height } : null;
    }
    i += 2 + u16be(b, i + 2);
  }
  return null;
}

/** Browsers grow the canvas to fit frames that overflow the logical screen, so take every frame. */
function gifSize(b: Uint8Array) {
  if (b.length < 13) return null;
  let width = u16le(b, 6);
  let height = u16le(b, 8);
  let i = 13 + (b[10] & 0x80 ? 3 << ((b[10] & 7) + 1) : 0);
  const skipSubBlocks = () => {
    while (i < b.length && b[i] !== 0) i += b[i] + 1;
    i++;
  };
  while (i < b.length) {
    const block = b[i];
    if (block === 0x2c) {
      if (i + 10 > b.length) break;
      width = Math.max(width, u16le(b, i + 1) + u16le(b, i + 5));
      height = Math.max(height, u16le(b, i + 3) + u16le(b, i + 7));
      const flags = b[i + 9];
      i += 10 + (flags & 0x80 ? 3 << ((flags & 7) + 1) : 0) + 1;
      skipSubBlocks();
    } else if (block === 0x21) {
      i += 2;
      skipSubBlocks();
    } else {
      break;
    }
  }
  return { width, height };
}

/** Largest extent of the canvas, every animation frame and every embedded bitstream. */
function webpSize(b: Uint8Array) {
  let width = 0;
  let height = 0;
  const grow = (w: number, h: number) => {
    width = Math.max(width, w);
    height = Math.max(height, h);
  };
  const walk = (start: number, end: number, depth: number) => {
    let i = start;
    while (i + 8 <= end) {
      const size = u32le(b, i + 4);
      const data = i + 8;
      const dataEnd = Math.min(end, data + size);
      if (ascii(b, i, "VP8 ") && data + 10 <= dataEnd) {
        grow(u16le(b, data + 6) & 0x3fff, u16le(b, data + 8) & 0x3fff);
      } else if (ascii(b, i, "VP8L") && data + 5 <= dataEnd) {
        const bits = u32le(b, data + 1);
        grow((bits & 0x3fff) + 1, ((bits >>> 14) & 0x3fff) + 1);
      } else if (ascii(b, i, "VP8X") && data + 10 <= dataEnd) {
        grow(u24le(b, data + 4) + 1, u24le(b, data + 7) + 1);
      } else if (ascii(b, i, "ANMF") && data + 16 <= dataEnd && depth === 0) {
        grow(u24le(b, data) * 2 + u24le(b, data + 6) + 1, u24le(b, data + 3) * 2 + u24le(b, data + 9) + 1);
        walk(data + 16, dataEnd, depth + 1);
      }
      i = data + size + (size & 1);
    }
  };
  walk(12, b.length, 0);
  return width && height ? { width, height } : null;
}

function bmpSize(b: Uint8Array) {
  if (b.length < 26) return null;
  return dibSize(b, 14);
}

function dibSize(b: Uint8Array, at: number) {
  const headerSize = u32le(b, at);
  if (headerSize === 12) {
    if (at + 8 > b.length) return null;
    return { width: u16le(b, at + 4), height: u16le(b, at + 6) };
  }
  if (headerSize < 16 || at + 12 > b.length) return null;
  const width = i32le(b, at + 4);
  const height = Math.abs(i32le(b, at + 8));
  return width > 0 && height > 0 ? { width, height } : null;
}

/** Every entry may be decoded, so the pixels of all of them count. */
function icoSize(b: Uint8Array) {
  const count = u16le(b, 4);
  if (!count || 6 + count * 16 > b.length) return null;
  let width = 0;
  let height = 0;
  let pixels = 0;
  for (let k = 0; k < count; k++) {
    const entry = 6 + k * 16;
    let w = b[entry] || 256;
    let h = b[entry + 1] || 256;
    const offset = u32le(b, entry + 12);
    if (offset < b.length) {
      const inner = b.subarray(offset);
      const embedded = ascii(inner, 0, "\x89PNG\r\n\x1a\n") ? pngSize(inner) : dibSize(inner, 0);
      if (embedded) {
        w = Math.max(w, embedded.width);
        h = Math.max(h, embedded.height);
      }
    }
    width = Math.max(width, w);
    height = Math.max(height, h);
    pixels += w * h;
  }
  return { width, height, pixels };
}

// --- SVG: only self-contained drawings, so the declared size is all that gets rasterised ---

const FORBIDDEN_SVG_ELEMENTS = new Set([
  "image", "feimage", "foreignobject", "style", "script", "iframe", "object", "embed", "video",
  "audio", "canvas", "picture", "img", "link", "animate", "set", "animatemotion",
  "animatetransform", "animatecolor", "discard",
]);

const ALLOWED_CSS_FUNCTIONS = new Set([
  "", "url", "translate", "translatex", "translatey", "rotate", "scale", "scalex", "scaley",
  "skewx", "skewy", "matrix", "rgb", "rgba", "hsl", "hsla", "calc",
]);

function svgSize(bytes: Uint8Array): Size | null {
  let text: string;
  try {
    text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    return null;
  }
  const doc = new DOMParser().parseFromString(text, "image/svg+xml");
  const root = doc.documentElement;
  if (!root || doc.getElementsByTagName("parsererror").length || root.localName !== "svg") return null;

  const walker = doc.createTreeWalker(doc, NodeFilter.SHOW_ALL);
  for (let node: Node | null = walker.currentNode; node; node = walker.nextNode()) {
    if (node.nodeType === Node.PROCESSING_INSTRUCTION_NODE) return null;
    if (node.nodeType !== Node.ELEMENT_NODE) continue;
    const el = node as Element;
    if (el.namespaceURI !== SVG_NS && el.namespaceURI !== null) return null;
    if (FORBIDDEN_SVG_ELEMENTS.has(el.localName.toLowerCase())) return null;
    for (const attr of Array.from(el.attributes)) {
      const name = attr.localName.toLowerCase();
      const value = attr.value;
      if (name === "base") return null;
      if (name === "href" && !value.trim().startsWith("#")) return null;
      if (value.includes("\\")) return null;
      for (const match of value.matchAll(/([^\s(),;:'"/*]*)\s*\(\s*(['"]?)\s*(.?)/g)) {
        const fn = match[1].toLowerCase();
        if (!ALLOWED_CSS_FUNCTIONS.has(fn)) return null;
        if (fn === "url" && match[3] !== "#") return null;
      }
    }
  }

  // Mirrors the defaults Excalidraw's normalizeSVG fills in.
  const viewBox = (root.getAttribute("viewBox") ?? "").trim().split(/[\s,]+/).map(Number);
  const fallback = (attr: string, index: number) => {
    const v = root.getAttribute(attr);
    if (v && !v.includes("%") && v.trim() !== "auto") return svgLength(v);
    if (viewBox.length === 4 && Number.isFinite(viewBox[index])) return Math.abs(viewBox[index]);
    return 300;
  };
  const width = Math.ceil(fallback("width", 2) ?? NaN);
  const height = Math.ceil(fallback("height", 3) ?? NaN);
  if (!(width > 0 && height > 0 && Number.isFinite(width) && Number.isFinite(height))) return null;
  return { width, height, pixels: width * height };
}

const SVG_UNITS: Record<string, number> = { "": 1, px: 1, in: 96, cm: 96 / 2.54, mm: 96 / 25.4, q: 96 / 101.6, pt: 4 / 3, pc: 16 };

function svgLength(value: string): number | null {
  const match = value.trim().toLowerCase().match(/^([+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?)([a-z]*)$/);
  if (!match || !(match[2] in SVG_UNITS)) return null;
  return Math.abs(Number(match[1]) * SVG_UNITS[match[2]]);
}
