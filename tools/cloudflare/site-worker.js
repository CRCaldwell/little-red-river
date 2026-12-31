// Cloudflare Worker "arkansastailwaters-site": serves https://arkansastailwaters.com from the GitHub Pages
// site behind data.arkansastailwaters.com, so the home page and the feed share one deploy.
// - www. -> bare domain (301)
// - /app/... -> data.arkansastailwaters.com/app/... (301) so the installable web app keeps ONE origin
//   (installs, saved spots and the Google Play wrapper all live on data.*)
// - everything else is fetched from data.* and returned as-is (Cloudflare's cache rule applies there).
const ORIGIN = 'data.arkansastailwaters.com';
const APEX = 'arkansastailwaters.com';

export default {
  async fetch(request) {
    const url = new URL(request.url);
    if (url.hostname !== APEX) {
      url.hostname = APEX;
      return Response.redirect(url.toString(), 301);
    }
    if (url.pathname === '/app' || url.pathname.startsWith('/app/')) {
      url.hostname = ORIGIN;
      return Response.redirect(url.toString(), 301);
    }
    url.hostname = ORIGIN;
    const upstream = await fetch(new Request(url.toString(), request), { redirect: 'manual' });
    const res = new Response(upstream.body, upstream);
    const loc = res.headers.get('Location');
    if (loc) res.headers.set('Location', loc.replace(`//${ORIGIN}`, `//${APEX}`));
    return res;
  },
};
