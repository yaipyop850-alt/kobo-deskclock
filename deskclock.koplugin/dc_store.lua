--[[--
Calendar data store: settings, Google Calendar ICS download, local cache,
and expanded occurrences for the desk clock / calendar screen.
--]]

local DataStorage = require("datastorage")
local ICS = require("dc_ics")
local Memo = require("dc_memo")
local logger = require("logger")

local DAY = 86400

local function lfs_attr(path)
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if not ok then return nil end
    return lfs.attributes(path)
end

local CalStore = {
    VERSION = "4.3.2",
    VERSION_DATE = "2026-12-18", -- 표시용 날짜(release.txt·version.json과 같은 값; tools/check_readme.py가 대조)
    -- when this copy of the plugin was loaded (KOReader start); an update installed
    -- after this needs a restart to take effect (status bar shows "재시작 필요")
    loaded_at = os.time(),
    settings_key = "deskclock",
    urls = nil,           -- cached URL list (re-read on load/sync)
    urls_source = nil,
    stats = {},           -- diagnostics from the last load
    events = {},          -- parsed raw events (all calendars)
    occurrences = {},     -- expanded occurrences in the current window
    holiday_days = {},    -- [day_start] = { names }
    window_start = nil,
    window_end = nil,
}

local defaults = {
    urls_text = "",
    offset_hours = 9,      -- Asia/Seoul
    sync_hours = 1,        -- 0 = manual only
    last_sync = nil,       -- UTC epoch
    last_error = nil,
    mode = "clock",        -- "clock" | "calendar"
}

--- v4.1: the plugin keeps its settings in a file of its own
-- (settings/deskclock_settings.lua) instead of KOReader's settings.reader.lua.
-- Every sync / wake-up log used to rewrite KOReader's whole settings file;
-- a power cut during that write puts all of KOReader's settings at risk.
function CalStore:settingsPath()
    return DataStorage:getSettingsDir() .. "/deskclock_settings.lua"
end

function CalStore:getSettings()
    if not self.settings then
        local s
        local ok, LuaSettings = pcall(require, "luasettings")
        if ok and type(LuaSettings) == "table" and LuaSettings.open then
            -- LuaSettings falls back to the .old copy if the file is damaged
            local ok2, f = pcall(LuaSettings.open, LuaSettings, self:settingsPath())
            if ok2 and f then
                self.sfile = f
                s = f:readSetting(self.settings_key)
            end
        end
        local migrate = false
        if type(s) ~= "table" then
            -- first start of v4.1 (or the file is gone): take the copy kept in
            -- KOReader's settings until v4.0. That copy is left untouched, so
            -- '이전 버전으로 되돌리기' to v4.0 still finds its settings.
            -- deep copy: the plugin must not keep changing KOReader's table
            local function copy(t)
                if type(t) ~= "table" then return t end
                local c = {}
                for k, v in pairs(t) do c[k] = copy(v) end
                return c
            end
            s = copy(G_reader_settings:readSetting(self.settings_key)) or {}
            migrate = true
        end
        for k, v in pairs(defaults) do
            if s[k] == nil then s[k] = v end
        end
        self.settings = s
        if migrate and self.sfile then
            self.migrated_at = os.time()
            self:save()
        end
    end
    return self.settings
end

function CalStore:save()
    if not self.settings then self:getSettings() end
    if self.sfile then
        self.sfile:saveSetting(self.settings_key, self.settings)
        self.sfile:flush()
    else
        -- no LuaSettings (should not happen on a device): old behaviour
        G_reader_settings:saveSetting(self.settings_key, self.settings)
        if G_reader_settings.flush then G_reader_settings:flush() end
    end
end

function CalStore:set(key, value)
    self:getSettings()[key] = value
    self:save()
end

function CalStore:offset()
    return (self:getSettings().offset_hours or 9) * 3600
end

--- Current time as local epoch (see ics.lua).
function CalStore:now()
    return os.time() + self:offset()
end

function CalStore:urlFilePath()
    return DataStorage:getDataDir() .. "/deskclock_urls.txt"
end

--- Optional separate file holding only the Apps Script write address, so it
-- can be dropped in without editing deskclock_urls.txt. Overrides a '>' line.
function CalStore:writeFilePath()
    return DataStorage:getDataDir() .. "/deskclock_write.txt"
end

local function readWriteFile(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local text = f:read("*a") or ""
    f:close()
    for line in text:gmatch("[^\r\n]+") do
        line = line:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^>%s*", "")
        if line:match("^https://") then return line end
    end
end
CalStore._readWriteFile = readWriteFile

--- Full path for messages (KOReader's data dir is "." on Kobo).
function CalStore:absPath(path)
    if path:sub(1, 2) == "./" or path:sub(1, 1) ~= "/" then
        local ok, lfs = pcall(require, "libs/libkoreader-lfs")
        local cwd = ok and lfs.currentdir and lfs.currentdir()
        if cwd then return cwd .. "/" .. path:gsub("^%./", "") end
    end
    return path
end

--- An event in the owner's own (private) calendar whose title is the Apps
-- Script address hands that address to the device without a PC. The event is
-- hidden from every screen. @return normalized URL or nil
local function writeUrlFromTitle(title)
    local u = title and title:match("(https://script%.google%.com/[%w_%-%./]+/exec[^%s]*)")
    if not u then return nil end
    local base, query = u:match("^([^?]+)%??(.*)$")
    if query ~= "" then
        -- keep the query as typed but percent-encode what may not appear raw (e.g. '@')
        query = query:gsub("[^%w%-%._~=&%%]", function(c) return string.format("%%%02X", c:byte()) end)
        return base .. "?" .. query
    end
    return base
end
CalStore._writeUrlFromTitle = writeUrlFromTitle

function CalStore:saveWriteUrl(url)
    if readWriteFile(self:writeFilePath()) == url then return false end
    local f = io.open(self:writeFilePath(), "w")
    if not f then
        logger.warn("deskclock: cannot write", self:writeFilePath())
        return false
    end
    f:write("# 구글 캘린더 일정 제목에서 자동으로 저장한 쓰기 주소 (공유 금지)\n>" .. url .. "\n")
    f:close()
    self.post_url, self.post_source = url, "write"
    return true
end

-- Cache file per URL (not per line number), so reordering lines is harmless.
local function urlHash(url)
    local h = 5381
    for i = 1, #url do
        h = (h * 33 + url:byte(i)) % 4294967296
    end
    return string.format("%08x", h)
end

local function cachePath(url)
    return DataStorage:getSettingsDir() .. "/deskclock_cache_" .. urlHash(url) .. ".ics"
end
CalStore.cachePath = cachePath

--- Read the list of calendar URLs.
-- A file named deskclock_urls.txt in the KOReader folder takes priority over
-- the text entered in the menu. One URL per line, '#' starts a comment,
-- a leading '!' marks a holiday calendar.
-- @return list of { url = ..., holiday = bool }, source ("file" | "menu")
function CalStore:getUrls()
    if self.urls then return self.urls, self.urls_source end
    local text, source
    local f = io.open(self:urlFilePath(), "r")
    if f then
        text = f:read("*a")
        f:close()
        source = "file"
    else
        text = self:getSettings().urls_text or ""
        source = "menu"
    end
    local list = {}
    self.post_url = nil
    for line in text:gmatch("[^\r\n]+") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        -- ">https://script.google.com/.../exec?key=..." = where new events are sent
        if line:sub(1, 1) == ">" then
            local u = line:sub(2):gsub("^%s+", "")
            if u:match("^https://") then self.post_url = u end
        elseif line ~= "" and line:sub(1, 1) ~= "#" then
            local holiday = false
            if line:sub(1, 1) == "!" then
                holiday = true
                line = line:sub(2):gsub("^%s+", "")
            end
            -- Google shows webcal:// in some places; it is the same feed over https.
            line = line:gsub("^webcal://", "https://")
            if line:match("^https?://") then
                table.insert(list, { url = line, holiday = holiday })
            end
        end
    end
    local w = readWriteFile(self:writeFilePath())
    self.post_source = self.post_url and "urls" or nil
    if w then self.post_url, self.post_source = w, "write" end
    self.urls, self.urls_source = list, source
    -- remember that addresses came from the file, so a vanished file can be
    -- told apart from "never set up" (v4.1)
    if source == "file" and #list > 0 and not self:getSettings().urls_had_file then
        self:getSettings().urls_had_file = true
        self:save()
    end
    return list, source
end

--- No calendar address now, but there were some before? (v4.1)
-- @return lost (bool), had_file (bool), has_cache (bool)
function CalStore:addressesLost()
    if #self:getUrls() > 0 then return false end
    local had_file = self:getSettings().urls_had_file == true
    local has_cache = false
    local ok, lfs = pcall(require, "libs/libkoreader-lfs")
    if ok and type(lfs) == "table" and lfs.dir then
        pcall(function()
            for name in lfs.dir(DataStorage:getSettingsDir()) do
                if name:match("^deskclock_cache_%x+%.ics$") then has_cache = true break end
            end
        end)
    end
    return had_file or has_cache, had_file, has_cache
end

--- What to tell the owner when there is no calendar address.
-- @return long message, short status text
function CalStore:noAddressMessage()
    local lost, had_file, has_cache = self:addressesLost()
    if not lost then
        return "등록된 캘린더 주소가 없습니다.\n메뉴 '구글 연결 › 캘린더 주소 입력'에 넣거나, PC로 deskclock_urls.txt를 넣어 주세요(설치·사용 가이드 2단계).",
            "캘린더 미설정"
    end
    local lines = {
        had_file and "캘린더 주소 파일(deskclock_urls.txt)이 없어졌습니다." or "캘린더 주소가 없어졌습니다.",
    }
    if has_cache then
        lines[#lines + 1] = "예전에 받은 일정 파일은 남아 있지만, 주소가 없어 표시하거나 새로 받을 수 없습니다."
    end
    lines[#lines + 1] = "Wi-Fi 문제가 아닙니다."
    local okb, Battery = pcall(require, "dc_battery")
    local backup = okb and Battery.readBackup and Battery.readBackup()
    if backup and Battery.backupHasUrls(backup) then
        lines[#lines + 1] = "\n메뉴 '업데이트·관리 › 설정 백업에서 복원'으로 되살릴 수 있습니다."
    else
        lines[#lines + 1] = "\nPC로 KOReader 폴더(.adds/koreader)에 deskclock_urls.txt를 다시 넣어 주세요(설치·사용 가이드 2단계). 다시 만든 파일은 PC에도 보관해 두세요."
    end
    return table.concat(lines, "\n"), "주소 파일 없음"
end

-- Turn LuaSocket's English network errors into something actionable.
local function explainNetError(err)
    err = tostring(err or "")
    local low = err:lower()
    if low:find("host or service not provided") or low:find("not known")
            or low:find("name or service") or low:find("temporary failure in name resolution") then
        return "서버 이름을 찾지 못함(DNS) — Wi-Fi가 인터넷에 연결됐는지 확인"
    elseif low:find("timeout") or low:find("timed out") then
        return "응답 시간 초과 — Wi-Fi 신호 확인 후 재시도"
    elseif low:find("refused") then
        return "연결 거부됨"
    elseif low:find("certificate") or low:find("handshake") or low:find("ssl") then
        return "보안 연결(SSL) 실패 — 기기 시각이 맞는지 확인 (" .. err .. ")"
    end
    return err
end

-- Resolve a redirect Location against the URL it came from.
local function resolveLocation(base, loc)
    if loc:match("^https?://") then return loc end
    local scheme, host = base:match("^(https?)://([^/]+)")
    if not scheme then return loc end
    if loc:sub(1, 2) == "//" then return scheme .. ":" .. loc end
    if loc:sub(1, 1) == "/" then return scheme .. "://" .. host .. loc end
    local dir = base:match("^(.*/)") or (scheme .. "://" .. host .. "/")
    return dir .. loc
end

--- Download one URL straight into a file (keeps memory low on the device).
-- @return true or nil, error
local function download(url, path)
    local socket = require("socket")
    local socketutil = require("socketutil")
    local http = require("socket.http")
    local ok_https, https = pcall(require, "ssl.https")

    -- Check name resolution first so the message says what is actually wrong.
    local host = url:match("^https?://([^/:]+)")
    if not host then return nil, "주소 형식 오류 (https://로 시작해야 함)" end
    if socket.dns and socket.dns.toip then
        local ip = socket.dns.toip(host)
        if not ip then
            return nil, "서버 이름을 찾지 못함(DNS: " .. host .. ") — Wi-Fi가 인터넷에 연결됐는지 확인"
        end
    end

    for _ = 1, 4 do -- follow up to 3 redirects (Apps Script uses one)
        local handle = io.open(path, "wb")
        if not handle then return nil, "저장 공간에 쓸 수 없음" end
        local requester = (url:match("^https://") and ok_https) and https or http
        socketutil:set_timeout(socketutil.FILE_BLOCK_TIMEOUT, socketutil.FILE_TOTAL_TIMEOUT)
        -- request() returns (1, code, headers, status) or (nil, error message)
        local ok, r, code, headers = pcall(requester.request, {
            url = url,
            method = "GET",
            sink = socketutil.file_sink(handle),
        })
        socketutil:reset_timeout()
        pcall(handle.close, handle) -- file_sink normally closes it already
        if not ok then
            return nil, explainNetError(r)
        end
        if not r then
            return nil, explainNetError(code)
        end
        if code == 200 then
            return true
        elseif (code == 301 or code == 302 or code == 303 or code == 307 or code == 308)
                and headers and headers.location then
            url = resolveLocation(url, headers.location)
        elseif code == 404 then
            return nil, "주소 없음(404) — 비공개 주소를 다시 복사하세요"
        elseif code == 403 or code == 401 then
            return nil, "접근 거부(" .. code .. ") — 공개되지 않은 캘린더의 공개 주소일 수 있음. 비공개 주소 사용"
        else
            return nil, "HTTP " .. tostring(code)
        end
    end
    return nil, "리디렉션이 너무 많음"
end

local function looksLikeICS(path)
    local f = io.open(path, "rb")
    if not f then return false end
    local head = f:read(256) or ""
    f:close()
    return head:find("BEGIN:VCALENDAR", 1, true) ~= nil
end

--- Download all calendars and refresh the cache. Blocking.
-- @return true on (at least partial) success, or false, message
function CalStore:getPostUrl()
    self:getUrls()
    -- re-read the separate file every time, so a file copied in later is seen
    local w = readWriteFile(self:writeFilePath())
    if w then self.post_url, self.post_source = w, "write" end
    return self.post_url
end

function CalStore:sync()
    self.urls = nil -- pick up edits to deskclock_urls.txt
    local urls = self:getUrls()
    -- 1) send events written on the device first, so the download below includes them
    local send_err
    if #Memo:outbox() > 0 and Memo:pendingCount() > 0 then
        local _, err = Memo:flush(self.post_url)
        send_err = err and ("보내기 실패: " .. err) or nil
    end
    -- 2) memos <-> Google Tasks (device wins on conflicts)
    local post = self:getPostUrl()
    if post and self:getSettings().tasks_sync ~= false then
        local ok, res = Memo:syncTasks(post)
        if ok then
            self.tasks_changes = res
        else
            send_err = (send_err and (send_err .. ", ") or "") .. "할 일: " .. tostring(res)
        end
    end
    if #urls == 0 then
        local msg, short = self:noAddressMessage()
        self.last_fail_kind = "no_urls"
        self:set("last_error", short)
        return false, msg
    end
    self.last_fail_kind = nil
    local errors = {}
    local got = 0
    for i, item in ipairs(urls) do
        local final = cachePath(item.url)
        local tmp = final .. ".part"
        local ok, err = download(item.url, tmp)
        if ok and looksLikeICS(tmp) then
            os.remove(final)
            os.rename(tmp, final)
            got = got + 1
        else
            os.remove(tmp)
            local msg = err or "캘린더(ICS) 형식이 아님 — 주소 확인"
            logger.warn("deskclock: sync failed", i, msg)
            table.insert(errors, i .. "번: " .. msg)
        end
    end
    local s = self:getSettings()
    if got > 0 then
        s.last_sync = os.time()
    end
    if send_err then table.insert(errors, 1, send_err) end
    s.last_error = #errors > 0 and table.concat(errors, ", ") or nil
    self:save()
    self:load()
    Memo:cleanup(self.feed_occurrences)
    self:mergeLocal()
    if got == 0 then
        return false, "동기화 실패 (" .. s.last_error .. ")"
    end
    return true, s.last_error and ("일부 실패: " .. s.last_error) or nil
end

--- Load cached ICS files into memory and expand occurrences.
function CalStore:load()
    self.urls = nil
    local urls = self:getUrls()
    local offset = self:offset()
    local t0 = os.clock()
    -- Keep a margin before the display window so old one-offs are dropped.
    -- Keep about a year of past one-off events, so past dates can be looked up.
    local min_stop = ICS.dayStart(self:now()) - 400 * DAY
    self.min_stop = min_stop
    self.events = {}
    self.stats = { files = {}, parse_errors = 0 }
    self.write_event_present = false
    local write_saved = false
    for i, item in ipairs(urls) do
        local path = cachePath(item.url)
        local ok, evs, pinfo = pcall(ICS.parseFile, path, offset, min_stop)
        local info = { index = i, holiday = item.holiday }
        local attr = lfs_attr(path)
        info.size = attr and attr.size
        if ok and evs then
            info.events = #evs
            if pinfo then
                info.total = pinfo.total
                info.calname = pinfo.calname
                info.last_modified = pinfo.last_modified
                info.last_summary = writeUrlFromTitle(pinfo.last_summary)
                    and "(쓰기 주소 설정 일정)" or pinfo.last_summary
                info.last_start = pinfo.last_start
                info.last_allday = pinfo.last_allday
            end
            for _, ev in ipairs(evs) do
              local wurl = not item.holiday and writeUrlFromTitle(ev.summary)
              if wurl then
                -- a settings event, not a real one: never shown
                self.write_event_present = true
                if self:saveWriteUrl(wurl) then write_saved = true end
              else
                ev.holiday = item.holiday
                -- D-day marker at the start of the title: "[D] 2차 지필고사"
                local stripped = ev.summary:gsub("^%s*%[[Dd]%]%s*", "", 1)
                if stripped == ev.summary then stripped = ev.summary:gsub("^%s*%[디데이%]%s*", "", 1) end
                if stripped ~= ev.summary then
                    ev.dday = true
                    ev.summary = stripped ~= "" and stripped or "D-day"
                end
                table.insert(self.events, ev)
              end
            end
        elseif not ok then
            info.error = tostring(evs)
            self.stats.parse_errors = self.stats.parse_errors + 1
            logger.warn("deskclock: parse error", i, evs)
        end
        table.insert(self.stats.files, info)
    end
    self.stats.parse_seconds = os.clock() - t0
    if write_saved then
        self.urls = nil
        local ok_ui, UIManager = pcall(require, "ui/uimanager")
        local ok_im, InfoMessage = pcall(require, "ui/widget/infomessage")
        if ok_ui and ok_im then
            UIManager:scheduleIn(1, function()
                UIManager:show(InfoMessage:new{ text =
                    "구글 캘린더 일정에서 쓰기 주소를 받아 저장했습니다.\n\n"
                    .. "이제 휴대폰에서 그 일정(제목이 script.google.com 주소인 일정)을 지워도 됩니다.\n"
                    .. "메뉴의 [구글 캘린더 쓰기 연결 시험]으로 확인하세요." })
            end)
        end
    end
    self.window_start = nil
    self.dday_cache = nil
    local t1 = os.clock()
    self:ensureWindow()
    self.stats.expand_seconds = os.clock() - t1
    collectgarbage()
end

--- Make sure occurrences cover from 6 weeks back to ~3 months ahead.
--- Make sure occurrences cover today's range (and `base`'s, when given:
-- a date picked or a month browsed on the calendar).
function CalStore:ensureWindow(force, base)
    local today = ICS.dayStart(self:now())
    local ws = today - 45 * DAY
    local we = today + 100 * DAY
    if base then
        base = ICS.dayStart(base)
        ws = math.min(ws, base - 14 * DAY)
        we = math.max(we, base + 45 * DAY)
    end
    if self.window_start and not force then
        -- never shrink a window that is already wider
        ws = math.min(ws, self.window_start)
        we = math.max(we, self.window_end)
    end
    if not force and self.window_start and self.window_start <= ws and self.window_end >= we then
        return
    end
    -- Past one-off events older than what was parsed are not available.
    if self.min_stop and ws < self.min_stop then ws = self.min_stop end
    -- expand holiday and normal events separately so we can tag them
    local normal, holiday = {}, {}
    for _, ev in ipairs(self.events) do
        table.insert(ev.holiday and holiday or normal, ev)
    end
    local offset = self:offset()
    self.feed_occurrences = ICS.expand(normal, ws, we, offset)
    self.occurrences = self.feed_occurrences
    self.holiday_days = {}
    self.holiday_occurrences = ICS.expand(holiday, ws, we, offset)
    for _, o in ipairs(self.holiday_occurrences) do
        local d = ICS.dayStart(o.start)
        local last = o.stop > o.start and ICS.dayStart(o.stop - 1) or d
        while d <= last do
            self.holiday_days[d] = self.holiday_days[d] or {}
            table.insert(self.holiday_days[d], o.summary)
            d = d + DAY
        end
    end
    self.window_start, self.window_end = ws, we
    self:mergeLocal()
end

--- Add device-written events that have not arrived from Google yet.
function CalStore:mergeLocal()
    local feed = self.feed_occurrences or {}
    local extra = Memo:localOccurrences(feed)
    if #extra == 0 then
        self.occurrences = feed
        return
    end
    local all = {}
    for _, o in ipairs(feed) do all[#all + 1] = o end
    for _, o in ipairs(extra) do all[#all + 1] = o end
    table.sort(all, function(a, b)
        if a.start ~= b.start then return a.start < b.start end
        if a.allday ~= b.allday then return a.allday end
        return a.summary < b.summary
    end)
    self.occurrences = all
end

--- Upcoming D-day targets (events whose title starts with [D]), nearest first.
-- @return list of { summary, day, days_left }
function CalStore:ddays(limit)
    local today = ICS.dayStart(self:now())
    if not self.dday_cache or self.dday_cache_day ~= today then
        local marked = {}
        for _, ev in ipairs(self.events) do
            if ev.dday then table.insert(marked, ev) end
        end
        local list, seen = {}, {}
        for _, o in ipairs(ICS.expand(marked, today, today + 400 * DAY, self:offset())) do
            local day = ICS.dayStart(o.start)
            -- last day the event covers (all-day ends are exclusive)
            local last = ICS.dayStart(math.max(o.start, o.stop - 1))
            if last >= today and not seen[o.summary] then
                seen[o.summary] = true
                local item = { summary = o.summary, day = day,
                    days_left = math.max(0, math.floor((day - today) / DAY)) }
                if day < today then
                    -- multi-day event already under way: "3일 중 2일째"
                    item.ongoing = true
                    item.nth = math.floor((today - day) / DAY) + 1
                    item.total = math.floor((last - day) / DAY) + 1
                end
                table.insert(list, item)
            end
        end
        -- ongoing ones first, then nearest
        table.sort(list, function(a, b)
            if (a.ongoing or false) ~= (b.ongoing or false) then return a.ongoing == true end
            return a.day < b.day
        end)
        self.dday_cache, self.dday_cache_day = list, today
    end
    local out = {}
    for i = 1, math.min(limit or #self.dday_cache, #self.dday_cache) do out[i] = self.dday_cache[i] end
    return out
end

function CalStore:eventsOnDay(day_start)
    return ICS.onDay(self.occurrences, day_start)
end

function CalStore:holidaysOnDay(day_start)
    return self.holiday_days[day_start]
end

--- Upcoming (not yet finished) timed/all-day events from now, up to `limit`.
function CalStore:upcoming(limit, horizon_days)
    local now = self:now()
    local horizon = ICS.dayStart(now) + (horizon_days or 2) * DAY
    local list = {}
    for _, o in ipairs(self.occurrences) do
        if o.start >= horizon then break end
        local ends = o.stop > o.start and o.stop or o.start + 60
        if ends > now then
            table.insert(list, o)
            if #list >= limit then break end
        end
    end
    return list
end

function CalStore:isSyncDue()
    local s = self:getSettings()
    if not s.sync_hours or s.sync_hours <= 0 then return false end
    if #self:getUrls() == 0 then return false end
    return not s.last_sync or (os.time() - s.last_sync) >= s.sync_hours * 3600
end

return CalStore
