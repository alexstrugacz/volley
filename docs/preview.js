// Only sample messages exist in the preview. No provider calls or storage.
const messages = [
  { name: "Sarah Chen", account: "Personal", subject: "Interview scheduling", sent: "9:15 AM", opened: ["9:25 AM", "9:43 AM", "9:57 AM"], time: "3m", colors: ["#b34975", "#f9e6ef"] },
  { name: "Daniel Kim", account: "Work", subject: "Project proposal", sent: "8:30 AM", opened: ["9:34 AM"], replied: "9:46 AM", time: "14m", colors: ["#356fae", "#e0ebfc"] },
  { name: "Olivia Brooks", account: "iCloud", subject: "Weekend plans", sent: "9:08 AM", time: "52m", colors: ["#a15d23", "#fff0dc"] },
  { name: "Michael Lee", account: "Personal", subject: "Summer internship follow-up", sent: "Tuesday", opened: ["8:11 AM"], time: "8:11 AM", follow: "Today", colors: ["#8e58b6", "#f1e6fb"] },
  { name: "Maya Patel", account: "Work", subject: "Design review notes", sent: "Yesterday", replied: "7:50 AM", time: "7:50 AM", colors: ["#167b76", "#dbf4ee"] },
  { name: "James Park", account: "iCloud", subject: "Apartment tour", sent: "7:32 AM", time: "7:32 AM", colors: ["#895439", "#f7e7db"] }
];
const $ = selector => document.querySelector(selector);
const tabs = [...document.querySelectorAll("[data-filter]")];
const accounts = [...document.querySelectorAll("[data-account]")];
const titles = {all:"Tracking activity", opened:"Possible opens", waiting:"No signal yet", replied:"Replied", follow:"Follow-ups"};
const icons = {opened:"eye", waiting:"clock", replied:"reply"};
const icon = name => '<svg aria-hidden="true"><use href="#' + name + '"/></svg>';
let filter = "all", account = "", selected;
const matches = (m, f) => f === "all" || (f === "waiting" ? !m.opened && !m.replied : Boolean(m[f]));
function showPreview() {
  const term = $("#query").value.toLowerCase().trim();
  const base = messages.filter(m => (!account || account === m.account) && [m.name,m.subject,m.account].join(" ").toLowerCase().includes(term));
  const visible = base.filter(m => matches(m,filter));
  for (const button of tabs) {
    button.setAttribute("aria-pressed", String(button.dataset.filter === filter));
    button.querySelector("b").textContent = base.filter(m => matches(m, button.dataset.filter)).length;
  }
  for (const button of accounts) button.setAttribute("aria-pressed", String(button.dataset.account === account));
  const count = messages.filter(m => m.follow === "Today").length;
  $("#due span").textContent = count ? count + " follow-up due" : "View follow-ups";
  $("#viewTitle").textContent = titles[filter];
  $("#count").textContent = visible.length;
  const rows = $("#rows");
  rows.replaceChildren();
  for (const m of visible) {
    const row = document.createElement("button");
    const state = m.replied ? "replied" : m.opened ? "opened" : "waiting";
    const status = state === "opened" ? "Possible open" + (m.opened.length > 1 ? " ×" + m.opened.length : "") : titles[state];
    const initials = m.name.split(" ").map(word => word[0]).join("");
    row.className = "row";
    row.innerHTML =
      '<span class="avatar" aria-hidden="true" style="color:' + m.colors[0] + ';background:' + m.colors[1] + '">' + initials + '</span>' +
      '<span class="sender"><strong>' + m.name + '</strong><small><i class="' + m.account + '"></i>' + m.account + '</small></span>' +
      '<span class="topic">' + m.subject + '</span>' +
      '<span class="status ' + state + '">' + icon(icons[state]) + status + '</span>' +
      '<span class="time">' + m.time + '</span>' + icon("chev");
    row.addEventListener("click", () => timeline(m));
    rows.append(row);
  }
  if (!visible.length) {
    rows.innerHTML = '<div class="empty">No matching sample emails.<button>Clear filters</button></div>';
    rows.querySelector("button").onclick = () => reset("all");
  }
}
function reset(next) {
  filter = next;
  account = "";
  $("#query").value = "";
  showPreview();
}
function timeline(m) {
  selected = m;
  $("#subject").textContent = m.subject;
  $("#recipient").textContent = "To " + m.name + " · " + m.account;
  const events = $("#events");
  events.replaceChildren();
  function step(symbol, label, time, color) {
    const item = document.createElement("li");
    item.className = "event";
    item.innerHTML = '<i class="' + color + '">' + icon(symbol) + '</i>' + label + '<small>' + time + '</small>';
    events.append(item);
  }
  step("arrow","Sent",m.sent,"replied");
  for (const t of m.opened || []) step("eye","Possible open",t,"opened");
  if (m.replied) step("reply","Replied",m.replied,"replied");
  if (!m.opened && !m.replied) step("clock","No signal yet","","waiting");
  if (m.follow) step("bell","Sample reminder",m.follow,"waiting");
  $("#remind").textContent = m.replied ? "Done" : m.follow ? "Cancel sample reminder" : "Remind in 3 days";
  if (!$("#timeline").open) $("#timeline").showModal();
}
for (const button of tabs) button.onclick = () => {filter = button.dataset.filter; showPreview();};
for (const button of accounts) button.onclick = () => { account = account === button.dataset.account ? "" : button.dataset.account; showPreview(); };
$("#due").onclick = () => reset(filter === "follow" ? "all" : "follow");
$("#query").oninput = showPreview;
$("#dismiss").onclick = () => $("#timeline").close();
$("#timeline").addEventListener("click", event => {
  if (event.target !== $("#timeline")) return;
  const rect = event.target.getBoundingClientRect();
  if (event.clientX < rect.left || event.clientX > rect.right || event.clientY < rect.top || event.clientY > rect.bottom) event.target.close();
});
$("#remind").onclick = () => {
  if (selected.replied) return $("#timeline").close();
  selected.follow = selected.follow ? null : "In 3 days";
  timeline(selected);
  showPreview();
};
showPreview();
