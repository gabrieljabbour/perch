const initialSessions = [
  { id: "amplifier", name: "Amplifier", agent: "Claude Code", folder: "~/dev/amplifier-app-tui", state: "needs", status: "Needs approval", summary: "Auto-mode setup flagged permission rules for review.", age: "3m", lastUsedMinutes: 3, needsAction: true, closed: false, resumable: true, pinned: false },
  { id: "voice", name: "Voice", agent: "Codex", folder: "~/Documents/Codex/realtime-voice-chat", state: "working", status: "Working", summary: "Connecting streaming responses to the microphone controls.", age: "now", lastUsedMinutes: 0, needsAction: false, closed: false, resumable: true, pinned: false },
  { id: "perch", name: "Perch", agent: "Codex", folder: "~/Desktop/codeProjects/perch", state: "working", status: "Working", summary: "Prototyping the session library and recently closed flow.", age: "1m", lastUsedMinutes: 1, needsAction: false, closed: false, resumable: true, pinned: true },
  { id: "website", name: "Website", agent: "Amplifier", folder: "~/jabbour-agency", state: "done", status: "Done", summary: "Landing page changes are finished.", age: "8m", lastUsedMinutes: 8, needsAction: false, closed: false, resumable: true, pinned: false },
  { id: "home", name: "Home", agent: "Claude Code", folder: "~", state: "ready", status: "Ready", summary: "Waiting at the prompt.", age: "14m", lastUsedMinutes: 14, needsAction: false, closed: false, resumable: true, pinned: false },
  { id: "images", name: "Images", agent: "Amplifier", folder: "~/image-pipeline", state: "problem", status: "Problem", summary: "The upload failed after the network connection dropped.", age: "2m", lastUsedMinutes: 2, needsAction: false, closed: false, resumable: true, pinned: false },
  { id: "minyan", name: "Minyan", agent: "Codex", folder: "~/codeProjects/minyan-now", state: "closed", status: "Closed · resumable", summary: "Finished connecting the location-aware minyan list.", age: "2h", lastUsedMinutes: 128, needsAction: false, closed: true, resumable: true, pinned: false },
  { id: "shield", name: "Shield", agent: "Claude Code", folder: "~/codeProjects/screen-shield", state: "closed", status: "Closed · resumable", summary: "Stopped after verifying the menu-bar protection state.", age: "18h", lastUsedMinutes: 1_080, needsAction: false, closed: true, resumable: true, pinned: false },
  { id: "invoice", name: "Invoices", agent: "Amplifier", folder: "~/agency/invoice-tool", state: "closed", status: "Closed · resumable", summary: "The PDF export is complete and ready for another pass.", age: "yesterday", lastUsedMinutes: 2_100, needsAction: false, closed: true, resumable: true, pinned: false },
  { id: "portfolio", name: "Portfolio", agent: "Claude Code", folder: "~/Sites/portfolio", state: "closed", status: "Closed · resumable", summary: "Paused after the responsive gallery cleanup.", age: "5d", lastUsedMinutes: 7_340, needsAction: false, closed: true, resumable: true, pinned: false },
  { id: "research", name: "Research", agent: "Codex", folder: "~/Documents/research", state: "closed", status: "History unavailable", summary: "This transcript was removed by Codex cleanup.", age: "12d", lastUsedMinutes: 17_600, needsAction: false, closed: true, resumable: false, pinned: false },
];

let sessions = initialSessions.map((session) => ({ ...session }));
let mode = "collapsed";
let pinned = false;
let selectedID = null;
let editingName = false;
let detailOrigin = "overview";
let libraryQuery = "";
let collapseTimer = null;
let toastTimer = null;
let blinkTimer = null;
let pointerFrame = null;
let blinkScheduleTimer = null;
let saccadeTimer = null;
let cursorNear = false;
let placement = "right";
let urgencyMode = "quiet";
let travelStyle = "glide";
let overviewStyle = "aligned";
let statusLens = "all";
let movePickerOpen = false;
let isRelocating = false;
let travelAnimation = null;

const urgencyModes = ["quiet", "point", "flag"];
const travelStyles = ["glide", "playful"];
const placementLabels = { right: "right bezel", left: "left bezel", top: "top notch", bottom: "bottom" };

const perch = document.querySelector("#perch");
const surface = document.querySelector("#surface");
const cubeList = document.querySelector("#cubeList");
const eyes = document.querySelector("#eyes");
const toast = document.querySelector("#toast");
const resetButton = document.querySelector("#resetPrototype");
const urgencyButton = document.querySelector("#urgencyMode");
const travelButton = document.querySelector("#travelMode");
const overviewButton = document.querySelector("#overviewMode");
const moveButton = document.querySelector("#movePerch");
const dockPicker = document.querySelector("#dockPicker");
const urgentPointer = document.querySelector("#urgentPointer");
const urgentFlag = document.querySelector("#urgentFlag");

function titleCase(value) {
  return `${value.charAt(0).toUpperCase()}${value.slice(1)}`;
}

function updatePrototypeControls() {
  overviewButton.textContent = `Overview: ${overviewStyle === "aligned" ? "Aligned" : "Grouped"}`;
  urgencyButton.textContent = `Urgency: ${titleCase(urgencyMode)}`;
  travelButton.textContent = `Travel: ${travelStyle === "playful" ? "Scuttle" : "Glide"}`;
  moveButton.setAttribute("aria-pressed", String(movePickerOpen));
  dockPicker.classList.toggle("active", movePickerOpen);
  dockPicker.setAttribute("aria-hidden", String(!movePickerOpen));
  dockPicker.querySelectorAll("[data-placement]").forEach((button) => {
    button.setAttribute("aria-current", button.dataset.placement === placement ? "true" : "false");
  });
}

function blinkEyes() {
  if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  window.clearTimeout(blinkTimer);
  eyes.classList.remove("blink");
  requestAnimationFrame(() => {
    eyes.classList.add("blink");
    blinkTimer = window.setTimeout(() => eyes.classList.remove("blink"), 170);
  });
}

function randomDelay(minimum, maximum) {
  return minimum + Math.random() * (maximum - minimum);
}

function scheduleBlink() {
  window.clearTimeout(blinkScheduleTimer);
  blinkScheduleTimer = window.setTimeout(() => {
    blinkEyes();
    scheduleBlink();
  }, randomDelay(2600, 6500));
}

function scheduleSaccade() {
  window.clearTimeout(saccadeTimer);
  saccadeTimer = window.setTimeout(() => {
    if (!cursorNear && !window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      eyes.style.setProperty("--pupil-x", `${-randomDelay(0.4, 2.2)}px`);
      eyes.style.setProperty("--pupil-y", `${randomDelay(-2, 2)}px`);
    }
    scheduleSaccade();
  }, randomDelay(350, 700));
}

function updateUrgencyCue() {
  const urgentCube = cubeList.querySelector(".cube.needs");
  const visibleMode = urgentCube ? urgencyMode : "quiet";
  perch.dataset.urgency = visibleMode;
  if (!urgentCube || visibleMode === "quiet") return;
  const perchBounds = perch.getBoundingClientRect();
  const cubeBounds = urgentCube.getBoundingClientRect();
  const x = cubeBounds.left + cubeBounds.width / 2 - perchBounds.left;
  const y = cubeBounds.top + cubeBounds.height / 2 - perchBounds.top;
  [urgentPointer, urgentFlag].forEach((cue) => {
    cue.style.setProperty("--cue-x", `${x}px`);
    cue.style.setProperty("--cue-y", `${y}px`);
  });
}

function closeDockPicker() {
  movePickerOpen = false;
  updatePrototypeControls();
}

function travelFrames(dx, dy, from, to) {
  const frame = (x, y, rotation, offset) => ({
    translate: `${x}px ${y}px`,
    rotate: `${rotation}deg`,
    offset,
  });
  if (to === "bottom") {
    return [frame(dx, dy, 0, 0), frame(dx, 0, -2, .46), frame(dx * .48, 0, 2, .72), frame(0, 0, 0, 1)];
  }
  if (from === "bottom") {
    return [frame(dx, dy, 0, 0), frame(0, dy, 2, .48), frame(0, dy * .45, -2, .72), frame(0, 0, 0, 1)];
  }
  if (to === "top") {
    return [frame(dx, dy, 0, 0), frame(dx, 0, -2, .5), frame(dx * .45, 0, 2, .74), frame(0, 0, 0, 1)];
  }
  if (from === "top") {
    return [frame(dx, dy, 0, 0), frame(0, dy, 2, .5), frame(0, dy * .45, -2, .74), frame(0, 0, 0, 1)];
  }
  return [frame(dx, dy, 0, 0), frame(dx * .68, dy * .55 + 20, -2, .36), frame(dx * .32, dy * .25 + 12, 2, .7), frame(0, 0, 0, 1)];
}

async function movePerch(nextPlacement) {
  if (isRelocating) return;
  if (nextPlacement === placement) {
    closeDockPicker();
    showToast(`Perch is already at the ${placementLabels[placement]}`);
    return;
  }
  isRelocating = true;
  perch.classList.add("relocating");
  const previousPlacement = placement;
  collapse();
  const oldBounds = perch.getBoundingClientRect();
  placement = nextPlacement;
  perch.dataset.placement = placement;
  closeDockPicker();
  const newBounds = perch.getBoundingClientRect();
  const dx = oldBounds.left - newBounds.left;
  const dy = oldBounds.top - newBounds.top;
  const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  if (!reducedMotion) {
    const playful = travelStyle === "playful";
    perch.classList.toggle("traveling-playful", playful);
    const frames = playful
      ? travelFrames(dx, dy, previousPlacement, placement)
      : [{ translate: `${dx}px ${dy}px` }, { translate: "0px 0px" }];
    travelAnimation = perch.animate(frames, {
      duration: playful ? 1450 : 620,
      easing: playful ? "cubic-bezier(.45,.05,.2,1)" : "cubic-bezier(.2,.8,.2,1)",
      fill: "both",
    });
    const currentAnimation = travelAnimation;
    try { await currentAnimation.finished; } catch { /* a reset may cancel travel */ }
    if (travelAnimation !== currentAnimation) return;
    currentAnimation.cancel();
    travelAnimation = null;
    perch.classList.remove("traveling-playful");
  }
  isRelocating = false;
  perch.classList.remove("relocating");
  updateUrgencyCue();
  showToast(`Perch moved to the ${placementLabels[placement]}`);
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

function byMostRecent(a, b) {
  return a.lastUsedMinutes - b.lastUsedMinutes;
}

function railSessions() {
  return sessions.filter((session) => session.pinned || (!session.closed && session.lastUsedMinutes < 1_440));
}

function lensFor(session) {
  if (session.needsAction) return "needs";
  if (session.state === "problem") return "problems";
  if (session.state === "working") return "working";
  return "other";
}

function matchesStatusLens(session) {
  return statusLens === "all" || lensFor(session) === statusLens;
}

function linkSession(id, linked) {
  document.querySelectorAll(`[data-session-id="${CSS.escape(id)}"]`).forEach((element) => {
    element.classList.toggle("linked", linked);
  });
}

function renderRail() {
  cubeList.innerHTML = railSessions().map((session) => `
    <button class="cube ${session.state}${session.pinned ? " pinned" : ""}${mode === "overview" && overviewStyle === "aligned" && !matchesStatusLens(session) ? " lens-dim" : ""}" type="button" data-session-id="${escapeHTML(session.id)}"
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
    button.addEventListener("pointerenter", () => linkSession(button.dataset.sessionId, true));
    button.addEventListener("pointerleave", () => linkSession(button.dataset.sessionId, false));
    button.addEventListener("focus", () => linkSession(button.dataset.sessionId, true));
    button.addEventListener("blur", () => linkSession(button.dataset.sessionId, false));
  });
  requestAnimationFrame(updateUrgencyCue);
}

function row(session) {
  return `
    <button class="session-row${session.closed ? " closed" : ""}${session.pinned ? " pinned" : ""}" type="button" data-session-id="${escapeHTML(session.id)}">
      <span class="row-glyph ${session.state}" aria-hidden="true">${brandMark(session)}</span>
      <span class="row-main">
        <span class="row-titleline"><span class="row-title">${escapeHTML(session.name)}</span><span class="row-agent">${escapeHTML(session.agent)}</span>${session.pinned ? '<span class="row-pin">Pinned</span>' : ""}</span>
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

function wireSessionRows(origin) {
  surface.querySelectorAll(".session-row").forEach((button) => {
    button.addEventListener("click", () => showDetail(button.dataset.sessionId, { origin }));
  });
}

function alignedRow(session) {
  return `
    <button class="aligned-session-row ${session.state}${session.pinned ? " pinned" : ""}${matchesStatusLens(session) ? "" : " lens-dim"}" type="button" data-session-id="${escapeHTML(session.id)}">
      <span class="aligned-row-main">
        <span class="aligned-titleline"><strong>${escapeHTML(session.name)}</strong><span>${escapeHTML(session.agent)}</span>${session.pinned ? '<i>◆</i>' : ""}</span>
        <span class="aligned-summary">${escapeHTML(session.summary)}</span>
      </span>
      <span class="aligned-row-tail"><strong class="aligned-status ${session.state}">${escapeHTML(session.status)}</strong><span>${escapeHTML(session.age)}</span></span>
    </button>
  `;
}

function renderAlignedOverview() {
  const visible = railSessions();
  const workingCount = visible.filter((session) => session.state === "working").length;
  const needsCount = visible.filter((session) => session.needsAction).length;
  const problemCount = visible.filter((session) => session.state === "problem").length;
  const recentlyClosed = sessions
    .filter((session) => session.closed && !session.pinned && session.lastUsedMinutes < 1_440)
    .sort(byMostRecent)
    .slice(0, 2);
  const lensButton = (lens, label, count) => `<button class="lens-button ${lens}" type="button" data-lens="${lens}" aria-pressed="${statusLens === lens}"><i></i>${count} ${label}</button>`;
  surface.innerHTML = `
    <div class="aligned-overview">
      <div class="aligned-header">
        <button class="aligned-all" type="button" data-lens="all" aria-pressed="${statusLens === "all"}">Sessions</button>
        ${lensButton("working", "working", workingCount)}
        ${lensButton("needs", "need you", needsCount)}
        ${lensButton("problems", "problem", problemCount)}
        <span class="spacer"></span>
        ${pinned ? '<button class="aligned-close" type="button" data-action="collapse" aria-label="Collapse Perch">×</button>' : ""}
      </div>
      <div class="aligned-roster">${visible.map(alignedRow).join("")}</div>
      ${recentlyClosed.length ? `<button class="aligned-history" type="button" data-action="library"><span>Recently closed</span><strong>${recentlyClosed.map((session) => escapeHTML(session.name)).join(" · ")}</strong><i>›</i></button>` : ""}
      <button class="see-all aligned-see-all" type="button" data-action="library"><span><strong>See all sessions</strong><small>${sessions.length} remembered across Claude, Codex, and Amplifier</small></span><span aria-hidden="true">›</span></button>
    </div>
  `;
  wireSessionRows("overview");
  surface.querySelectorAll(".aligned-session-row").forEach((button) => {
    button.addEventListener("pointerenter", () => linkSession(button.dataset.sessionId, true));
    button.addEventListener("pointerleave", () => linkSession(button.dataset.sessionId, false));
    button.addEventListener("focus", () => linkSession(button.dataset.sessionId, true));
    button.addEventListener("blur", () => linkSession(button.dataset.sessionId, false));
  });
  surface.querySelectorAll("[data-lens]").forEach((button) => {
    button.addEventListener("click", () => {
      statusLens = button.dataset.lens;
      render();
    });
  });
  surface.querySelector('[data-action="collapse"]')?.addEventListener("click", collapse);
  surface.querySelectorAll('[data-action="library"]').forEach((button) => button.addEventListener("click", showLibrary));
}

function renderGroupedOverview() {
  const visible = railSessions();
  const pinnedSessions = visible.filter((session) => session.pinned).sort(byMostRecent);
  const ordinary = visible.filter((session) => !session.pinned && !session.closed);
  const needs = ordinary.filter((session) => session.needsAction);
  const problems = ordinary.filter((session) => session.state === "problem");
  const working = ordinary.filter((session) => session.state === "working");
  const ready = ordinary.filter((session) => ["ready", "done"].includes(session.state));
  const recentlyClosed = sessions
    .filter((session) => session.closed && !session.pinned && session.lastUsedMinutes < 1_440)
    .sort(byMostRecent)
    .slice(0, 2);
  const liveCount = sessions.filter((session) => !session.closed).length;
  surface.innerHTML = `
    <div class="surface-header">
      <div class="surface-heading"><h1>Sessions</h1><p>${liveCount} live · ${needs.length ? `${needs.length} needs you` : "nothing needs you"}${problems.length ? ` · ${problems.length} problem` : ""}</p></div>
      <span class="spacer"></span>
      ${pinned ? '<button class="icon-button" type="button" data-action="collapse" aria-label="Collapse Perch">×</button>' : ""}
    </div>
    ${group("Pinned", pinnedSessions)}${group("Needs you", needs)}${group("Problems", problems)}${group("Working", working)}${group("Ready", ready)}${group("Recently closed", recentlyClosed)}
    <button class="see-all" type="button" data-action="library"><span><strong>See all sessions</strong><small>${sessions.length} remembered across Claude, Codex, and Amplifier</small></span><span aria-hidden="true">›</span></button>
  `;
  wireSessionRows("overview");
  surface.querySelector('[data-action="collapse"]')?.addEventListener("click", collapse);
  surface.querySelector('[data-action="library"]').addEventListener("click", showLibrary);
}

function renderOverview() {
  if (overviewStyle === "aligned" && ["right", "left"].includes(placement)) renderAlignedOverview();
  else renderGroupedOverview();
}

function renderLibrary() {
  const query = libraryQuery.trim().toLowerCase();
  const matches = sessions
    .filter((session) => !query || [session.name, session.agent, session.folder, session.summary].some((value) => value.toLowerCase().includes(query)))
    .sort(byMostRecent);
  const pinnedSessions = matches.filter((session) => session.pinned);
  const ordinary = matches.filter((session) => !session.pinned);
  const today = ordinary.filter((session) => session.lastUsedMinutes < 1_440);
  const yesterday = ordinary.filter((session) => session.lastUsedMinutes >= 1_440 && session.lastUsedMinutes < 2_880);
  const previousWeek = ordinary.filter((session) => session.lastUsedMinutes >= 2_880 && session.lastUsedMinutes < 10_080);
  const older = ordinary.filter((session) => session.lastUsedMinutes >= 10_080);
  const groupedRows = `${group("Pinned", pinnedSessions)}${group("Today", today)}${group("Yesterday", yesterday)}${group("Previous 7 days", previousWeek)}${group("Older", older)}`;
  surface.innerHTML = `
    <div class="surface-header library-header">
      <button class="icon-button" type="button" data-action="back" aria-label="Back to current sessions">←</button>
      <div class="surface-heading"><h1>All Sessions</h1><p>Sorted by when you last used them</p></div>
      <span class="spacer"></span>
      <button class="icon-button" type="button" data-action="collapse" aria-label="Collapse Perch">×</button>
    </div>
    <label class="library-search"><span aria-hidden="true">⌕</span><input type="search" id="librarySearch" placeholder="Search sessions, agents, or folders" value="${escapeHTML(libraryQuery)}" autocomplete="off" /></label>
    <div class="library-scroll">${groupedRows || '<div class="library-empty"><strong>No matching sessions</strong><span>Try another project, agent, or folder.</span></div>'}</div>
  `;
  wireSessionRows("library");
  surface.querySelector('[data-action="back"]').addEventListener("click", () => showOverview({ pin: true }));
  surface.querySelector('[data-action="collapse"]').addEventListener("click", collapse);
  const search = surface.querySelector("#librarySearch");
  search.addEventListener("input", (event) => {
    libraryQuery = event.target.value;
    renderLibrary();
    requestAnimationFrame(() => {
      const nextSearch = surface.querySelector("#librarySearch");
      nextSearch.focus();
      nextSearch.setSelectionRange(nextSearch.value.length, nextSearch.value.length);
    });
  });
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
  const primaryLabel = session.closed
    ? (session.resumable ? "Resume session" : "Session unavailable")
    : "Open session";
  const activityLabel = session.age === "now"
    ? (session.closed ? "used now" : "updated now")
    : `${session.closed ? "last used" : "updated"} ${session.age}`;
  surface.innerHTML = `
    <div class="surface-header"><button class="icon-button" type="button" data-action="back" aria-label="Back to ${detailOrigin === "library" ? "all" : "current"} sessions">←</button><span class="spacer"></span><button class="icon-button" type="button" data-action="collapse" aria-label="Collapse Perch">×</button></div>
    <section class="detail" aria-label="${escapeHTML(session.name)} session details">
      <div><div class="detail-title-row"><h1>${escapeHTML(session.name)}</h1><button class="rename-trigger" type="button" data-action="rename">Rename</button><button class="pin-action${session.pinned ? " active" : ""}" type="button" data-action="pin">${session.pinned ? "◆ Pinned" : "◇ Pin to top"}</button></div><div class="detail-meta"><span class="agent-chip">${brandMark(session)}${escapeHTML(session.agent)}</span><span class="folder">${escapeHTML(session.folder)}</span></div></div>
      <div class="status-card${session.closed ? " closed" : ""}"><div class="status-line"><span class="status-dot ${session.state}" aria-hidden="true"></span><span class="status-label">${escapeHTML(session.status)}</span><span class="status-age">${escapeHTML(activityLabel)}</span></div><p class="detail-summary">${escapeHTML(session.summary)}</p></div>
      <div class="detail-actions"><button class="primary" type="button" data-action="open"${session.closed && !session.resumable ? " disabled" : ""}>${primaryLabel}</button>${session.needsAction ? '<button class="secondary" type="button" data-action="snooze">Snooze 15m</button>' : ""}<span class="shortcut">esc to close</span></div>
      ${session.closed ? `<p class="resume-note">${session.resumable ? `Reopens this exact ${escapeHTML(session.agent)} conversation in its original folder.` : "The underlying tool removed this transcript, so Perch can only preserve its history."}</p>` : ""}
    </section>`;
  surface.querySelector('[data-action="back"]').addEventListener("click", returnFromDetail);
  surface.querySelector('[data-action="collapse"]').addEventListener("click", collapse);
  surface.querySelector('[data-action="pin"]').addEventListener("click", () => {
    session.pinned = !session.pinned;
    render();
    showToast(session.pinned ? `${session.name} pinned to the top` : `${session.name} unpinned`);
  });
  surface.querySelector('[data-action="rename"]').addEventListener("click", () => { editingName = true; render(); });
  surface.querySelector('[data-action="open"]:not([disabled])')?.addEventListener("click", () => {
    if (session.closed) {
      session.closed = false;
      session.state = "working";
      session.status = "Resuming";
      session.summary = `Reopening the saved ${session.agent} conversation in ${session.folder}.`;
      session.age = "now";
      session.lastUsedMinutes = 0;
      showToast(`Resuming ${session.name} in a new terminal tab…`);
    } else {
      showToast(`Opening ${session.name}…`);
    }
    renderRail();
    window.setTimeout(collapse, 520);
  });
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

function returnFromDetail() {
  selectedID = null;
  editingName = false;
  mode = detailOrigin;
  pinned = true;
  render();
}

function render() {
  perch.dataset.mode = mode;
  perch.dataset.placement = placement;
  eyes.classList.toggle("attention", sessions.some((session) => session.needsAction));
  renderRail();
  if (mode === "overview") renderOverview();
  if (mode === "library") renderLibrary();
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
}
function showLibrary() {
  window.clearTimeout(collapseTimer);
  mode = "library";
  pinned = true;
  selectedID = null;
  editingName = false;
  render();
}
function showDetail(id, { origin = mode === "library" ? "library" : "overview" } = {}) {
  window.clearTimeout(collapseTimer);
  selectedID = id;
  detailOrigin = origin;
  mode = "detail";
  pinned = true;
  editingName = false;
  render();
}
function collapse() {
  window.clearTimeout(collapseTimer);
  mode = "collapsed";
  pinned = false;
  selectedID = null;
  editingName = false;
  detailOrigin = "overview";
  libraryQuery = "";
  render();
}
function showToast(message) {
  window.clearTimeout(toastTimer);
  toast.textContent = message;
  toast.classList.add("visible");
  toastTimer = window.setTimeout(() => toast.classList.remove("visible"), 1800);
}

perch.addEventListener("mouseenter", () => {
  if (isRelocating) return;
  if (!pinned && mode === "collapsed") showOverview();
  window.clearTimeout(collapseTimer);
});
perch.addEventListener("mouseleave", () => { if (!pinned) collapseTimer = window.setTimeout(collapse, 320); });
eyes.addEventListener("click", (event) => {
  event.stopPropagation();
  if (mode === "collapsed") showOverview({ pin: true });
  else if (!pinned) { pinned = true; render(); }
  else collapse();
});
document.addEventListener("pointermove", (event) => {
  if (pointerFrame || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  pointerFrame = requestAnimationFrame(() => {
    const bounds = eyes.getBoundingClientRect();
    const centerX = bounds.left + bounds.width / 2;
    const centerY = bounds.top + bounds.height / 2;
    const dx = event.clientX - centerX;
    const dy = event.clientY - centerY;
    cursorNear = (dx * dx + dy * dy) < 400 * 400;
    if (cursorNear) {
      const x = Math.max(-2.2, Math.min(2.2, dx / 40));
      const y = Math.max(-2.2, Math.min(2.2, dy / 40));
      eyes.style.setProperty("--pupil-x", `${x}px`);
      eyes.style.setProperty("--pupil-y", `${y}px`);
    }
    pointerFrame = null;
  });
});
document.addEventListener("pointerleave", () => { cursorNear = false; });
document.addEventListener("pointerdown", (event) => {
  if (movePickerOpen && !dockPicker.contains(event.target) && event.target !== moveButton) closeDockPicker();
  if (pinned && !perch.contains(event.target)) collapse();
});
document.addEventListener("keydown", (event) => {
  if (event.key !== "Escape") return;
  if (movePickerOpen) closeDockPicker();
  else if (mode !== "collapsed") collapse();
});
window.addEventListener("resize", () => requestAnimationFrame(updateUrgencyCue));

urgencyButton.addEventListener("click", () => {
  urgencyMode = urgencyModes[(urgencyModes.indexOf(urgencyMode) + 1) % urgencyModes.length];
  updatePrototypeControls();
  updateUrgencyCue();
  showToast(urgencyMode === "quiet" ? "Urgency character is off" : `${titleCase(urgencyMode)} cue preview`);
});
travelButton.addEventListener("click", () => {
  travelStyle = travelStyles[(travelStyles.indexOf(travelStyle) + 1) % travelStyles.length];
  updatePrototypeControls();
  showToast(travelStyle === "playful" ? "Playful travel enabled" : "Clean glide enabled");
});
overviewButton.addEventListener("click", () => {
  overviewStyle = overviewStyle === "aligned" ? "grouped" : "aligned";
  statusLens = "all";
  updatePrototypeControls();
  if (mode === "overview") render();
  else showOverview({ pin: true });
});
moveButton.addEventListener("click", () => {
  movePickerOpen = !movePickerOpen;
  updatePrototypeControls();
  if (movePickerOpen) showToast("Choose where Perch should dock");
});
dockPicker.querySelectorAll("[data-placement]").forEach((button) => {
  button.addEventListener("click", () => movePerch(button.dataset.placement));
});
resetButton.addEventListener("click", () => {
  travelAnimation?.cancel();
  travelAnimation = null;
  isRelocating = false;
  perch.classList.remove("traveling-playful", "relocating");
  sessions = initialSessions.map((session) => ({ ...session }));
  placement = "right";
  urgencyMode = "quiet";
  travelStyle = "glide";
  overviewStyle = "aligned";
  statusLens = "all";
  movePickerOpen = false;
  collapse();
  updatePrototypeControls();
  showToast("Prototype reset");
});
render();
updatePrototypeControls();
scheduleBlink();
scheduleSaccade();
