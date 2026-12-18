// Only the opaque image URL appears in email. Management needs an independent,
// high-entropy installation key. No mailbox identity or provider token is used.
const gifBytes = Uint8Array.from(atob("R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"), c => c.charCodeAt(0));
const headers = { "cache-control":"private, no-store", "x-content-type-options":"nosniff", "referrer-policy":"no-referrer" };
const json = (object,status=200) => Response.json(object,{status,headers});
const image = () => new Response(gifBytes,{headers:{...headers,"content-type":"image/gif"}});
const invalid = (status=400) => new Response(null,{status,headers});
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const api = new Set(["/v3/register","/v2/events","/v2/mute","/v2/stop","/v3/erase"]);
const hex = bytes => Array.from(bytes,x=>x.toString(16).padStart(2,"0")).join("");
const hash = async value => hex(new Uint8Array(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(value))));
const retention = 30*86400;
const landing = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Volley · Message activity</title><style>body{margin:10vh auto;padding:0 6vw;max-width:38rem;background:#f7f6ff;color:#22233a;font:1.1rem/1.6 system-ui}strong,a{color:#5243c6}h1{line-height:1.16;letter-spacing:-.04em}</style>
<strong>Volley for Mac</strong><h1>About message activity</h1>
<p>Volley lets a sender see when a message image was requested. Automatic downloads and privacy settings can affect this signal. It cannot confirm someone read an email.</p>
<p>The service uses random identifiers, request times, a prefetch flag and access controls. It does not need names, addresses, message content or mailbox credentials. Image links expire after 30 days.</p>
<p>You can block remote images in your mail app or ask the sender to stop tracking. Senders can stop a link from its timeline in Volley.</p>
<a href="https://alexstrugacz.github.io/volley/">Visit Volley</a> · <a href="https://alexstrugacz.github.io/volley/privacy.html">Privacy</a></html>`;

async function readIds(request) {
  const length = Number(request.headers.get("content-length"));
  if (length > 4096 || !request.body) return null;
  const reader = request.body.getReader();
  const decoder = new TextDecoder();
  let data = "", total = 0;
  for (;;) {
    const {value,done} = await reader.read();
    if (done) break;
    if ((total += value.length)>4096) { await reader.cancel(); return null; }
    data += decoder.decode(value,{stream:true});
  }
  let ids;
  try { ids = JSON.parse(data + decoder.decode()); } catch { return null; }
  return Array.isArray(ids) && ids.length && ids.length<=50 &&
    ids.every(id=>typeof id==="string" && id.length===36 && uuid.test(id)) ? [...new Set(ids)] : null;
}

async function cleanup(db) {
  // Bounded cascade. Expired links are inaccessible even between cleanup passes.
  await db.prepare("DELETE FROM trackers WHERE id IN (SELECT id FROM trackers WHERE created<=unixepoch()-? ORDER BY created LIMIT 64)").bind(retention).run();
}

async function register(db,id,owner) {
  await cleanup(db);
  const secret = hex(crypto.getRandomValues(new Uint8Array(32)));
  // Quotas and insertion share one SQLite statement, including concurrent sends.
  const insert = await db.prepare(`INSERT OR IGNORE INTO trackers(id,owner,image,created)
    SELECT ?,?,?,unixepoch()
    WHERE (SELECT count(*) FROM trackers WHERE owner=? AND created>unixepoch()-86400)<30
    AND (SELECT count(*) FROM trackers WHERE created>unixepoch()-86400)<3000`)
    .bind(id,owner,await hash("image:"+secret),owner).run();
  if (insert.meta.changes !== 1) return invalid(429);
  return json({id,secret},201);
}

async function loadImage(request,path,db) {
  const match = /^\/p\/([0-9a-f-]{36})\/([0-9a-f]{64})\.gif$/.exec(path);
  if (!match || !uuid.test(match[1])) return image();
  const [,id,secret] = match;
  const prefetch = /prefetch|prerender/i.test([request.headers.get("sec-purpose"),request.headers.get("purpose")].join(" "));
  await db.prepare(`INSERT OR IGNORE INTO loads(id,at,prefetch)
    SELECT id,unixepoch(),? FROM trackers
    WHERE id=? AND image=? AND stopped=0 AND muted_until<unixepoch() AND created>unixepoch()-?
    AND NOT EXISTS(SELECT 1 FROM loads WHERE id=? AND at>unixepoch()-30)
    AND (SELECT count(*) FROM loads WHERE id=?)<200`)
    .bind(Number(prefetch),id,await hash("image:"+secret),retention,id,id).run();
  return image();
}

async function manage(request,path,db) {
  // The backend takes no cookies, browser sessions, email addresses or external URLs.
  const token = request.headers.get("authorization")?.match(/^Bearer (vol3_[0-9a-f]{64})$/);
  if (!token) return invalid(401);
  if (request.headers.has("origin") || request.headers.get("content-type")?.split(";")[0] !== "application/json") return invalid(403);
  const ids = await readIds(request);
  if (!ids || (ids.length!==1 && !["/v2/events","/v3/erase"].includes(path))) return invalid();
  const owner = await hash("install:"+token[1]);
  const marks = ids.map(()=>"?").join(",");
  if (path === "/v3/register") return register(db,ids[0],owner);
  if (path === "/v2/events") {
    const {results} = await db.prepare(`SELECT t.id,l.at,l.prefetch FROM trackers t LEFT JOIN loads l ON t.id=l.id
      WHERE t.owner=? AND t.created>unixepoch()-? AND t.id IN (${marks}) ORDER BY l.at`).bind(owner,retention,...ids).all();
    const out = Object.fromEntries(ids.map(id=>[id,[]]));
    for (const row of results) if (row.at!=null) out[row.id].push({at:row.at,prefetch:Boolean(row.prefetch)});
    return json(out);
  }
  if (path === "/v3/erase") {
    await db.prepare(`DELETE FROM trackers WHERE owner=? AND id IN (${marks})`).bind(owner,...ids).run();
    return json({ok:true});
  }
  const change = path === "/v2/stop" ? "stopped=1" : "muted_until=max(muted_until,unixepoch()+45)";
  const result = await db.prepare(`UPDATE trackers SET ${change} WHERE owner=? AND id=? AND created>unixepoch()-?`)
    .bind(owner,ids[0],retention).run();
  return result.meta.changes === 1 ? json({ok:true}) : invalid(404);
}

export default {
  async fetch(request,env) {
    const path = new URL(request.url).pathname;
    const pixel = request.method === "GET" && path.startsWith("/p/");
    try {
      if (pixel) return await loadImage(request,path,env.DB);
      if (path === "/" && request.method === "GET") return new Response(landing,{headers:{...headers,"content-type":"text/html; charset=utf-8","content-security-policy":"default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'"}});
      if (request.method === "GET" && path === "/health") {
        await env.DB.prepare("SELECT id FROM trackers LIMIT 1").all();
        return json({service:"volley",version:3});
      }
      if (request.method !== "POST" || !api.has(path)) return invalid(404);
      return await manage(request,path,env.DB);
    } catch { return pixel ? image() : invalid(503); }
  },
  async scheduled(_event,env) { await cleanup(env.DB); }
};
