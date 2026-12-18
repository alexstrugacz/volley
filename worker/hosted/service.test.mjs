import {test} from "node:test";
import assert from "node:assert/strict";
import {DatabaseSync} from "node:sqlite";
import {readFileSync} from "node:fs";
import {randomUUID,randomBytes} from "node:crypto";
import service from "./service.mjs";

const secret = () => "vol3_"+randomBytes(32).toString("hex");
const a = secret(), b = secret();
const db = new DatabaseSync(":memory:");
db.exec(readFileSync(new URL("./drizzle/0000_volley.sql",import.meta.url),"utf8"));
const env = {DB:{prepare(query) {
  const stmt = db.prepare(query);
  let args = [];
  return { bind(...v) {args=v;return this;}, run(){return {meta:stmt.run(...args)};}, all(){return {results:stmt.all(...args)};} };
}}};
const call = (path, options) => service.fetch(new Request("https://volley.example"+path,options),env);
const api = (action,ids,key=a,extra={}) => call(action,{method:"POST",headers:{"Authorization":"Bearer "+key,"Content-Type":"application/json",...extra},body:JSON.stringify(ids)});
const create = async key => {
  const id = randomUUID();
  const response = await api("/v3/register",[id],key);
  assert.equal(response.status,201);
  const m = await response.json();
  assert.equal(m.id,id);
  return [id,"/p/"+id+"/"+m.secret+".gif"];
};
const events = async (id,key=a) => (await (await api("/v2/events",[id],key)).json())[id];

test("two installations cannot read, alter, reissue or remove one another's links",async()=>{
  const [id,path] = await create(a);
  const [id2,path2] = await create(b);
  assert.equal((await api("/v3/register",[id],b)).status,429);
  assert.equal((await api("/v2/mute",[id],b)).status,404);
  assert.equal((await api("/v2/stop",[id],b)).status,404);
  await api("/v3/erase",[id],b);
  await call(path); await call(path2);
  assert.equal((await events(id)).length,1);
  assert.equal((await events(id,b)).length,0);
  assert.equal((await events(id2)).length,0);
  assert.equal((await events(id2,b)).length,1);
  assert.deepEqual((await (await api("/v2/events",[id,id2])).json())[id2],[]);
  assert.equal((await api("/v2/stop",[id])).status,200);
  db.prepare("DELETE FROM loads WHERE id=?").run(id);
  await call(path);
  assert.deepEqual(await events(id),[]);
  const row = db.prepare("SELECT * FROM trackers WHERE id=?").get(id);
  assert.ok(!path.includes(row.image) && !a.includes(row.owner));
});
test("only valid active links record and the same GIF is always returned",async()=>{
  const [id,path] = await create(a);
  const invalid = await call("/p/"+id+"/"+"0".repeat(64)+".gif");
  await call(path,{method:"HEAD"});
  assert.deepEqual(await events(id),[]);
  await api("/v2/mute",[id]);
  await call(path);
  assert.deepEqual(await events(id),[]);
  db.prepare("UPDATE trackers SET muted_until=0 WHERE id=?").run(id);
  const valid = await call(path,{headers:{purpose:"prefetch"}});
  assert.deepEqual(await valid.arrayBuffer(),await invalid.arrayBuffer());
  await call(path);
  const hits = await events(id);
  assert.equal(hits.length,1);
  assert.equal(hits[0].prefetch,true);
  db.prepare("UPDATE trackers SET created=0 WHERE id=?").run(id);
  assert.deepEqual(await events(id),[]);
  await service.scheduled(null,env);
  assert.equal(db.prepare("SELECT count(*) AS n FROM loads WHERE id=?").get(id).n,0);
});
test("deleting a tracker purges observations and replaying a stale URL cannot recreate it",async()=>{
  const [id,path] = await create(a);
  await call(path);
  await api("/v3/erase",[id]);
  await api("/v3/register",[id],a);
  await call(path);
  assert.deepEqual(await events(id),[]);
});
test("small scoped API rejects malformed or uncredentialed writes and limits issuance",async()=>{
  assert.equal((await call("/health")).status,200);
  assert.equal((await api("/v3/register",[randomUUID()],"wrong")).status,401);
  assert.equal((await api("/v3/register",[randomUUID()],a,{Origin:"https://bad.example"})).status,403);
  for (const bad of ["test",[],[1],["a".repeat(5000)],[randomUUID(),randomUUID()]]) assert.equal((await api("/v3/register",bad)).status,400);
  const key=secret();
  for(let i=0;i<30;i++) await create(key);
  assert.equal((await api("/v3/register",[randomUUID()],key)).status,429);
});
