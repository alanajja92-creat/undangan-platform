// Netlify Function: menyisipkan tag Open Graph per undangan, supaya link yang dikirim ke WhatsApp
// menampilkan foto cover, judul, dan deskripsi (WhatsApp tidak menjalankan JavaScript, jadi tag harus ada di HTML).
// Alur: /u/slug?to=Nama -> function ini -> mengambil index.html + data undangan dari Supabase -> menyuntikkan meta tag.

const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const https = u => (/^https:\/\//.test(u || '') ? u : '');

exports.handler = async (event) => {
  const qs = event.queryStringParameters || {};
  const slug = String(qs.slug || '').toLowerCase().replace(/[^a-z0-9-]/g, '').slice(0, 60);
  const to = String(qs.to || '').trim().slice(0, 60);
  const h = event.headers || {};
  const origin = `https://${h['x-forwarded-host'] || h.host}`;
  const out = (body, status = 200) => ({
    statusCode: status,
    headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'public, max-age=0, must-revalidate' },
    body,
  });

  let html = '';
  try {
    const [hr, cr] = await Promise.all([fetch(origin + '/index.html'), fetch(origin + '/config.js')]);
    html = await hr.text();
    const cfg = await cr.text();
    const url = (cfg.match(/url:\s*['"]([^'"]+)['"]/) || [])[1];
    const key = (cfg.match(/key:\s*['"]([^'"]+)['"]/) || [])[1];
    if (!slug || !url || !key) return out(html);

    const r = await fetch(`${url}/rest/v1/rpc/get_invitation`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', apikey: key, Authorization: `Bearer ${key}` },
      body: JSON.stringify({ p_slug: slug }),
    });
    const inv = await r.json();
    if (!inv || !inv.config) return out(html, 404);   // draft / tidak ada: halaman tetap tampil "Undangan tidak ditemukan"

    const c = inv.config;
    const names = `${c.bride?.name || ''} & ${c.groom?.name || ''}`.trim();
    const title = `Undangan Pernikahan ${names}`;
    const desc = (to ? `Kepada Yth. ${to}. ` : '') + `Kami mengundang Anda ke pernikahan kami${c.dateText ? `, ${c.dateText}` : ''}.`;
    const img = https(c.ogImage) || https(c.coverPhoto) || https(c.bride?.photo);
    const link = `${origin}/u/${slug}${to ? `?to=${encodeURIComponent(to)}` : ''}`;

    const tags = [
      `<title>${esc(title)}</title>`,
      `<meta name="description" content="${esc(desc)}">`,
      `<meta property="og:type" content="website">`,
      `<meta property="og:title" content="${esc(title)}">`,
      `<meta property="og:description" content="${esc(desc)}">`,
      `<meta property="og:url" content="${esc(link)}">`,
      img ? `<meta property="og:image" content="${esc(img)}">` : '',
      img && https(c.ogImage) ? `<meta property="og:image:width" content="800"><meta property="og:image:height" content="800">` : '',
      `<meta name="twitter:card" content="${img ? 'summary' : 'summary'}">`,
    ].filter(Boolean).join('\n');

    return out(html.replace(/<title>[^<]*<\/title>/, () => tags));
  } catch (e) {
    return out(html || '<p>Terjadi kesalahan. Muat ulang halaman.</p>');   // jangan sampai undangan gagal dibuka
  }
};