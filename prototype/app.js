const initialSessions = [
  { id: "amplifier", name: "Amplifier", agent: "Claude Code", folder: "~/dev/amplifier-app-tui", state: "needs", status: "Needs approval", summary: "Auto-mode setup flagged permission rules for review.", age: "3m", needsAction: true },
  { id: "voice", name: "Voice", agent: "Codex", folder: "~/Documents/Codex/realtime-voice-chat", state: "working", status: "Working", summary: "Connecting streaming responses to the microphone controls.", age: "now", needsAction: false },
  { id: "perch", name: "Perch", agent: "Codex", folder: "~/Desktop/codeProjects/perch", state: "working", status: "Working", summary: "Prototyping a clearer session navigation model.", age: "1m", needsAction: false },
  { id: "website", name: "Website", agent: "Amplifier", folder: "~/jabbour-agency", state: "done", status: "Done", summary: "Landing page changes are finished.", age: "8m", needsAction: false },
  { id: "home", name: "Home", agent: "Claude Code", folder: "~", state: "ready", status: "Ready", summary: "Waiting at the prompt.", age: "14m", needsAction: false },
  { id: "images", name: "Images", agent: "Amplifier", folder: "~/image-pipeline", state: "problem", status: "Problem", summary: "The upload failed after the network connection dropped.", age: "2m", needsAction: false },
];

let sessions = initialSessions.map((session) => ({ ...session }));
let mode = "collapsed";
let pinned = false;
let selectedID = null;
let editingName = false;
let collapseTimer = null;
let toastTimer = null;
let blinkTimer = null;
let pointerFrame = null;
let moodMode = "auto";

const moodModes = ["auto", "playful", "focused", "concerned", "sleepy"];

const perch = document.querySelector("#perch");
const surface = document.querySelector("#surface");
const cubeList = document.querySelector("#cubeList");
const face = document.querySelector("#face");
const toast = document.querySelector("#toast");
const resetButton = document.querySelector("#resetPrototype");
const moodButton = document.querySelector("#cycleMood");

function titleCase(value) {
  return `${value.charAt(0).toUpperCase()}${value.slice(1)}`;
}

function automaticExpression() {
  if (mode === "detail") return "focused";
  if (mode === "overview") return "playful";
  if (sessions.some((session) => session.needsAction || session.state === "problem")) return "concerned";
  if (sessions.some((session) => session.state === "working")) return "focused";
  return "sleepy";
}

function updateFace() {
  const expression = moodMode === "auto" ? automaticExpression() : moodMode;
  face.dataset.expression = expression;
  face.title = moodMode === "auto" ? `Perch is ${expression}` : `${titleCase(moodMode)} expression preview`;
  moodButton.textContent = `Mood: ${titleCase(moodMode)}`;
  moodButton.setAttribute("aria-label", `Perch mood is ${moodMode}. Click to try the next mood.`);
}

function blinkFace() {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  window.clearTimeout(blinkTimer);
  face.classList.remove("blink");
  requestAnimationFrame(() => {
    face.classList.add("blink");
    blinkTimer = window.setTimeout(() => face.classList.remove("blink"), 125);
  });
}

function escapeHTML(value) {
  return String(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#039;");
}

function agentKey(agent) {
  if (agent === "Claude Code") return "claude";
  if (agent === "Codex") return "codex";
  if (agent === "Amplifier") return "amplifier";
  return "other";
}

function agentMark(agent) {
  const marks = {
    claude: '<span class="clawd" aria-hidden="true"><i></i></span>',
    codex: '<img src="assets/openai-blossom.svg" alt="" />',
    amplifier: "A",
    other: "·",
  };
  return marks[agentKey(agent)];
}

function brandMark(session) {
  return `<span class="brand-mark ${agentKey(session.agent)}" aria-hidden="true">${agentMark(session.agent)}</span>`;
}

function updatedText(age) {
  return age === "now" ? "updated now" : `updated ${age} ago`;
}

function renderRail() {
  cubeList.innerHTML = sessions.map((session) => `
    <button class="cube ${session.state}" type="button" data-session-id="${escapeHTML(session.id)}"
      aria-label="${escapeHTML(session.name)} — ${escapeHTML(session.status)}"
      aria-current="${selectedID === session.id ? "true" : "false"}"
      title="${escapeHTML(session.agent)} · ${escapeHTML(session.name)} · ${escapeHTML(session.status)}">
      ${brandMark(session)}
    </button>
  `).join("");
  cubeList.querySelectorAll(".cube").forEach((button) => {
    button.addEventListener("click", (event) => {
      event.stopPropagation();
      showDetail(button.dataset.sessionId);
    });
  });
}

function row(session) {
  return `
    <button class="session-row" type="button" data-session-id="${escapeHTML(session.id)}">
      <span class="row-glyph ${session.state}" aria-hidden="true">${brandMark(session)}</span>
      <span class="row-main">
        <span class="row-titleline"><span class="row-title">${escapeHTML(session.name)}</span><span class="row-agent">${escapeHTML(session.agent)}</span></span>
        <span class="row-summary">${escapeHTML(session.summary)}</span>
      </span>
      <span class="row-age">${escapeHTML(session.age)}</span>
    </button>
  `;
}

function group(label, items) {
  if (!items.length) return "";
  return `<section class="group" aria-label="${escapeHTML(label)}"><h2 class="group-label">${escapeHTML(label)} <span>${items.length}</span></h2>${items.map(row).join("")}</section>`;
}

function renderOverview() {
  const needs = sessions.filter((session) => session.needsAction);
  const problems = sessions.filter((session) => session.state === "problem");
  const working = sessions.filter((session) => session.state === "working");
  const ready = sessions.filter((session) => ["ready", "done"].includes(session.state));
  surface.innerHTML = `
    <div class="surface-header">
      <div class="surface-heading"><h1>Sessions</h1><p>${sessions.length} live · ${needs.length ? `${needs.length} needs you` : "nothing needs you"}${problems.length ? ` · ${problems.length} problem` : ""}</p></div>
      <span class="spacer"></span>
      ${pinned ? '<button class="icon-button" type="button" data-action="collapse" aria-label="Collapse Perch">×</button>' : ""}
    </div>
    ${group("Needs you", needs)}${group("Problems", problems)}${group("Working", working)}${group("Ready", ready)}
    <p class="overview-footer">Click a session to pin its details</p>
  `;
  surface.querySelectorAll(".session-row").forEach((button) => button.addEventListener("click", () => showDetail(button.dataset.sessionId)));
  surface.querySelector('[data-action="collapse"]')?.addEventListener("click", collapse);
}

function renderDetail() {
  const session = sessions.find((item) => item.id === selectedID);
  if (!session) return collapse();
  if (editingName) {
    surface.innerHTML = `
      <div class="surface-header"><button class="icon-button" type="button" data-action="cancel-rename" aria-label="Cancel renaming">←</button><div class="surface-heading"><h1>Rename session</h1><p>Use one memorable word</p></div></div>
      <form class="rename-form" id="renameForm">
        <label for="sessionName">One-word label</label>
        <input id="sessionName" name="sessionName" value="${escapeHTML(session.name)}" maxlength="18" autocomplete="off" />
        <p class="form-error" id="renameError"></p>
        <div class="rename-buttons"><button class="primary" type="submit">Save name</button><button class="secondary" type="button" data-action="cancel-rename">Cancel</button></div>
      </form>`;
    const form = surface.querySelector("#renameForm");
    const input = surface.querySelector("#sessionName");
    const error = surface.querySelector("#renameError");
    requestAnimationFrame(() => { input.focus(); input.select(); });
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      const value = input.value.trim();
      if (!value || /\s/.test(value)) { error.textContent = "Keep this label to one word."; return; }
      session.name = value;
      editingName = false;
      render();
      showToast(`Renamed to ${value}`);
    });
    surface.querySelectorAll('[data-action="cancel-rename"]').forEach((button) => button.addEventListener("click", () => { editingName = false; render(); }));
    return;
  }
  surface.innerHTML = `
    <div class="surface-header"><button class="icon-button" type="button" data-action="back" aria-label="Back to all sessions">←</button><span class="spacer"></span><button class="icon-button" type="button" data-action="collapse" aria-label="Collapse Perch">×</button></div>
    <section class="detail" aria-label="${escapeHTML(session.name)} session details">
      <div><div class="detail-title-row"><h1>${escapeHTML(session.name)}</h1><button class="rename-trigger" type="button" data-action="rename">Rename</button></div><div class="detail-meta"><span class="agent-chip">${brandMark(session)}${escapeHTML(session.agent)}</span><span class="folder">${escapeHTML(session.folder)}</span></div></div>
      <div class="status-card"><div class="status-line"><span class="status-dot ${session.state}" aria-hidden="true"></span><span class="status-label">${escapeHTML(session.status)}</span><span class="status-age">${escapeHTML(updatedText(session.age))}</span></div><p class="detail-summary">${escapeHTML(session.summary)}</p></div>
      <div class="detail-actions"><button class="primary" type="button" data-action="open">Open session</button>${session.needsAction ? '<button class="secondary" type="button" data-action="snooze">Snooze 15m</button>' : ""}<span class="shortcut">esc to close</span></div>
    </section>`;
  surface.querySelector('[data-action="back"]').addEventListener("click", () => { selectedID = null; mode = "overview"; pinned = true; render(); });
  surface.querySelector('[data-action="collapse"]').addEventListener("click", collapse);
  surface.querySelector('[data-action="rename"]').addEventListener("click", () => { editingName = true; render(); });
  surface.querySelector('[data-action="open"]').addEventListener("click", () => { showToast(`Opening ${session.name}…`); window.setTimeout(collapse, 240); });
  surface.querySelector('[data-action="snooze"]')?.addEventListener("click", () => {
    session.needsAction = false;
    session.state = "ready";
    session.status = "Snoozed";
    session.summary = "Hidden from Needs you for the next 15 minutes.";
    session.age = "now";
    showToast(`${session.name} snoozed for 15 minutes`);
    selectedID = null;
    mode = "overview";
    pinned = true;
    render();
  });
}

function render() {
  perch.dataset.mode = mode;
  updateFace();
  renderRail();
  if (mode === "overview") renderOverview();
  if (mode === "detail") renderDetail();
  if (mode === "collapsed") surface.innerHTML = "";
}

function showOverview({ pin = false } = {}) {
  window.clearTimeout(collapseTimer);
  if (mode === "detail" && pinned) return;
  mode = "overview";
  pinned = pin;
  selectedID = null;
  editingName = false;
  render();
  blinkFace();
}
function showDetail(id) {
  window.clearTimeout(collapseTimer);
  selectedID = id;
  mode = "detail";
  pinned = true;
  editingName = false;
  render();
  blinkFace();
}
function collapse() {
  window.clearTimeout(collapseTimer);
  mode = "collapsed";
  pinned = false;
  selectedID = null;
  editingName = false;
  render();
}
function showToast(message) {
  window.clearTimeout(toastTimer);
  toast.textContent = message;
  toast.classList.add("visible");
  toastTimer = window.setTimeout(() => toast.classList.remove("visible"), 1800);
}

perch.addEventListener("mouseenter", () => { if (!pinned && mode === "collapsed") showOverview(); window.clearTimeout(collapseTimer); });
perch.addEventListener("mouseleave", () => { if (!pinned) collapseTimer = window.setTimeout(collapse, 320); });
face.addEventListener("click", (event) => {
  event.stopPropagation();
  if (mode === "collapsed") showOverview({ pin: true });
  else if (!pinned) { pinned = true; render(); }
  else collapse();
});
document.addEventListener("pointermove", (event) => {
  if (pointerFrame || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  pointerFrame = requestAnimationFrame(() => {
    const bounds = face.getBoundingClientRect();
    const centerX = bounds.left + bounds.width / 2;
    const centerY = bounds.top + bounds.height / 2;
    const x = Math.max(-1.6, Math.min(1.6, (event.clientX - centerX) / 120));
    const y = Math.max(-1.25, Math.min(1.25, (event.clientY - centerY) / 140));
    face.style.setProperty("--pupil-x", `${x}px`);
    face.style.setProperty("--pupil-y", `${y}px`);
    pointerFrame = null;
  });
});
document.addEventListener("pointerdown", (event) => { if (pinned && !perch.contains(event.target)) collapse(); });
document.addEventListener("keydown", (event) => { if (event.key === "Escape" && mode !== "collapsed") collapse(); });
moodButton.addEventListener("click", () => {
  const nextMood = (moodModes.indexOf(moodMode) + 1) % moodModes.length;
  moodMode = moodModes[nextMood];
  updateFace();
  blinkFace();
});
resetButton.addEventListener("click", () => {
  sessions = initialSessions.map((session) => ({ ...session }));
  moodMode = "auto";
  collapse();
  showToast("Prototype reset");
});
render();
