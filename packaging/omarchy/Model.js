.pragma library

// Everything read from the status file passes through here, so the panel only
// ever sees values of the type it expects.

function seconds(value) {
  var n = Number(value)
  return isFinite(n) && n > 0 ? Math.min(n, 1e7) : 0
}

function text(value, limit) {
  return typeof value === "string" ? value.replace(/\s+/g, " ").slice(0, limit) : ""
}

function color(value) {
  return /^#[0-9a-f]{6}$/i.test(String(value)) ? String(value) : ""
}

function id(value) {
  return Number.isSafeInteger(value) && value >= 0 ? value : -1
}

function parse(raw) {
  var json
  try { json = JSON.parse(raw || "") } catch (e) { return null }
  if (!json || typeof json !== "object" || json.version !== 1 || id(json.pid) <= 0) return null

  var subjects = []
  var list = Array.isArray(json.subjects) ? json.subjects.slice(0, 100) : []
  for (var i = 0; i < list.length; i++) {
    var s = list[i]
    if (!s || id(s.id) < 0) continue
    subjects.push({ id: s.id, title: text(s.title, 80), color: color(s.color), today: seconds(s.today) })
  }
  var phases = ["focus", "shortBreak", "longBreak"]
  var p = json.pomodoro
  return {
    pid: json.pid,
    at: Number(json.at) || 0,
    signedIn: json.signedIn === true,
    restoring: json.signedIn === null,
    state: ["running", "paused"].indexOf(json.state) >= 0 ? json.state : "idle",
    active: id(json.active),
    last: id(json.last),
    subject: text(json.subject, 80),
    color: color(json.color),
    elapsed: seconds(json.elapsed),
    today: seconds(json.today),
    goal: seconds(json.goal),
    elsewhere: json.elsewhere === true,
    online: json.online !== false,
    pending: seconds(json.pending),
    stuck: seconds(json.stuck),
    pauseOnLock: json.pauseOnLock === true,
    pomodoro: p && phases.indexOf(p.phase) >= 0 ? { phase: p.phase, remaining: seconds(p.remaining) } : null,
    subjects: subjects
  }
}

// How long ago the status was written, while the timer runs.
function since(status, now) {
  return status && status.state === "running" ? Math.max(0, (now - status.at) / 1000) : 0
}

function pomodoroLeft(status, now) {
  var p = status.pomodoro
  var ticking = p.phase !== "focus" || status.state === "running"
  return Math.max(0, p.remaining - (ticking ? Math.max(0, (now - status.at) / 1000) : 0))
}

function pad(n) { return n < 10 ? "0" + n : String(n) }

// 1:05
function short(total) {
  var minutes = Math.floor(total / 60)
  return Math.floor(minutes / 60) + ":" + pad(minutes % 60)
}

// 1:05:09
function long(total) {
  return short(total) + ":" + pad(Math.floor(total % 60))
}

// 24:59
function countdown(total) {
  var left = Math.ceil(total)
  return Math.floor(left / 60) + ":" + pad(left % 60)
}
