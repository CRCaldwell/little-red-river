// Shared helpers: feed loading with an offline copy, Central-time dates, formatting, HTML escaping.
import { icon } from './icons.js';
import './check.js';
export const FEED = new URL('../data/', document.baseURI).href;   // same origin as the app: /data/
export const TZ = 'America/Chicago';

export const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
/** Only http(s) links leave the app; anything else (javascript:, data:) is dropped. */
export const safeUrl = (u) => {
  if (!u) return '';
  const s = String(u).startsWith('//') ? 'https:' + u : String(u);
  return /^https?:\/\//i.test(s) ? s : '';
};
export const link = (url, text, cls = '') => {
  const u = safeUrl(url);
  return u ? `<a href="${esc(u)}" target="_blank" rel="noopener" class="${cls}">${esc(text)}</a>` : esc(text);
};
export const tel = (n) => n ? `<a href="tel:${esc(String(n).replace(/[^0-9+]/g, ''))}">${esc(n)}</a>` : '';

// ---------- feed ----------
const mem = new Map();
/** Fetch a feed file. Network first (the CDN caches for 2 minutes); the service worker keeps the last good copy
 *  for offline use. Results are memoised for `maxAge` seconds so tab switches don't refetch. */
export async function feed(path, maxAge = 240) {
  const first = mem.get(path);
  if (first && Date.now() - first.at < maxAge * 1000) return first.data;
  try {
    // Longer than sw.js waits, so its saved copy arrives first. With nothing to fall back on, a slow answer is worth more time.
    const r = await fetch(FEED + path, { cache: 'no-cache', signal: globalThis.AbortSignal?.timeout?.(first ? 12e3 : 30e3) });
    if (!r.ok) throw new Error(`${path}: HTTP ${r.status}`);
    const data = await r.json();
    if (!globalThis.feedCheck.ours(path, data)) throw new Error(`${path}: not the file asked for`);
    const whole = globalThis.feedCheck.whole(path, data);
    // Another request may have finished while this one waited, so the copy to compare with is looked up now. From here to
    // `set` nothing else can run.
    const hit = mem.get(path);
    if (hit && ((hit.whole && !whole) || !globalThis.feedCheck.notOlder(data, hit.data, Date.now()))) return hit.data; // a damaged file never replaces a good one, nor an older file a newer one
    mem.set(path, { at: Date.now(), data, whole });
    return data;
  } catch (e) {
    const hit = mem.get(path);
    if (hit) return hit.data;
    throw e;
  }
}
export const tryFeed = (path, maxAge) => feed(path, maxAge).catch(() => null);
/** Makes the next request ask the network again. The last good answer stays for when that fails. */
export const clearFeedMemo = () => mem.forEach((hit) => { hit.at = 0; });

// ---------- dates (always Central, where the rivers are) ----------
const partsFmt = new Intl.DateTimeFormat('en-US', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23', weekday: 'short' });
export function central(d = new Date()) {
  const p = Object.fromEntries(partsFmt.formatToParts(d).map((x) => [x.type, x.value]));
  return { date: `${p.year}-${p.month}-${p.day}`, hour: Number(p.hour), weekday: p.weekday };
}
export const todayStr = () => central().date;
export function addDays(dateStr, n) {
  const [y, m, d] = dateStr.split('-').map(Number);
  const t = new Date(Date.UTC(y, m - 1, d + n, 12));
  return t.toISOString().slice(0, 10);
}
export function dayLabel(dateStr, long = false) {
  if (!/^\d{4}-\d{2}-\d{2}/.test(dateStr || '')) return dateStr || '';
  dateStr = dateStr.slice(0, 10);
  const t = todayStr();
  if (dateStr === t) return 'Today';
  if (dateStr === addDays(t, 1)) return 'Tomorrow';
  if (dateStr === addDays(t, -1)) return 'Yesterday';
  const [y, m, d] = dateStr.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d, 12));
  return dt.toLocaleDateString('en-US', long ? { weekday: 'long', month: 'short', day: 'numeric', timeZone: 'UTC' } : { weekday: 'short', month: 'short', day: 'numeric', timeZone: 'UTC' });
}
export const hourLabel = (h) => { h = ((h % 24) + 24) % 24; return h === 0 ? '12am' : h === 12 ? 'noon' : h < 12 ? `${h}am` : `${h - 12}pm`; };
export function timeLabel(iso) {
  if (Number.isNaN(Date.parse(iso))) return '';
  return new Date(iso).toLocaleString('en-US', { timeZone: TZ, month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
}
export function ago(iso) {
  if (Number.isNaN(Date.parse(iso))) return '';
  const m = Math.round((Date.now() - new Date(iso).getTime()) / 60000);
  if (m < 1) return 'just now';
  if (m < 60) return `${m} min ago`;
  const h = Math.round(m / 60);
  return h < 48 ? `${h} h ago` : `${Math.round(h / 24)} days ago`;
}

// ---------- numbers ----------
export const fmt = (v, digits = 0) => !Number.isFinite(v) ? '–' : v.toLocaleString('en-US', { minimumFractionDigits: digits, maximumFractionDigits: digits });
export const pct = (p) => !Number.isFinite(p) ? '–' : `${Math.round(p * 100)}%`;
/** Blue-grey to orange for a probability. Never green: low odds don't make a river safe. */
export function risk(p) {
  if (typeof p !== 'number' || Number.isNaN(p)) return '#5b6472'; // unknown is grey
  const x = Math.min(Math.max(p, 0), 1);
  return `rgb(${Math.round(125 + 120 * x)},${Math.round(150 - 10 * x)},${Math.round(180 - 129 * x)})`;
}

// ---------- storage ----------
export const store = {
  get(k, dflt) { try { const v = localStorage.getItem('at.' + k); return v == null ? dflt : JSON.parse(v); } catch { return dflt; } },
  set(k, v) { try { localStorage.setItem('at.' + k, JSON.stringify(v)); } catch { /* private mode */ } },
};

/** Titled card used for every section, as on the Apple apps: serif title with its icon, subtitle on the right. */
export const panel = (title, body, sub = '', ic = '') => `<section class="panel"><div class="ph"><h3>${ic ? icon(ic) : ''}${esc(title)}</h3>${sub ? `<p class="sub">${esc(sub)}</p>` : ''}</div>${body}</section>`;
export const note = (s) => s ? `<p class="note">${esc(s)}</p>` : '';
