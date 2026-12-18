// Exercise the public API without using a mailbox or shipping test credentials.
import {randomBytes,randomUUID} from "node:crypto";
import assert from "node:assert/strict";
const base = process.argv[2];
if (!base || new URL(base).protocol !== "https:") throw new Error("Specify an HTTPS service origin.");
const key = () => "vol3_"+randomBytes(32).toString("hex");
const owner=key(), second=key(), id=randomUUID();
const post=(path,token=owner)=>fetch(base+path,{method:"POST",redirect:"error",headers:{"content-type":"application/json",authorization:"Bearer "+token},body:JSON.stringify([id])});
const health=await fetch(base+"/health",{redirect:"error"});
console.log("health",health.status,health.headers.get("content-type"));
assert.equal((await health.json()).version,3);
const registration=await post("/v3/register");
console.log("register",registration.status);
assert.equal(registration.status,201);
try {
  const info=await registration.json();
  assert.equal(info.id,id);
  const gif=await fetch(base+"/p/"+id+"/"+info.secret+".gif",{redirect:"error"});
  assert.equal(gif.headers.get("content-type"),"image/gif");
  assert.equal((await gif.arrayBuffer()).byteLength,42);
  const events=async token=>(await (await post("/v2/events",token)).json())[id];
  assert.equal((await events(owner)).length,1);
  assert.equal((await events(second)).length,0);
  assert.equal((await post("/v2/stop",second)).status,404);
  assert.equal((await post("/v2/mute")).status,200);
  assert.equal((await post("/v2/stop")).status,200);
  console.log("GIF, owner isolation, event, mute, stop OK");
} finally {
  assert.equal((await post("/v3/erase")).status,200);
  assert.equal((await (await post("/v2/events")).json())[id].length,0);
  console.log("Erased synthetic tracker");
}
