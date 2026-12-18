// Messages from the Gmail content script can request a review only.
// The local host always requires a separate native approval for a send.
chrome.runtime.onMessage.addListener((request, sender, reply) => {
  if (sender.id !== chrome.runtime.id || !sender.tab ||
      !sender.url?.startsWith("https://mail.google.com/mail/") ||
      !["check","review"].includes(request.action)) return false;
  chrome.runtime.sendNativeMessage("app.volley.mail",request,result => {
    if (chrome.runtime.lastError || !result) {
      reply({ok:false,message:"Enable the Chrome connection in Volley → Mail add-ons. If you just sent, check Sent before retrying."});
    } else reply(result);
  });
  return true;
});
