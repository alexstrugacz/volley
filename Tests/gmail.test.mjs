import {test} from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import vm from "node:vm";

const file = name => readFileSync(new URL("../extension/"+name,import.meta.url),"utf8");
test("extension is scoped to Gmail and native messaging",()=>{
  const manifest=JSON.parse(file("manifest.json"));
  assert.deepEqual(manifest.content_scripts[0].matches,["https://mail.google.com/mail/*"]);
  assert.deepEqual(manifest.permissions,["nativeMessaging"]);
  assert.ok(manifest.key);
  assert.match(file(manifest.action.default_popup),/href="volley:\/\/track\/gmail"/);
});
test("service worker rejects foreign tabs, bad origins and unknown actions",()=>{
  let handle,calls=0;
  const runtime={id:"test",onMessage:{addListener(fn){handle=fn;}},
    sendNativeMessage(host,request,done){calls++;assert.equal(host,"app.volley.mail");done({ok:true});}};
  vm.runInNewContext(file("bridge.js"),{chrome:{runtime}});
  const sender={id:"test",url:"https://mail.google.com/mail/u/0/",tab:{}};
  const request={action:"check"};
  for(const item of [{...sender,id:"other"},{...sender,tab:null},{...sender,url:"https://mail.google.com.attacker.invalid/mail/"}]) {
    assert.equal(handle(request,item,()=>{}),false);
  }
  assert.equal(handle({action:"send"},sender,()=>{}),false);
  assert.equal(calls,0);
  assert.equal(handle(request,sender,result=>assert.equal(result.ok,true)),true);
  assert.equal(calls,1);
});
function setup(recipients=["someone@example.org"],eligible=true) {
  let update,wrap;
  const requests=[],timers=[];
  const group = {appendChild: node=>{wrap=node;}};
  const root = {isConnected:true,addEventListener(){},
    querySelectorAll(selector){return selector.includes("hovercard") ? [] : recipients.map(value=>({value}));},
    querySelector(selector){
      if(selector===".volley-track") return wrap;
      if(selector.includes("from")) return {value:"sender@example.org"};
      if(selector.includes("subject")) return {value:"Test"};
      return {closest:()=>group};
    }};
  const editor={closest:()=>root,innerText:"My draft"};
  const document={body:{},querySelectorAll:()=>[editor,{closest:()=>null}],createElement(){
    return {classList:{add(){}},append(...children){this.children=children;},setAttribute(){},addEventListener(name,fn){this[name]=fn;}};
  }};
  vm.runInNewContext(file("gmail.js"),{document,requestAnimationFrame(fn){fn();},setTimeout(fn){timers.push(fn);},clearTimeout(){},
    MutationObserver:class {constructor(fn){update=fn;} observe(){}},
    chrome:{runtime:{async sendMessage(message){requests.push(message);return {ok:eligible,message:"Checked"};}}}});
  const first=wrap;
  update();
  assert.equal(first,wrap);
  return {requests,update,controls:wrap.children,async run(){while(timers.length) await timers.shift()();}};
}
const click=isTrusted=>({isTrusted,preventDefault(){},stopPropagation(){}});
test("one local check, user override and trusted review without implicit sends",async()=>{
  const {requests,controls:[toggle,button],run}=setup();
  await run();
  assert.equal(toggle.checked,true);
  assert.equal(requests.length,1);
  assert.equal(requests[0].action,"check");
  assert.equal(requests[0].hint.body,undefined);
  await button.click(click(false));
  toggle.checked=false;toggle.change();
  await button.click(click(true));
  assert.equal(requests.length,1);
  toggle.checked=true;toggle.change();
  await button.click(click(true));
  await button.click(click(true));
  assert.equal(requests.length,2);
  assert.equal(requests[1].action,"review");
  assert.equal(requests[1].hint.body,"My draft");
  assert.equal(button.disabled,true);
});
test("multiple recipients, blocked contacts and draft edits fail closed",async()=>{
  const group=setup(["a@example.org","b@example.org"]);
  await group.run();
  assert.equal(group.requests.length,0);
  const blocked=setup(undefined,false);await blocked.run();
  assert.equal(blocked.controls[1].disabled,true);
  const recipients=["a@example.org"];
  const edited=setup(recipients);
  await edited.run();
  recipients[0]="b@example.org";
  await edited.controls[1].click(click(true));
  assert.equal(edited.requests.length,1);
  assert.equal(edited.controls[1].disabled,true);
});
