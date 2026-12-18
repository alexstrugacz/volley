const pixel = Uint8Array.from(atob("R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7"), c => c.charCodeAt(0));
const encoder = new TextEncoder();
const gif = () => new Response(pixel, {headers: {"Content-Type": "image/gif", "Cache-Control": "private, no-store"}});
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
const deny = (status = 404) => new Response(null, {status});

async function valid(key, id, exp, signature) {
    if (!uuid.test(id) || Number(exp) < Date.now()/1000 || Number(exp) > Date.now()/1000 + 31*86400) return false;
    const raw = Uint8Array.from(atob(signature.replaceAll("-", "+").replaceAll("_", "/") + "="), c => c.charCodeAt(0));
    const hmac = await crypto.subtle.importKey("raw", encoder.encode(key), {name:"HMAC",hash:"SHA-256"}, false, ["verify"]);
    return crypto.subtle.verify("HMAC", hmac, raw, encoder.encode(id + "/" + exp));
}

export default {
    async fetch(request, env) {
        const path = new URL(request.url).pathname;
        if (!env.VOLLEY_KEY || env.VOLLEY_KEY.length < 32) return deny(503);
        const match = /^\/p\/([a-f0-9-]{36})\/(\d{10})\/([A-Za-z0-9_-]{43})\.gif$/.exec(path);
        if (request.method === "GET" && match) {
            const [, id, exp, sig] = match;
            try {
                if (await valid(env.VOLLEY_KEY, id, exp, sig)) {
                    const prefetch = /prefetch|prerender/i.test([request.headers.get("Sec-Purpose"),request.headers.get("Purpose")].join(" "));
                    // Only an explicit prefetch hint becomes a classification. No raw headers or fingerprints.
                    await env.DB.prepare(`INSERT OR IGNORE INTO activity(id,at,prefetch)
                        SELECT ?1,unixepoch(),?2
                        WHERE NOT EXISTS (SELECT 1 FROM suppression WHERE id=?1 AND until_time>=unixepoch())
                        AND NOT EXISTS (SELECT 1 FROM activity WHERE id=?1 AND at>unixepoch()-30)
                        AND (SELECT count(*) FROM activity WHERE id=?1)<200`).bind(id,Number(prefetch)).run();
                    await env.DB.prepare("INSERT OR IGNORE INTO events(id,first_request) SELECT id,at FROM activity WHERE id=? ORDER BY at LIMIT 1").bind(id).run();
                }
            } catch { /* Always serve an identical image. Do not log requests. */ }
            return gif();
        }
        if (!["/v1/events","/v2/events","/v2/stop","/v2/mute"].includes(path) || request.method !== "POST") return deny();
        if (request.headers.get("Authorization") !== "Bearer " + env.VOLLEY_KEY) return deny(401);
        const payload = await request.text();
        if (payload.length > 4096) return deny(400);
        let ids;
        try { ids = JSON.parse(payload); } catch { return deny(400); }
        if (!Array.isArray(ids) || !ids.length || ids.length > 50 || ids.some(id => typeof id !== "string" || !uuid.test(id))) return deny(400);
        const marks = ids.map(() => "?").join(",");
        if (path === "/v2/stop" || path === "/v2/mute") {
            if (ids.length !== 1) return deny(400);
            const duration = path === "/v2/stop" ? 32*86400 : 45;
            await env.DB.prepare(`INSERT INTO suppression(id,until_time) VALUES(?,unixepoch()+?)
                ON CONFLICT(id) DO UPDATE SET until_time=max(until_time,excluded.until_time)`).bind(ids[0],duration).run();
            return Response.json({ok:true});
        }
        if (path === "/v2/events") {
            const {results} = await env.DB.prepare("SELECT id,at,prefetch FROM activity WHERE id IN ("+marks+") ORDER BY at").bind(...ids).all();
            const out = Object.fromEntries(ids.map(id=>[id,[]]));
            for (const {id,at,prefetch} of results) out[id].push({at,prefetch:Boolean(prefetch)});
            return Response.json(out,{headers:{"Cache-Control":"no-store"}});
        }
        const { results } = await env.DB.prepare("SELECT id,first_request FROM events WHERE id IN (" + marks + ")").bind(...ids).all();
        return Response.json(Object.fromEntries(results.map(row => [row.id, row.first_request])), {headers: {"Cache-Control":"no-store"}});
    },
    async scheduled(_event, env) {
        await env.DB.prepare("DELETE FROM suppression WHERE until_time < unixepoch()").run();
        await env.DB.prepare("DELETE FROM activity WHERE at < unixepoch() - 2678400").run();
        await env.DB.prepare("DELETE FROM events WHERE first_request < unixepoch() - 2678400").run();
    }
};
