# kobo-deskclock — working rules

KOReader plugin (desk clock & Google Calendar) for the owner's Kobo Aura HD (1080×1440, 265 dpi, Mark 4, 1 GHz single core).
Reply to the owner in Korean, polite speech (존댓말).
Resuming after a break? Read `docs/HANDOFF.md` first (state, open items, environment, links).

## Before any update (owner's standing rule, 11/9 — applies in every session)

- Do NOT ship right away. First render the screens after the change with the simulator
  (`tools/sim`, before/after images) and show them to the owner; ship only after the owner confirms.
- Never ship a single feature or bug fix alone without checking: review what else belongs in the same
  update (related improvements, issues visible in the owner's photos, pending list in the dev log) and
  propose it together.

## Release checklist (every change that ships)

1. Bump `VERSION` in `deskclock.koplugin/dc_store.lua`. Numbering (owner, 11/11): one digit after the dot
   (4.0 → 4.1 … 4.9 → 5.0), bug fixes as 4.0.1; never two digits like 3.10.
2. Update `release.txt` (`version=`, `files=` must list every plugin file, `notes=` one line in Korean), `version.json` (`{"v":"x.y.z","d":"YYYY-MM-DD"}`, read by the owner's work hub) and `VERSION_DATE` in `dc_store.lua`.
3. Commit and push to `main`. Devices fetch from
   `https://raw.githubusercontent.com/yaipyop850-alt/kobo-deskclock/main/` (CDN cache up to ~5 min).
4. **Update the development log (개발 일지) every time** — the owner asked for this as a standing rule:
   - Doc: https://claude.ai/artifact/R9V8o7E7jDXJmogaj8sMLn  (Claude Docs, title "책상 시계·달력 플러그인 개발 기록")
   - Add a row to "버전별 기록" (버전 · 날짜 · 추가·수정 내용 · 계기), chronological order (oldest first).
   - Add anything considered but not adopted / dropped to "고려했으나 채택하지 않거나 폐기한 내용" with the reason.
   - Move items out of "보류 중인 개선 후보" when they are done or rejected; update "알려진 제약과 배운 점" if relevant.
5. **README "최신 버전" block** (public front page: latest version + recent changes): bump the version/date and add
   the newest row at the top of "최근 변경" (keep about 5 rows, one line each), then run
   `python3 tools/check_readme.py` — it fails if README, `release.txt`, `dc_store.lua` and `docs/CHANGELOG.md` disagree.
6. Keep the install & usage guide current — it must always describe the LATEST version from scratch
   (written for a first-time user re-setting the device, incl. Apps Script and PC-less write address):
   https://claude.ai/artifact/CsLeEXGm5WFJZSr5xeLCbM  ("설치·사용 가이드 (처음부터)").
   Edit the affected sections in place (no "vX부터" add-ons) and update "vX.Y 기준" in 개요.
   The old guide https://claude.ai/artifact/1WnV3DUGs6DAK3dfRzAKdv is frozen (구판).
   In-app text that points to guide steps must match the new guide's step numbers.

## KOReader pitfalls already hit (do not repeat)

- `VerticalGroup`/`HorizontalGroup`/`OverlapGroup` cache their layout on the first `getSize()`.
  Never call `getSize()` on a group that will still receive children (v2.2 crash).
- `FrameContainer` `width`/`height` only enlarge the painted background; layout uses content + padding.
  For fixed-size boxes use `WidgetContainer{dimen=...}`, `CenterContainer`/`LeftContainer` with `dimen`,
  or a `LineWidget` of the wanted size (v2.7 month-view bug).
- Test with the simulator in `tools/sim` (see `tools/README.md`) before shipping; render every screen
  (clock / calendar / month / memo × landscape / portrait, sleep, date pick, popups, sync) on several dates,
  and run `tools/tests/*` when touching sending, Tasks sync or network code.
- The simulator cannot see: e-ink refresh regions (use the widget's real `getSize()` for `setDirty` areas,
  v3.6.1), Wi-Fi/network states (`NetworkMgr:runWhenOnline` drops callbacks, v3.1), real font widths, speed.
- Apps Script (`apps-script/Code.gs`) is not updated by the device updater: the owner pastes it by hand.
  Never put the owner's SECRET in the repo; give a filled copy only in chat/attachment when asked.

## Code layout

- `dc_widget.lua` screens · `dc_ui.lua` shared drawing helpers (text, wrapText, checkbox, todoRows, colours)
- `dc_todopopup.lua` list popups drawn by the plugin (to-do popup, month day popup; fixed time column) · `dc_wake.lua` timed wake-ups (KOReader `Device.wakeup_mgr`, Kobo only; ONE RTC task = earliest of next sync / next alarm)
- `dc_alarm.lua` alarms before timed events and "(15:30)" to-dos: what is due, rung-once record, screen-invert flash
- `dc_store.lua` settings/calendars/sync · `dc_memo.lua` memos, outbox, Google Tasks · `dc_ics.lua` iCal parser
- `dc_update.lua` self-update · `main.lua` menu (v4.0: under 도구, grouped sub-menus; preview with `tools/sim/menu_dump.lua` + `menu_draw.py`), dispatcher, diagnostics
- New plugin files must be added to `files=` in `release.txt`, or devices will not get them.

## Privacy

- Never commit real calendar URLs (`deskclock_urls.txt`, `deskclock_write.txt` are git-ignored), the Apps Script
  URL/secret, account e-mail addresses, or real student names.
  Sample data uses fictional names (학생A).

## Notes (미주)

1. **하루 써 보고 다음 기능** (owner confirmed 11/3: keep applying). A big feature waits until the previous one
   has been used on the real device for about a day. Small fixes and bug fixes can ship right away.
2. **Secret delivery paths** (reuse in other projects). Secrets (private iCal URLs, Apps Script URL, SECRET,
   logins) reach the device only by (a) copying a git-ignored file over USB, or (b) an owner-only channel the
   device reads and then hides/deletes (here: a Google Calendar event titled with the write address, v3.3).
   Never via the public repo, not even temporarily (history keeps it). Chat is a last resort; rotate afterwards.
3. New-project template (first-message form, day-one foundation, ongoing rules, CLAUDE.md skeleton):
   https://claude.ai/artifact/D6xsJNchjXPu8vYz1Nkytu
