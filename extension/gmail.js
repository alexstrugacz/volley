(() => {
  const controls = new WeakMap();
  const address = value => ((value || "").match(/[\w.!#$%&'*+/=?^{}|~-]+@[\w.-]+\.[a-z]+/i)?.[0] || "").toLowerCase();
  function data(root, editor, includeBody) {
    const chips = [...root.querySelectorAll('[data-hovercard-id],span[email]')].filter(n =>
      !editor.contains(n) && !n.closest('[contenteditable="true"],[name="from"]'));
    const values = [...root.querySelectorAll('input[name="to"],textarea[name="to"],input[name="cc"],input[name="bcc"]')].map(n=>n.value);
    const addresses = new Set([...values,...chips.map(n=>n.getAttribute("email") || n.getAttribute("data-hovercard-id"))].filter(Boolean).map(address));
    const sender = root.querySelector('[name="from"]')?.value ||
      document.querySelector('a[aria-label*="Google Account"]')?.getAttribute("aria-label") ||
      document.title.split(" - ").find(part=>/^\S+@\S+$/.test(part.trim()));
    const from = address(sender);
    const subject = root.querySelector('input[name="subjectbox"],input[name="subject"]')?.value || "";
    if (!from || addresses.size !== 1 || ![...addresses][0]) return null;
    const hint = {from,to:[...addresses][0],subject};
    if (includeBody) hint.body = editor.innerText;
    return hint;
  }
  async function ask(action, hint) {
    try { return await chrome.runtime.sendMessage({action,hint}); }
    catch { return {ok:false,message:"Reconnect the extension or refresh Gmail."}; }
  }
  function install(root,editor,group) {
    const wrap = document.createElement("span");
    wrap.className="volley-track";
    const toggle = document.createElement("input");
    toggle.type="checkbox"; toggle.disabled=true;
    toggle.setAttribute("aria-label","Enable the tracked-send option for this draft");
    const button = document.createElement("button");
    button.type="button"; button.textContent="Track"; button.disabled=true;
    const note = document.createElement("span");
    note.setAttribute("role","status"); note.className="volley-note";
    wrap.append(toggle,button,note);
    group.appendChild(wrap);
    let override=false, sending=false, last="", timer, finished=false;
    function paint(message) {
      button.disabled=!toggle.checked || sending || finished;
      button.textContent=finished ? "Sent" : sending ? "Reviewing…" : toggle.checked ? "Send tracked" : "Track off";
      wrap.title=message+" · Gmail’s regular Send stays untracked.";
      note.textContent=message;
    }
    const evaluate = () => {
      if (sending || finished) return;
      const hint=data(root,editor,false);
      const key=JSON.stringify(hint);
      if (key===last) return;
      last=key;
      clearTimeout(timer);
      toggle.disabled=true; toggle.checked=false;
      paint(hint ? "Checking eligibility…" : "Use one recipient and a connected sender");
      if (!hint) return;
      timer=setTimeout(async()=>{
        const result=await ask("check",hint) || {ok:false,message:"Check your Chrome connection."};
        if (!root.isConnected || key!==last || sending || finished) return;
        toggle.disabled=!result.ok;
        toggle.checked=result.ok && !override;
        paint(result.message);
      },500);
    };
    controls.set(editor,evaluate);
    toggle.addEventListener("change",()=>{
      override=!toggle.checked;
      paint(override ? "Tracking off for this draft" : "Click Send tracked to review the saved draft");
    });
    button.addEventListener("click",async event=>{
      event.preventDefault(); event.stopPropagation();
      if (!event.isTrusted || button.disabled || !toggle.checked || sending || finished) return;
      const hint=data(root,editor,true);
      if (hint && JSON.stringify({from:hint.from,to:hint.to,subject:hint.subject})!==last) { evaluate(); return; }
      if (!hint || !hint.body?.trim()) { paint("Add a recipient and a message"); return; }
      sending=true; toggle.disabled=true;
      paint("Review the saved version on your Mac. Do not send twice.");
      const result=await ask("review",hint) || {ok:false,message:"Check Sent before retrying."};
      sending=false; finished=result.ok;
      toggle.disabled=finished;
      paint(result.message);
      if (finished) {
        toggle.checked=false;
        wrap.classList.add("volley-sent");
      } else { evaluate(); }
    });
    root.addEventListener("input",evaluate);
    root.addEventListener("change",evaluate);
    evaluate();
  }
  function scan() {
    for (const editor of document.querySelectorAll('[contenteditable="true"][role="textbox"],[contenteditable="true"][g_editable="true"]')) {
      const root=editor.closest('[role="dialog"]') || editor.closest('form')?.parentElement;
      if (!root) continue;
      if (root.querySelector(".volley-track")) { controls.get(editor)?.(); continue; }
      const send=root.querySelector('[role="button"][data-tooltip^="Send ("], [role="button"][aria-label^="Send ("], .T-I.J-J5-Ji.aoO');
      if (!send) continue;
      const group=send.closest("td") || send.parentElement;
      if (group) install(root,editor,group);
    }
  }
  let queued=false;
  new MutationObserver(()=>{
    if (queued) return;
    queued=true;
    requestAnimationFrame(()=>{queued=false;scan();});
  }).observe(document.body,{childList:true,subtree:true});
  scan();
})();
