// Netlify Edge Function: per-user OG preview card for /?s=<slug>
// Zero external imports (Deno-compatible). If anything goes wrong, the static
// HTML (generic "سفره‌ی هفت‌سین · نوروز ۱۴۰۶" card) is served unchanged.

const SUPABASE_URL = "https://biwspojibkpivsvvioku.supabase.co";
const SUPABASE_ANON_KEY =
  "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImJpd3Nwb2ppYmtwaXZzdnZpb2t1Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTgyMDY5ODYsImV4cCI6MjExMzc4Mjk4Nn0.YsyjgNS0n4r_Jk8hSU1_BlyOJnQH0tv1SPF847iYA70";
const SITE_URL = "https://haftsin1406.netlify.app";

const SLUG_RE = /^[a-z0-9-]{2,32}$/i;

function escapeHtml(s: string): string {
  return s
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function replaceMetaContent(html: string, attr: string, key: string, value: string): string {
  const re = new RegExp(`(<meta\\s+${attr}="${key}"\\s+content=")[^"]*(")`);
  return html.replace(re, (_m, a: string, b: string) => a + value + b);
}

export default async function handler(context: { request: Request; next: () => Promise<Response> }) {
  const req = context.request;
  const url = new URL(req.url);

  // Only GET / with a valid ?s= slug
  const rawSlug = url.searchParams.get("s");
  if (req.method !== "GET" || url.pathname !== "/" || !rawSlug) {
    return context.next();
  }
  const slug = rawSlug.toLowerCase();
  if (!SLUG_RE.test(slug)) {
    return context.next();
  }

  const res = await context.next();
  const contentType = res.headers.get("content-type") || "";
  if (!contentType.toLowerCase().includes("text/html")) {
    return res;
  }

  try {
    const qs = `slug=eq.${encodeURIComponent(slug)}&select=display_name`;
    const apiRes = await fetch(`${SUPABASE_URL}/rest/v1/public_haftsin_tables?${qs}`, {
      headers: {
        apikey: SUPABASE_ANON_KEY,
        Authorization: `Bearer ${SUPABASE_ANON_KEY}`,
        Accept: "application/json",
      },
      signal: AbortSignal.timeout(2500),
    });
    if (!apiRes.ok) return res;

    const rows = await apiRes.json();
    const name =
      Array.isArray(rows) && rows[0] && typeof rows[0].display_name === "string"
        ? rows[0].display_name.trim()
        : "";
    if (!name) return res;

    const safeName = escapeHtml(name);
    const title = `سفره‌ی ${safeName} · هفت‌سین ۱۴۰۶`;
    const pageUrl = `${SITE_URL}/?s=${encodeURIComponent(slug)}`;

    let html = await res.text();
    html = html.replace(/<title>[\s\S]*?<\/title>/i, () => `<title>${title}</title>`);
    html = replaceMetaContent(html, "property", "og:title", title);
    html = replaceMetaContent(html, "name", "twitter:title", title);
    html = replaceMetaContent(html, "property", "og:url", pageUrl);

    const headers = new Headers(res.headers);
    headers.delete("content-length");
    return new Response(html, { status: res.status, statusText: res.statusText, headers });
  } catch (_err) {
    // timeout / network / parse error -> static fallback card
    return res;
  }
}
