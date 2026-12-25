import Foundation

/// The web dashboard served by the app (GET /). Same features as the iOS dashboard.
enum WebDashboard {
    static let html = #"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Cloud Phone · Server Dashboard</title>
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body { margin: 0; background: #0b0e14; color: #fff; font: 15px -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
  .wrap { max-width: 920px; margin: 0 auto; padding: 18px 14px 60px; }
  .top { display: flex; align-items: center; justify-content: space-between; margin-bottom: 14px; }
  .brand { display: flex; align-items: center; gap: 12px; }
  .logo { width: 40px; height: 40px; border-radius: 11px; background: rgba(59,130,246,.18); color: #3b82f6; display: flex; align-items: center; justify-content: center; font-weight: 700; }
  .title { font-weight: 700; font-size: 18px; }
  .sub { color: #9ca8bd; font-size: 12px; }
  .mono { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
  .pill { padding: 5px 11px; border-radius: 999px; font-size: 12px; font-weight: 700; background: #232a38; color: #9ca8bd; }
  .pill.running { background: rgba(41,199,140,.16); color: #29c78c; }
  .pill.starting, .pill.stopping { background: rgba(245,174,51,.16); color: #f5ae33; }
  .card { background: #151a24; border: 1px solid rgba(255,255,255,.07); border-radius: 16px; padding: 14px; margin-bottom: 12px; }
  .row { display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap; }
  .label { font-size: 12px; font-weight: 700; color: #9ca8bd; text-transform: uppercase; letter-spacing: .04em; }
  .big { font-size: 22px; font-weight: 700; margin-top: 4px; }
  .btns { display: flex; gap: 8px; flex-wrap: wrap; }
  .btn { border: 0; border-radius: 10px; padding: 10px 16px; font-weight: 700; font-size: 14px; color: #fff; cursor: pointer; }
  .btn.green { background: #29c78c; }
  .btn.red { background: #ef6666; }
  .btn.blue { background: #3b82f6; }
  .btn.ghost { background: #232a38; color: #c7d0de; }
  .btn:disabled { opacity: .45; cursor: default; }
  .mini { background: #232a38; color: #9cc4ff; border: 0; border-radius: 8px; padding: 6px 10px; font-size: 12px; font-weight: 600; cursor: pointer; }
  .banner { margin-top: 10px; padding: 9px 11px; border-radius: 10px; font-size: 13px; background: rgba(245,174,51,.14); color: #f5ae33; }
  .hidden { display: none; }
  .joinRow { display: flex; align-items: center; justify-content: space-between; gap: 10px; background: #1c2330; border-radius: 10px; padding: 9px 11px; margin-top: 8px; }
  .joinRow .k { font-size: 11px; color: #9ca8bd; }
  .joinRow .v { font-family: ui-monospace, Menlo, monospace; font-weight: 600; font-size: 13px; word-break: break-all; }
  .tiles { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; margin-top: 10px; }
  @media (min-width: 640px) { .tiles { grid-template-columns: repeat(4, minmax(0, 1fr)); } }
  .tile { background: #0d1119; border-radius: 12px; padding: 10px; }
  .tile .val { font-weight: 700; font-size: 14px; margin: 3px 0; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .tile .sub { margin-top: 2px; }
  .spark { width: 100%; height: 30px; display: block; margin-top: 4px; }
  .bar { height: 8px; background: #232a38; border-radius: 99px; overflow: hidden; margin-top: 6px; }
  .bar > div { height: 100%; background: #f5ae33; }
  .console { background: #05070c; border: 1px solid rgba(255,255,255,.05); border-radius: 12px; padding: 10px; font: 11.5px ui-monospace, Menlo, monospace; height: 280px; overflow-y: auto; white-space: pre-wrap; word-break: break-word; margin-top: 8px; }
  .k-info { color: #c7c7c7; } .k-warn { color: #f5ae33; } .k-err { color: #ef6666; } .k-cmd { color: #5cc7fa; } .k-sys { color: #8f8cfa; } .k-join { color: #29c78c; font-weight: 700; }
  .cmdrow { display: flex; gap: 8px; align-items: center; margin-top: 8px; }
  .cmdrow .prompt { color: #29c78c; font-family: ui-monospace, Menlo, monospace; font-weight: 700; }
  .cmdrow input { flex: 1; background: #1c2330; border: 0; border-radius: 10px; padding: 10px; color: #fff; font: 13px ui-monospace, Menlo, monospace; }
  .players { margin-top: 8px; display: flex; flex-direction: column; gap: 6px; }
  .playerRow { display: flex; align-items: center; gap: 10px; background: #1c2330; border-radius: 10px; padding: 8px 10px; }
  .avatar { width: 26px; height: 26px; border-radius: 99px; background: rgba(59,130,246,.35); display: flex; align-items: center; justify-content: center; font-size: 12px; font-weight: 700; }
  .grid2 { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px; margin-top: 10px; }
  @media (max-width: 560px) { .grid2 { grid-template-columns: 1fr; } }
  label.field { display: flex; flex-direction: column; gap: 5px; font-size: 12px; color: #9ca8bd; }
  input, select, textarea { background: #1c2330; border: 1px solid rgba(255,255,255,.08); color: #fff; border-radius: 9px; padding: 8px 10px; font-size: 14px; }
  input[type=checkbox] { width: 17px; height: 17px; accent-color: #29c78c; }
  .check { display: flex; align-items: center; gap: 9px; font-size: 14px; padding: 6px 0; }
  .fileList { margin-top: 10px; display: flex; flex-direction: column; gap: 6px; }
  .fileRow { display: flex; align-items: center; gap: 8px; background: #1c2330; border-radius: 10px; padding: 8px 10px; }
  .fileRow .name { flex: 1; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; cursor: pointer; }
  .fileRow .folder { color: #7fb2ff; }
  .editorBox { margin-top: 12px; }
  textarea#editor { width: 100%; min-height: 280px; font: 12.5px ui-monospace, Menlo, monospace; margin-top: 8px; resize: vertical; }
  .ok { color: #29c78c; } .err { color: #ef6666; }
  .footer { margin-top: 16px; display: flex; gap: 8px; flex-wrap: wrap; }
</style>
</head>
<body>
<div class="wrap">
  <header class="top">
    <div class="brand">
      <div class="logo">CP</div>
      <div>
        <div class="title">Cloud Phone</div>
        <div class="sub" id="motd">Minecraft server dashboard</div>
      </div>
    </div>
    <div class="pill" id="statePill">…</div>
  </header>

  <div id="toast" class="banner hidden"></div>

  <section class="card">
    <div class="row">
      <div>
        <div class="label">Status</div>
        <div class="big" id="stateText">Loading…</div>
        <div class="sub" id="uptime"></div>
      </div>
      <div class="btns">
        <button id="startBtn" class="btn green" onclick="post('/api/start')">Start server</button>
        <button id="stopBtn" class="btn red" onclick="post('/api/stop')">Stop server</button>
        <button class="btn ghost" onclick="post('/api/restart')">Restart</button>
      </div>
    </div>
    <div id="restartBanner" class="banner hidden">Restart needed to apply your changes.</div>
    <div id="attemptBanner" class="banner hidden"></div>
    <div id="installBanner" class="banner hidden"></div>
  </section>

  <section class="card">
    <div class="label">Join addresses</div>
    <div id="joinList"></div>
    <div class="sub" style="margin-top:8px">Addresses change whenever a tunnel reopens; they update here automatically.</div>
  </section>

  <section class="card">
    <div class="row"><div class="label">Performance</div><div class="sub">live · cloud phone</div></div>
    <div class="tiles" id="perfTiles"></div>
    <div id="storageLine" class="sub" style="margin-top:10px"></div>
    <div class="bar"><div id="storageBar" style="width:0%"></div></div>
  </section>

  <section class="card">
    <div class="row"><div class="label">Console</div><button class="mini" onclick="clearConsole()">Clear</button></div>
    <div id="console" class="console"></div>
    <form class="cmdrow" onsubmit="sendCommand(event)">
      <span class="prompt">&gt;</span>
      <input id="cmd" autocomplete="off" placeholder="Type a command…">
      <button class="btn blue" type="submit">Send</button>
    </form>
  </section>

  <section class="card">
    <div class="row"><div class="label">Players</div><div class="sub" id="playerCount"></div></div>
    <div id="players" class="players"></div>
  </section>

  <section class="card">
    <div class="label">Features</div>
    <label class="check"><input type="checkbox" id="t-crossPlay" onchange="toggleFeature('crossPlay', this.checked)"> Bedrock cross-play (Geyser + Floodgate)</label>
    <label class="check"><input type="checkbox" id="t-versionCompat" onchange="toggleFeature('versionCompat', this.checked)"> Join from any Minecraft version (ViaVersion + ViaBackwards)</label>
    <label class="check"><input type="checkbox" id="t-keepAlive" onchange="toggleFeature('keepAlive', this.checked)"> Keep server alive (auto-restart, resume on return)</label>
    <label class="check"><input type="checkbox" id="t-tunnel" onchange="toggleFeature('tunnel', this.checked)"> Public tunnels (joinable from anywhere)</label>
    <div class="row" style="margin-top:8px">
      <label class="field" style="flex:1">Bedrock UDP port
        <input type="number" id="bedrockPort" min="1024" max="65535" onchange="setBedrockPort(this.value)">
      </label>
    </div>
  </section>

  <section class="card">
    <div class="row"><div class="label">Settings · server.properties</div><button class="mini" onclick="populateSettings()">Reload</button></div>
    <div class="grid2">
      <label class="field">Server name (MOTD)<input id="f-motd"></label>
      <label class="field">Seed<input id="f-seed"></label>
      <label class="field">Difficulty
        <select id="f-difficulty">
          <option value="peaceful">Peaceful</option><option value="easy">Easy</option>
          <option value="normal">Normal</option><option value="hard">Hard</option>
        </select>
      </label>
      <label class="field">Game mode
        <select id="f-gamemode">
          <option value="survival">Survival</option><option value="creative">Creative</option>
          <option value="adventure">Adventure</option><option value="spectator">Spectator</option>
        </select>
      </label>
      <label class="field">Max players<input id="f-maxPlayers" type="number" min="1" max="500"></label>
      <label class="field">View distance (chunks)<input id="f-viewDistance" type="number" min="3" max="32"></label>
      <label class="field">Server port<input id="f-port" type="number" min="1024" max="65535"></label>
      <div>
        <label class="check"><input type="checkbox" id="f-onlineMode"> Online mode (Mojang auth)</label>
        <label class="check"><input type="checkbox" id="f-pvp"> PvP</label>
        <label class="check"><input type="checkbox" id="f-whiteList"> White-list</label>
      </div>
    </div>
    <div class="footer"><button class="btn blue" onclick="saveSettings()">Save settings</button></div>
  </section>

  <section class="card">
    <div class="row">
      <div class="label">Files <span id="filePath" class="sub mono"></span></div>
      <div class="btns">
        <button class="mini" onclick="filesUp()">Up</button>
        <button class="mini" onclick="newFile()">New file</button>
        <button class="mini" onclick="newFolder()">New folder</button>
      </div>
    </div>
    <div id="fileList" class="fileList"></div>
    <div id="editorBox" class="editorBox hidden">
      <div class="row">
        <div class="label mono" id="editorName"></div>
        <div class="btns">
          <button class="mini" onclick="saveEditor()">Save</button>
          <button class="mini" onclick="closeEditor()">Close</button>
        </div>
      </div>
      <textarea id="editor" spellcheck="false"></textarea>
    </div>
  </section>

  <div class="sub">Cloud Phone web dashboard · served from the cloud phone through its Pinggy tunnel.</div>
</div>

<script>
var S = null;
var settingsPopulated = false;
var currentDir = "";
var openFile = null;

function esc(t) {
  return String(t).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}
function toast(msg, ok) {
  var el = document.getElementById("toast");
  el.textContent = msg;
  el.className = "banner" + (ok ? " ok" : " err");
  el.style.color = ok ? "#29c78c" : "#ef6666";
  el.style.background = ok ? "rgba(41,199,140,.14)" : "rgba(239,102,102,.14)";
  setTimeout(function() { el.className = "banner hidden"; }, 3500);
}
function fmtBytes(v) {
  v = Number(v) || 0;
  if (v >= 1073741824) return (v / 1073741824).toFixed(1) + " GB";
  if (v >= 1048576) return (v / 1048576).toFixed(0) + " MB";
  if (v >= 1024) return (v / 1024).toFixed(0) + " KB";
  return v + " B";
}
function fmtRate(v) {
  v = Number(v) || 0;
  if (v >= 1048576) return (v / 1048576).toFixed(1) + " MB/s";
  if (v >= 1024) return (v / 1024).toFixed(0) + " KB/s";
  return v.toFixed(0) + " B/s";
}
function fmtUptime(s) {
  s = Math.max(0, s | 0);
  var h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), sec = s % 60;
  if (h > 0) return h + "h " + String(m).padStart(2, "0") + "m " + String(sec).padStart(2, "0") + "s";
  if (m > 0) return m + "m " + String(sec).padStart(2, "0") + "s";
  return sec + "s";
}
function spark(vals, color, fixedMax) {
  if (!vals || vals.length < 2) return "";
  var top = fixedMax || Math.max.apply(null, vals.concat([1])) * 1.15;
  var pts = vals.map(function(v, i) {
    var x = (i / (vals.length - 1)) * 100;
    var y = 29 - Math.min(1, Math.max(0, v / top)) * 27 - 1;
    return x.toFixed(1) + "," + y.toFixed(1);
  }).join(" ");
  return '<svg class="spark" viewBox="0 0 100 30" preserveAspectRatio="none"><polyline points="' + pts +
    '" fill="none" stroke="' + color + '" stroke-width="1.6" stroke-linejoin="round" stroke-linecap="round"/></svg>';
}

async function api(path, options) {
  var r = await fetch(path, options);
  var text = await r.text();
  try { return JSON.parse(text); } catch (e) { return { ok: r.ok, raw: text }; }
}
async function post(path, body) {
  var res = await api(path, { method: "POST", headers: { "Content-Type": "application/json" }, body: body ? JSON.stringify(body) : "{}" });
  if (res && res.ok === false) toast(res.error || "Request failed", false);
  load();
  return res;
}

async function load() {
  try {
    var res = await fetch("/api/state", { cache: "no-store" });
    S = await res.json();
    render();
  } catch (e) {
    document.getElementById("statePill").textContent = "offline";
  }
}

var lastConsoleText = "";
function render() {
  if (!S) return;
  var st = S.state;
  var pill = document.getElementById("statePill");
  pill.textContent = st.charAt(0).toUpperCase() + st.slice(1);
  pill.className = "pill " + st;
  document.getElementById("motd").textContent = S.motd || "Minecraft server dashboard";
  document.getElementById("stateText").textContent = "Paper " + (S.paperVersion || "") + " · " + pill.textContent;
  document.getElementById("uptime").textContent = S.uptime != null ? ("up " + fmtUptime(S.uptime)) : (S.isInstalling ? (S.installTitle || "Installing…") : "");
  document.getElementById("startBtn").style.display = st === "stopped" ? "" : "none";
  document.getElementById("stopBtn").style.display = st === "stopped" ? "none" : "";
  document.getElementById("restartBanner").className = S.restartRequired ? "banner" : "banner hidden";
  var ab = document.getElementById("attemptBanner");
  if (S.restartAttempts > 0) { ab.textContent = "Auto-restart attempt " + S.restartAttempts; ab.className = "banner"; } else { ab.className = "banner hidden"; }
  var ib = document.getElementById("installBanner");
  if (S.isInstalling) { ib.textContent = (S.installTitle || "Installing…") + (S.installFraction != null ? " · " + Math.round(S.installFraction * 100) + "%" : ""); ib.className = "banner"; }
  else if (S.installError) { ib.textContent = "Setup failed: " + S.installError; ib.className = "banner err"; ib.style.color = "#ef6666"; }
  else { ib.className = "banner hidden"; }

  // Join addresses
  var rows = [];
  var javaAddr = S.tunnel || (S.localIP ? S.localIP + ":" + S.javaPort : null);
  if (javaAddr) rows.push(["Java (tunnel)" + (S.tunnel ? "" : " · local only"), javaAddr]);
  if (S.bedrockTunnel) rows.push(["Bedrock (UDP tunnel)", S.bedrockTunnel]);
  if (S.webUrl) rows.push(["This dashboard", S.webUrl]);
  document.getElementById("joinList").innerHTML = rows.map(function(r) {
    return '<div class="joinRow"><div><div class="k">' + esc(r[0]) + '</div><div class="v">' + esc(r[1]) +
      '</div></div><button class="mini" onclick="copyText(\'' + esc(r[1]) + '\')">Copy</button></div>';
  }).join("") || '<div class="sub">Waiting for the tunnel address…</div>';

  // Performance
  var p = S.performance || {};
  var netMax = Math.max.apply(null, (p.downHistory || [0]).concat(p.upHistory || [0]).concat([1024]));
  var tiles = [
    ["CPU", Math.round((p.cpu || 0) * 100) + "%", (p.cores || 0) + " cores · host Mac", "#3b82f6", spark(p.cpuHistory, "#3b82f6", 1)],
    ["Server CPU", Math.round((p.serverCpu || 0) * 100) + "%", "Minecraft process", "#5cc7fa", spark(p.serverCpuHistory, "#5cc7fa", 1)],
    ["RAM", fmtBytes(p.ramUsed) + " / " + fmtBytes(p.ramTotal), fmtBytes(Math.max(0, (p.ramTotal || 0) - (p.ramUsed || 0))) + " free", "#8f8cfa", spark(p.ramHistory, "#8f8cfa", 1)],
    ["Server RAM", fmtBytes(p.serverRss), "max heap 1.5 GB", "#29c78c", spark(p.serverRssHistory, "#29c78c", 1)],
    ["Network ↓", fmtRate(p.netDown), "download", "#29c78c", spark(p.downHistory, "#29c78c", netMax * 1.15)],
    ["Network ↑", fmtRate(p.netUp), "upload", "#f5ae33", spark(p.upHistory, "#f5ae33", netMax * 1.15)]
  ];
  document.getElementById("perfTiles").innerHTML = tiles.map(function(t) {
    return '<div class="tile"><div style="color:' + t[3] + ';font-size:11px;font-weight:700">' + t[0] +
      '</div><div class="val">' + esc(t[1]) + '</div>' + t[4] + '<div class="sub">' + esc(t[2]) + '</div></div>';
  }).join("");
  var used = Math.max(0, (p.storageTotal || 0) - (p.storageFree || 0));
  var frac = (p.storageTotal || 0) > 0 ? used / p.storageTotal : 0;
  document.getElementById("storageLine").textContent = "Storage: " + fmtBytes(used) + " used · " + fmtBytes(p.storageFree) +
    " free of " + fmtBytes(p.storageTotal) + " · server app data " + fmtBytes(p.appData);
  document.getElementById("storageBar").style.width = Math.round(frac * 100) + "%";

  // Console
  var con = document.getElementById("console");
  var stick = con.scrollTop + con.clientHeight >= con.scrollHeight - 30;
  var lines = S.console || [];
  var html = lines.map(function(l) { return '<div class="k-' + l.k + '">' + esc(l.t) + "</div>"; }).join("");
  if (html !== lastConsoleText) {
    con.innerHTML = html || '<span class="sub">Console output appears here.</span>';
    lastConsoleText = html;
    if (stick) con.scrollTop = con.scrollHeight;
  }

  // Players
  var players = S.players || [];
  document.getElementById("playerCount").textContent = players.length + " online";
  document.getElementById("players").innerHTML = players.length
    ? players.map(function(name) {
        return '<div class="playerRow"><div class="avatar">' + esc(name.charAt(0).toUpperCase()) + '</div><div style="flex:1">' + esc(name) +
          '</div><button class="mini" onclick="playerAction(\'' + esc(name) + '\',\'op\')">OP</button>' +
          '<button class="mini" onclick="playerAction(\'' + esc(name) + '\',\'kick\')">Kick</button>' +
          '<button class="mini" onclick="playerAction(\'' + esc(name) + '\',\'ban\')">Ban</button></div>';
      }).join("")
    : '<div class="sub">' + (st === "running" ? "No players online yet." : "Start the server to see who joins.") + "</div>";

  // Toggles
  document.getElementById("t-crossPlay").checked = !!S.crossPlay;
  document.getElementById("t-versionCompat").checked = !!S.versionCompat;
  document.getElementById("t-keepAlive").checked = !!S.keepAlive;
  document.getElementById("t-tunnel").checked = !!S.tunnelEnabled;
  if (document.activeElement !== document.getElementById("bedrockPort")) {
    document.getElementById("bedrockPort").value = S.bedrockPort;
  }

  if (!settingsPopulated) populateSettings();
}

function populateSettings() {
  if (!S || !S.settings) return;
  settingsPopulated = true;
  var s = S.settings;
  document.getElementById("f-motd").value = s.motd || "";
  document.getElementById("f-seed").value = s.seed || "";
  document.getElementById("f-difficulty").value = s.difficulty || "easy";
  document.getElementById("f-gamemode").value = s.gamemode || "survival";
  document.getElementById("f-maxPlayers").value = s.maxPlayers || 20;
  document.getElementById("f-viewDistance").value = s.viewDistance || 10;
  document.getElementById("f-port").value = s.port || 25565;
  document.getElementById("f-onlineMode").checked = !!s.onlineMode;
  document.getElementById("f-pvp").checked = !!s.pvp;
  document.getElementById("f-whiteList").checked = !!s.whiteList;
}

function copyText(t) {
  if (navigator.clipboard) { navigator.clipboard.writeText(t); toast("Copied " + t, true); }
  else { prompt("Copy:", t); }
}

async function sendCommand(ev) {
  ev.preventDefault();
  var input = document.getElementById("cmd");
  var cmd = input.value.trim();
  if (!cmd) return;
  input.value = "";
  await post("/api/command", { command: cmd });
}

async function clearConsole() {
  await post("/api/command", { command: "list" });
  toast("Sent list — this console keeps the last lines from the server.", true);
}

async function playerAction(name, action) {
  await post("/api/player", { name: name, action: action });
}

async function toggleFeature(name, value) {
  await post("/api/toggle", { name: name, value: value });
}

async function setBedrockPort(v) {
  var port = parseInt(v, 10);
  if (!port) return;
  await post("/api/toggle", { name: "bedrockPort", value: port });
}

async function saveSettings() {
  var body = {
    motd: document.getElementById("f-motd").value,
    seed: document.getElementById("f-seed").value,
    difficulty: document.getElementById("f-difficulty").value,
    gamemode: document.getElementById("f-gamemode").value,
    maxPlayers: parseInt(document.getElementById("f-maxPlayers").value, 10),
    viewDistance: parseInt(document.getElementById("f-viewDistance").value, 10),
    port: parseInt(document.getElementById("f-port").value, 10),
    onlineMode: document.getElementById("f-onlineMode").checked,
    pvp: document.getElementById("f-pvp").checked,
    whiteList: document.getElementById("f-whiteList").checked
  };
  var res = await post("/api/settings", body);
  if (res && res.ok) toast("Saved to server.properties", true);
}

async function openDir(path) {
  currentDir = path || "";
  var res = await api("/api/files?path=" + encodeURIComponent(currentDir));
  document.getElementById("filePath").textContent = "/" + currentDir;
  var listEl = document.getElementById("fileList");
  if (!res.ok) { listEl.innerHTML = '<div class="sub err">' + esc(res.error || "Could not read folder") + "</div>"; return; }
  listEl.innerHTML = res.entries.map(function(e) {
    var icon = e.dir ? "📁 " : "📄 ";
    return '<div class="fileRow"><span class="name ' + (e.dir ? "folder" : "") + '" onclick="' +
      (e.dir ? "openDir('" + esc(e.path).replace(/'/g, "\\'") + "')" : "openFile('" + esc(e.path).replace(/'/g, "\\'") + "')") + '">' +
      icon + esc(e.name) + (e.dir ? "/" : ' <span class="sub">' + fmtBytes(e.size) + "</span>") + "</span>" +
      '<button class="mini" onclick="renameEntry(\'' + esc(e.path).replace(/'/g, "\\'") + '\',\'' + esc(e.name).replace(/'/g, "\\'") + '\')">Rename</button>' +
      '<button class="mini" onclick="deleteEntry(\'' + esc(e.path).replace(/'/g, "\\'") + '\',\'' + esc(e.name).replace(/'/g, "\\'") + '\')">Delete</button></div>';
  }).join("") || '<div class="sub">This folder is empty.</div>';
}

function filesUp() {
  if (!currentDir) return;
  var parts = currentDir.split("/");
  parts.pop();
  openDir(parts.join("/"));
}
async function newFile() {
  var name = prompt("New file name");
  if (!name) return;
  var path = currentDir ? currentDir + "/" + name : name;
  var res = await post("/api/files/create", { path: path, dir: false });
  if (res && res.ok) openDir(currentDir);
  else if (res && res.error) toast(res.error, false);
}
async function newFolder() {
  var name = prompt("New folder name");
  if (!name) return;
  var path = currentDir ? currentDir + "/" + name : name;
  var res = await post("/api/files/create", { path: path, dir: true });
  if (res && res.ok) openDir(currentDir);
  else if (res && res.error) toast(res.error, false);
}
async function renameEntry(path, oldName) {
  var name = prompt("Rename to", oldName);
  if (!name || name === oldName) return;
  var idx = path.lastIndexOf("/");
  var to = idx >= 0 ? path.slice(0, idx + 1) + name : name;
  var res = await post("/api/files/rename", { from: path, to: to });
  if (res && res.ok) openDir(currentDir);
  else if (res && res.error) toast(res.error, false);
}
async function deleteEntry(path, name) {
  if (!confirm("Delete " + name + "? This cannot be undone.")) return;
  var res = await post("/api/files/delete", { path: path });
  if (res && res.ok) { closeEditor(); openDir(currentDir); }
  else if (res && res.error) toast(res.error, false);
}
async function openFile(path) {
  var res = await api("/api/file?path=" + encodeURIComponent(path));
  if (!res.ok) { toast(res.error || "Could not open file", false); return; }
  openFile = path;
  document.getElementById("editorBox").className = "editorBox";
  document.getElementById("editorName").textContent = "/" + path;
  document.getElementById("editor").disabled = !!res.binary;
  document.getElementById("editor").value = res.binary ? "(binary file · " + fmtBytes(res.size) + " — read only)" : (res.content || "");
}
function closeEditor() {
  openFile = null;
  document.getElementById("editorBox").className = "editorBox hidden";
}
async function saveEditor() {
  if (!openFile) return;
  var text = document.getElementById("editor").value;
  var res = await api("/api/file?path=" + encodeURIComponent(openFile), { method: "PUT", headers: { "Content-Type": "text/plain" }, body: text });
  if (res && res.ok) toast("Saved " + openFile, true);
  else toast((res && res.error) || "Save failed", false);
}

load();
openDir("");
setInterval(load, 1500);
</script>
</body>
</html>
"""#
}
