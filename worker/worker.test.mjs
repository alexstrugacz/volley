import test from "node:test";
import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import { readFileSync } from "node:fs";
import { createHmac, randomUUID } from "node:crypto";
import worker from "./worker.mjs";

const env = { VOLLEY_KEY: "test-only-0123456789abcdefghijklmnop" };
const db = new DatabaseSync(":memory:");
db.exec(readFileSync(new URL("./schema.sql",import.meta.url),"utf-8"));
env.DB = { prepare(sql) {
    const stmt = db.prepare(sql);
    let args = [];
    return {
        bind(...values) { args = values; return this; },
        run() { return stmt.run(...args); },
        all() { return {results: stmt.all(...args)}; },
    };
}};
const base = "https://events.example";
const url = (id, exp=Math.floor(Date.now()/1000)+86400) => {
    const signature = createHmac("sha256",env.VOLLEY_KEY).update(id+"/"+exp).digest("base64url");
    return base+"/p/"+id+"/"+exp+"/"+signature+".gif";
};
const events = (ids,key=env.VOLLEY_KEY) => worker.fetch(new Request(base+"/v1/events",{
    method:"POST",headers:{"Authorization":"Bearer "+key},body:JSON.stringify(ids)
}), env);
test("a signed image records once, only ID and first-request time",async () => {
    const id = randomUUID(), signed = url(id);
    const first = await worker.fetch(new Request(signed),env);
    assert.equal(first.headers.get("Content-Type"),"image/gif");
    const gif = Buffer.from(await first.arrayBuffer());
    assert.equal(gif.toString("ascii",0,6),"GIF89a");
    assert.equal(gif.readUInt16LE(6),1);
    assert.equal(gif.readUInt16LE(8),1);
    assert.equal(gif[22] & 1,1);
    const event = await (await events([id])).json();
    assert.ok(Math.abs(event[id]-Date.now()/1000)<5);
    db.prepare("UPDATE events SET first_request=100 WHERE id=?").run(id);
    await worker.fetch(new Request(signed),env);
    assert.deepEqual(await (await events([id])).json(),{[id]:100});
    assert.deepEqual(db.prepare("PRAGMA table_info(events)").all().map(c=>c.name), ["id","first_request"]);
});
test("expired, altered and HEAD requests cannot record events",async () => {
    const id = randomUUID();
    await worker.fetch(new Request(url(id,1700000000)),env);
    await worker.fetch(new Request(url(randomUUID()).replace(/\/p\/[^/]+/, "/p/"+id)),env);
    await worker.fetch(new Request(url(id),{method:"HEAD"}),env);
    assert.deepEqual(await (await events([id])).json(),{});
});
test("event reads require a secret and a bounded list of IDs",async () => {
    assert.equal((await events([randomUUID()],"unauthorized")).status,401);
    assert.equal((await events(["someone@example.com"])).status,400);
    assert.equal((await events(Array.from({length:51},()=>randomUUID()))).status,400);
    assert.equal((await worker.fetch(new Request(url(randomUUID())),{})).status,503);
});
test("prunes old data, retains fresh requests", async () => {
    const id = randomUUID();
    await worker.fetch(new Request(url(id)),env);
    await worker.scheduled({},env);
    assert.equal(db.prepare("SELECT COUNT(*) n FROM events WHERE first_request=100").get().n,0);
    assert.ok((await (await events([id])).json())[id]);
});

const v2 = async (verb,id) => (await worker.fetch(new Request(base+"/v2/"+verb,{
    method:"POST",headers:{"Authorization":"Bearer "+env.VOLLEY_KEY},body:JSON.stringify([id])
}),env)).json();
test("records repeat signals with minimal evidence, coalesces retries",async()=>{
  const id=randomUUID();
  await worker.fetch(new Request(url(id),{headers:{"Sec-Purpose":"prefetch"}}),env);
  await worker.fetch(new Request(url(id)),env);
  assert.equal((await v2("events",id))[id].length,1);
  db.prepare("UPDATE activity SET at=at-60 WHERE id=?").run(id);
  await worker.fetch(new Request(url(id)),env);
  const events=(await v2("events",id))[id];
  assert.deepEqual(events.map(e=>e.prefetch),[true,false]);
  assert.deepEqual(Object.keys(events[0]).sort(),["at","prefetch"]);
});
test("mute expires, stop takes precedence and cannot be undone by mute",async()=>{
  const id=randomUUID();
  await v2("mute",id);
  await worker.fetch(new Request(url(id)),env);
  assert.deepEqual((await v2("events",id))[id],[]);
  db.prepare("UPDATE suppression SET until_time=1 WHERE id=?").run(id);
  await worker.fetch(new Request(url(id)),env);
  assert.equal((await v2("events",id))[id].length,1);
  await v2("stop",id);
  await v2("mute",id);
  db.prepare("UPDATE activity SET at=at-60 WHERE id=?").run(id);
  await worker.fetch(new Request(url(id)),env);
  assert.equal((await v2("events",id))[id].length,1);
  assert.ok(db.prepare("SELECT until_time t FROM suppression WHERE id=?").get(id).t>Date.now()/1000+30*86400);
});
test("control endpoints reject unauthenticated changes", async()=>{
  for (const path of ["stop","mute","events"]) {
    const res=await worker.fetch(new Request(base+"/v2/"+path,{method:"POST",body:JSON.stringify([randomUUID()])}),env);
    assert.equal(res.status,401);
  }
});
