# yptux architecture

An unofficial YPT study timer for the Linux desktop. It aims to do a few things
very well: never lose a session, never leak a credential, feel native on Linux.

## Layers

| Path | Role |
| --- | --- |
| `lib/data/` | Models, wire parsing, HTTP client. YPT's terse keys stop here. |
| `lib/storage/` | XDG paths, atomic 0600 JSON files, saved login. |
| `lib/state/` | Controllers. `controllers.dart` is the contract the UI uses. |
| `lib/platform/` | D-Bus: secrets, notifications, sleep/lock, tray, control. |
| `lib/ui/` | Theme, screens, widgets. Knows only `controllers.dart` + models. |
| `tool/fake_server.dart` | Local stand-in for YPT, for tests and demos. |

`lib/main.dart` wires it together.

## Rules

1. **Never lose study time.** The session is written to disk when it changes,
   survives quit/crash, and an unsent slice goes to a queue on disk.
2. **Never double count.** `/logs/day` reports the same time in `ss` (totals)
   and `ls` (sessions). Total each separately and take the larger per subject.
   Before replaying a queued slice, check the day log for a session of the same
   subject starting within 3 minutes of it and not much shorter than it. A
   request that went unanswered is given a minute to show up there before the
   slice is posted again, and a start never overtakes an unsent stop.
3. **Never fabricate.** No feature for adding time that was not timed by the app.
4. **Only an auth rejection signs out.** Offline start keeps the login and shows
   cached data.
5. **Never log bodies, tokens, emails or passwords.** Not even in debug mode.
6. **No D-Bus service is required.** Each integration degrades on its own.
7. **Elapsed time comes from instants**, never from counting ticks.

## YPT behaviour worth knowing

- Base `https://pi.tgclab.com`; header `Authorization: JWT <token>`. Errors are
  HTTP 200 with `{"s": false, "c": "<code>"}`. `108` = not authenticated,
  `112`/`113` = bad credentials.
- `/study/start` `{subject, subject_id, deviceModel, taskId}`.
- `/study/stop` `{subject, subject_id, startedAt, study_ms, deviceModel}`.
- `/logs/v2/study/manual` `{subject_id, subject, startedAt, stopAt, study_ms,
  deviceModel, language}` records a slice the server never saw start.
- `/study/study-plan/rest` is the REST-style *to-do* endpoint, not a break
  endpoint. Breaks are local; YPT derives rest from the gaps.
- In a day log `dl`: `is` studying now, `st` start (ISO), `sp` last stop, `sm`
  total ms. The log lags after a start, so "not studying" only counts as a
  remote stop once the server has confirmed the session or `sp` is after our
  start.
- The day rolls over at 05:00 local (`StudyDay`).
- Ranking calls: `date` must be the Monday for `week`, the 1st for `month`.
