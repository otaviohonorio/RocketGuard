-- RocketGuard | Snapshot.lua
-- What a copy of the setup holds, how it is read from the game, how it is put back, and how two copies are compared
-- to tell a LOSS (the game threw the setup away at once) from a change the player made.
--   editmode: C_EditMode.GetLayouts() (the saved layouts, no presets, and the active one) + GetAccountSettings()
--   bindings: every command's keys (GetNumBindings/GetBinding) and which set is in use (account or character)
--   macros:   the account's and the character's (GetMacroInfo), by name
--   bars:     each action slot (GetActionInfo; a macro by its name), with the class and specialization
--   cvars:    every option changed from the game's default (ConsoleGetAllCommands + C_CVar.GetCVarInfo), the
--             character's ones marked, minus the game's own bookkeeping (what is tracked, collapsed, seen...)
-- Restoring the Edit Mode writes through C_EditMode (the presets in front, as the game's EditModeManager saves them)
-- and asks for a UI reload: the Edit Mode frame keeps its own copy, and we never call its methods (taint).
local ADDON, ns = ...

local Snap = {}
ns.Snap = Snap

Snap.PARTS = { "editmode", "bindings", "macros", "bars", "cvars" }
Snap.SLOTS = 180                     -- the action slots of the player's bars (1..180)
-- the game's limits of macros: 120 of the account, then the character's 30 (they start at 121), read from the game's
-- Constants.MacroConsts (MacroConstantsDocumentation; the Macros window, Blizzard_MacroUI.lua, uses the same)
local MC = rawget(_G, "Constants") and rawget(_G, "Constants").MacroConsts
Snap.MAX_ACCOUNT_MACROS = MC and tonumber(MC.MAX_ACCOUNT_MACROS) or 120
Snap.MAX_CHARACTER_MACROS = MC and tonumber(MC.MAX_CHARACTER_MACROS) or 30
Snap.NUM_PRESETS = 2                 -- Modern and Classic: the layouts the game puts in front of the saved ones

local function G(name) return rawget(_G, name) end

local function Copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = Copy(v) end
    return out
end
Snap.Copy = Copy

---This character's key: "Name-Realm".
function Snap.CharKey()
    local okN, name = pcall(G("UnitName") or function() end, "player")
    local okR, realm = pcall(G("GetRealmName") or function() end)
    name, realm = okN and ns.Plain(name), okR and ns.Plain(realm)
    if type(name) ~= "string" or name == "" then return nil end
    return name .. "-" .. (type(realm) == "string" and realm or "")
end

---Whether the player is in the normal game: not in another game mode (Talebound, where the 12.1.7 defect happens).
function Snap.Standard()
    local GR = G("C_GameRules")
    local ok, mode = pcall(GR and GR.GetActiveGameMode or function() end)
    mode = ok and ns.Plain(mode)
    local E = G("Enum") and G("Enum").GameMode
    if type(mode) == "number" and E and type(E.Standard) == "number" and mode ~= E.Standard then return false end
    local okR, realm = pcall(G("GetRealmName") or function() end)
    if okR and realm == "Talebound" then return false end
    return true
end

--------------------------------------------------------------------------------
-- Reading
--------------------------------------------------------------------------------
local function ReadEditMode()
    local EM = G("C_EditMode")
    if not (EM and EM.GetLayouts) then return nil end
    local ok, info = pcall(EM.GetLayouts)
    if not (ok and type(info) == "table" and type(info.layouts) == "table") then return nil end
    local okA, account = pcall(EM.GetAccountSettings or function() end)
    return { layouts = Copy(info.layouts), active = info.activeLayout,
             account = okA and type(account) == "table" and Copy(account) or nil }
end

local function ReadBindings()
    if not (G("GetNumBindings") and G("GetBinding")) then return nil end
    local okS, set = pcall(G("GetCurrentBindingSet") or function() end)
    local map, n = {}, 0
    for i = 1, GetNumBindings() do
        local cmd, _, k1, k2 = GetBinding(i)
        if type(cmd) == "string" and (k1 or k2) then
            map[cmd] = { k1, k2 }
            n = n + (k1 and 1 or 0) + (k2 and 1 or 0)
        end
    end
    return { set = okS and set or nil, map = map, n = n }
end

-- THE ICON A MACRO KEEPS (03/12/2026, the 0.1.0 asked "Write now?" after the player only bought a token): GetMacroInfo
-- gives the icon SHOWN, and a macro with the automatic icon (the question mark) shows the spell or item it would use at
-- that moment -- the player's KICK went 237527 -> 134400 -> 237527 between copies. The icon the macro keeps is the one the
-- game's own icon picker reads (C_Macro.GetSelectedMacroIcon). A copy read this way says so (`kept`): only those restore
-- the icon (an older copy would pin the automatic icon to whatever was shown).
local function MacroIcon(i, shown)
    local CM = rawget(_G, "C_Macro")
    if CM and CM.GetSelectedMacroIcon then
        local ok, kept = pcall(CM.GetSelectedMacroIcon, i)
        if ok and kept ~= nil then return kept end
    end
    return shown
end
Snap.MacroIcon = MacroIcon

local function ReadMacros()
    if not (G("GetNumMacros") and G("GetMacroInfo")) then return nil end
    local nA, nC = GetNumMacros()
    local out = { account = {}, char = {}, kept = true }
    for i = 1, nA or 0 do
        local name, icon, body = GetMacroInfo(i)
        if name then out.account[#out.account + 1] = { name = name, icon = MacroIcon(i, icon), body = body or "" } end
    end
    for i = Snap.MAX_ACCOUNT_MACROS + 1, Snap.MAX_ACCOUNT_MACROS + (nC or 0) do
        local name, icon, body = GetMacroInfo(i)
        if name then out.char[#out.char + 1] = { name = name, icon = MacroIcon(i, icon), body = body or "" } end
    end
    return out
end

local function ReadBars()
    if not G("GetActionInfo") then return nil end
    local slots, n = {}, 0
    for s = 1, Snap.SLOTS do
        local t, id, sub = GetActionInfo(s)
        t, id = ns.Plain(t), ns.Plain(id)
        if t then
            local e = { t = t, id = id, sub = ns.Plain(sub) }
            if t == "macro" and G("GetActionText") then e.name = ns.Plain(GetActionText(s)) end
            slots[s] = e
            n = n + 1
        end
    end
    local okC, _, cls = pcall(G("UnitClass") or function() end, "player")
    local okS, spec = pcall(G("GetSpecialization") or function() end)
    return { slots = slots, n = n, class = okC and cls or nil, spec = okS and spec or nil }
end

-- The game's own bookkeeping in the options: what is tracked, collapsed, seen, the last choice of a list... It is not
-- the player's setup, and copying it to another character would be wrong.
local NOISE = { "^tracked", "^hardTracked", "[Cc]ollapsed", "^closed", "[Tt]utorial", "^EJ", "^last", "^seen",
                "^unlocked", "^num", "^garrison", "^orderHall", "^cameraSaved", "^savedClass", "^maxLevelSpecs",
                "^lfgSelected", "^minimapShapeshift", "NeedsTurnStrafe", "^gx", "^shop", "^petJournal", "^splash",
                "[Tt]imestamp", "^camera[DPY][a-z]+E$", "^cameraView$", "^addFriendInfo", "^playerStatLeft", "^showTokenFrame", "^transmog", "^wardrobe",
                "^currency", "^reputation", "^professions", "^flagged", "^tts", "^lastSelected", "Seen$", "Shown$" }

function Snap.Noise(name)
    for _, p in ipairs(NOISE) do
        if name:find(p) then return true end
    end
    return false
end

local function CVarInfo(name)
    local CV = G("C_CVar")
    if not (CV and CV.GetCVarInfo) then return nil end
    local ok, value, default, _, char, locked, secure, readOnly = pcall(CV.GetCVarInfo, name)
    if not ok or value == nil then return nil end
    return value, default, char, locked or secure or readOnly
end
Snap.CVarInfo = CVarInfo

local function ReadCVars()
    local all = G("ConsoleGetAllCommands")
    if not all then return nil end
    local ok, list = pcall(all)
    if not (ok and type(list) == "table") then return nil end
    local out, n = {}, 0
    for _, c in ipairs(list) do
        local name = c.command
        if c.commandType == 0 and type(name) == "string" and not Snap.Noise(name) then
            local value, default, char, blocked = CVarInfo(name)
            if value ~= nil and value ~= default and not blocked then
                out[name] = { v = value, c = char and true or nil }
                n = n + 1
            end
        end
    end
    return { list = out, n = n }
end

local READ = { editmode = ReadEditMode, bindings = ReadBindings, macros = ReadMacros, bars = ReadBars, cvars = ReadCVars }

---A copy of the whole setup as it is now.
function Snap.Capture()
    local s = { time = time(), char = Snap.CharKey() }
    for _, part in ipairs(Snap.PARTS) do
        local ok, v = pcall(READ[part])
        s[part] = ok and v or nil
    end
    return s
end

-- THE PRECISION THE GAME KEEPS (03/12/2026, the user stuck in "restore all -> reload -> the same warning"): in the
-- session the Edit Mode hands offsets like 7.5001826286316, -339.99993896484, 624.50006103516; its file
-- (edit-mode-cache-account.txt, "UIParent 0.0 45.0") keeps ONE decimal, so after a reload the same frame reads 7.5,
-- -340, 624.5. Compared raw, Boss Abilities, Action Bar 6 and the Group Finder "changed" at every login, forever. An
-- offset is compared as the game keeps it.
function Snap.Offset(v)
    if type(v) ~= "number" then return tostring(v) end
    local s = string.format("%.1f", v)
    if s == "-0.0" then s = "0.0" end
    return s
end
local Offset = Snap.Offset

---A short text that changes when the setup changes (an automatic copy is only kept when it is different).
function Snap.Signature(s)
    local t = {}
    local em = s.editmode
    if em then
        t[#t + 1] = "a" .. tostring(em.active)
        for _, l in ipairs(em.layouts or {}) do
            t[#t + 1] = tostring(l.layoutName) .. ":" .. #(l.systems or {})
            for _, sys in ipairs(l.systems or {}) do
                local a = sys.anchorInfo or {}
                t[#t + 1] = string.format("%s.%s.%s.%s", tostring(sys.system), tostring(sys.systemIndex),
                    Offset(a.offsetX), Offset(a.offsetY))
                for _, st in ipairs(sys.settings or {}) do t[#t + 1] = tostring(st.setting) .. "=" .. tostring(st.value) end
            end
        end
    end
    local b = s.bindings
    if b then
        local keys = {}
        for cmd, k in pairs(b.map) do keys[#keys + 1] = cmd .. "=" .. tostring(k[1]) .. "/" .. tostring(k[2]) end
        table.sort(keys)
        t[#t + 1] = table.concat(keys, ",")
    end
    local m = s.macros
    if m then
        for _, scope in ipairs({ "account", "char" }) do
            -- by name and text: the icon is not part of "changed" (an older copy keeps the icon SHOWN, see MacroIcon)
            for _, e in ipairs(m[scope]) do t[#t + 1] = e.name .. "#" .. e.body end
        end
    end
    local bars = s.bars
    if bars then
        for slot = 1, Snap.SLOTS do
            local e = bars.slots[slot]
            if e then t[#t + 1] = slot .. e.t .. tostring(e.id) .. tostring(e.name) end
        end
    end
    local cv = s.cvars
    if cv then
        local keys = {}
        for name, e in pairs(cv.list) do keys[#keys + 1] = name .. "=" .. tostring(e.v) end
        table.sort(keys)
        t[#t + 1] = table.concat(keys, ",")
    end
    return table.concat(t, "|")
end

--------------------------------------------------------------------------------
-- Comparing: a LOSS is the game throwing much of a part away at once, never one change the player made
--------------------------------------------------------------------------------
local function LayoutNames(em)
    local out = {}
    for _, l in ipairs(em and em.layouts or {}) do
        if l.layoutName then out[l.layoutName] = true end
    end
    return out
end

---What each part lost from `prev` to `cur`: { [part] = { count = n, names = {...} } }, only the parts that lost.
function Snap.Loss(prev, cur)
    local lost = {}
    if not (prev and cur) then return lost end
    -- Edit Mode: the player's layouts gone (the defect leaves only the game's presets), or most of them
    if prev.editmode and cur.editmode then
        local before, now = LayoutNames(prev.editmode), LayoutNames(cur.editmode)
        local nBefore, missing = 0, {}
        for name in pairs(before) do
            nBefore = nBefore + 1
            if not now[name] then missing[#missing + 1] = name end
        end
        table.sort(missing)
        local backToPreset = (tonumber(prev.editmode.active) or 0) > Snap.NUM_PRESETS
            and (tonumber(cur.editmode.active) or 0) <= Snap.NUM_PRESETS and #missing > 0
        -- a layout that is still there but lost frames (03/12/2026, the user's account: leaving Talebound kept "Otto"
        -- but took 11 of its frames away, the action bar and the bags among them)
        local broken = {}
        local nowByName = {}
        for _, l in ipairs(cur.editmode.layouts or {}) do if l.layoutName then nowByName[l.layoutName] = l end end
        for _, l in ipairs(prev.editmode.layouts or {}) do
            local n = l.layoutName and nowByName[l.layoutName]
            local a, b = #(l.systems or {}), n and #(n.systems or {}) or 0
            if n and a >= 5 and (a - b >= 3 or b < a * 0.85) then broken[#broken + 1] = l.layoutName end
        end
        table.sort(broken)
        if nBefore > 0 and (#missing * 2 >= nBefore or backToPreset or #broken > 0) then
            local names = {}
            for _, n in ipairs(missing) do names[#names + 1] = n end
            for _, n in ipairs(broken) do names[#names + 1] = n end
            lost.editmode = { count = #missing + #broken, names = names, broken = broken }
        end
    end
    -- Key bindings: most of the player's keys changed at once
    if prev.bindings and cur.bindings and prev.bindings.n >= 10 then
        local changed = 0
        for cmd, k in pairs(prev.bindings.map) do
            local now = cur.bindings.map[cmd]
            if not now or now[1] ~= k[1] or now[2] ~= k[2] then changed = changed + 1 end
        end
        local cmds = 0
        for _ in pairs(prev.bindings.map) do cmds = cmds + 1 end
        if changed >= math.max(5, cmds * 0.5) then lost.bindings = { count = changed } end
    end
    -- Macros: many gone or rewritten (the defect brought back macros from years before)
    if prev.macros and cur.macros then
        local n, changed = 0, 0
        for _, scope in ipairs({ "account", "char" }) do
            local now = {}
            for _, e in ipairs(cur.macros[scope]) do now[e.name] = e end
            for _, e in ipairs(prev.macros[scope]) do
                n = n + 1
                local m = now[e.name]
                if not m or m.body ~= e.body then changed = changed + 1 end
            end
        end
        if n >= 3 and changed >= math.max(3, n * 0.5) then lost.macros = { count = changed } end
    end
    -- Action bars (the same class and specialization only): most buttons empty at once
    if prev.bars and cur.bars and prev.bars.class == cur.bars.class and prev.bars.spec == cur.bars.spec
        and prev.bars.n >= 12 and cur.bars.n <= prev.bars.n * 0.5 then
        lost.bars = { count = prev.bars.n - cur.bars.n }
    end
    -- Options: many back to the game's default at once
    if prev.cvars and cur.cvars and prev.cvars.n >= 5 then
        local back = 0
        for name, e in pairs(prev.cvars.list) do
            local now = cur.cvars.list[name]
            if not now then back = back + 1 end
        end
        if back >= math.max(5, prev.cvars.n * 0.5) then lost.cvars = { count = back } end
    end
    return lost
end

--------------------------------------------------------------------------------
-- At login: ANY change of the Edit Mode, the key bindings or the macros since the last time the game was left
--------------------------------------------------------------------------------
-- (03/12/2026, the user) The player changes the setup only while playing, and a copy is taken when leaving: so what is
-- different at the next login was not the player. Measured that evening: leaving Talebound, the game brought back the
-- Edit Mode of 18:32 from its server instead of the one of 18:38 -- the boss warnings frame and a bar moved back, 2
-- frames, under the "big loss" bar of Snap.Loss. Here the Edit Mode, the bindings and the macros count to the last
-- change; the buttons and the options keep Snap.Loss's bar (the game itself fills buttons and options at login).
local function SystemKey(sys) return tostring(sys.system) .. "/" .. tostring(sys.systemIndex) end

local function SystemText(sys)
    local a = sys.anchorInfo or {}
    local t = { tostring(a.point), tostring(a.relativeTo), tostring(a.relativePoint), Offset(a.offsetX),
                Offset(a.offsetY), tostring(sys.isInDefaultPosition) }
    for _, st in ipairs(sys.settings or {}) do t[#t + 1] = tostring(st.setting) .. "=" .. tostring(st.value) end
    return table.concat(t, ",")
end

---A frame's name in the player's language, as the Edit Mode shows it ("Action Bar 1", "Bags"): the fields the game
---sets on each Edit Mode frame (systemNameString, addSystemIndexToName), only READ, never its methods (taint).
function Snap.FrameName(system, index)
    local EMF = G("EditModeManagerFrame")
    local list = EMF and rawget(EMF, "registeredSystemFrames")
    if type(list) == "table" then
        for _, f in ipairs(list) do
            if rawget(f, "system") == system and rawget(f, "systemIndex") == index then
                local name = rawget(f, "systemNameString")
                if type(name) == "string" and name ~= "" then
                    if rawget(f, "addSystemIndexToName") and index then
                        local ok, s = pcall(string.format, name, index)
                        if ok then return s end
                    end
                    return name
                end
            end
        end
    end
    return "#" .. tostring(system) .. (index and ("." .. tostring(index)) or "")
end

---The frames of a layout that differ (moved, changed, gone or new): their count and their names.
function Snap.FramesChanged(a, b)
    local before, keys = {}, {}
    for _, sys in ipairs(a.systems or {}) do before[SystemKey(sys)] = { SystemText(sys), sys } end
    local seen, names = {}, {}
    for _, sys in ipairs(b.systems or {}) do
        local k = SystemKey(sys)
        seen[k] = true
        if not before[k] or before[k][1] ~= SystemText(sys) then names[#names + 1] = Snap.FrameName(sys.system, sys.systemIndex) end
    end
    for k, e in pairs(before) do
        if not seen[k] then names[#names + 1] = Snap.FrameName(e[2].system, e[2].systemIndex) end
    end
    table.sort(names)
    return #names, names
end

---True when two Edit Mode readings hold the same layouts, frame by frame, as the game keeps them (Snap.Offset).
function Snap.SameLayouts(a, b)
    local la, lb = a.layouts or {}, b.layouts or {}
    if #la ~= #lb then return false end
    for i = 1, #la do
        if la[i].layoutName ~= lb[i].layoutName or la[i].layoutType ~= lb[i].layoutType then return false end
        if Snap.FramesChanged(la[i], lb[i]) > 0 then return false end
    end
    return true
end

function Snap.Changed(ref, cur)
    local lost = {}
    if not (ref and cur) then return lost end
    if ref.editmode and cur.editmode then
        local now = {}
        for _, l in ipairs(cur.editmode.layouts or {}) do if l.layoutName then now[l.layoutName] = l end end
        local names, broken, frames, frameNames, byLayout = {}, {}, 0, {}, {}
        for _, l in ipairs(ref.editmode.layouts or {}) do
            local n = l.layoutName and now[l.layoutName]
            if l.layoutName and not n then
                names[#names + 1] = l.layoutName
                byLayout[#byLayout + 1] = { name = l.layoutName, gone = true }
            elseif n then
                local c, which = Snap.FramesChanged(l, n)
                if c > 0 then
                    names[#names + 1] = l.layoutName
                    broken[#broken + 1] = l.layoutName
                    frames = frames + c
                    for _, w in ipairs(which) do frameNames[#frameNames + 1] = w end
                    byLayout[#byLayout + 1] = { name = l.layoutName, frames = which }
                end
            end
        end
        if #names > 0 then
            lost.editmode = { count = #names, names = names, broken = broken, frames = frames, frameNames = frameNames,
                              byLayout = byLayout }
        end
    end
    if ref.bindings and cur.bindings and ref.bindings.set == cur.bindings.set then
        local which = {}
        for cmd, k in pairs(ref.bindings.map) do
            local now = cur.bindings.map[cmd]
            if not now or now[1] ~= k[1] or now[2] ~= k[2] then which[#which + 1] = cmd end
        end
        for cmd in pairs(cur.bindings.map) do if not ref.bindings.map[cmd] then which[#which + 1] = cmd end end
        if #which > 0 then
            -- each binding's name in the player's language: the game's BINDING_NAME_<command>
            local names = {}
            for _, cmd in ipairs(which) do
                local n = G("BINDING_NAME_" .. cmd)
                names[#names + 1] = type(n) == "string" and n ~= "" and n or cmd
            end
            table.sort(names)
            lost.bindings = { count = #which, names = names }
        end
    end
    if ref.macros and cur.macros then
        local names = {}
        for _, scope in ipairs({ "account", "char" }) do
            local now = {}
            for _, e in ipairs(cur.macros[scope] or {}) do now[e.name] = e end
            for _, e in ipairs(ref.macros[scope] or {}) do
                local m = now[e.name]
                if not m or m.body ~= e.body then names[#names + 1] = e.name end
            end
        end
        table.sort(names)
        if #names > 0 then lost.macros = { count = #names, names = names } end
    end
    local big = Snap.Loss(ref, cur)
    lost.bars, lost.cvars = big.bars, big.cvars
    return lost
end

--------------------------------------------------------------------------------
-- Putting back (out of combat; the caller makes sure: ns.WhenSafe)
--------------------------------------------------------------------------------
local APPLY = {}

-- NO LAYOUT OF THE PLAYER IS LOST (13/12/2026, the user: "a regra desse addon é, não posso perder nada ou apagar sem o
-- consentimento do jogador"): saving layouts replaces the whole list, and a restore threw away the ones that were not in
-- the copy (the user's own "V2" and "V3", on 09/12). Now they stay, after the copy's, in the game's order (the account's,
-- then the character's: EditModeManager, MakeNewLayout).
local EMC = rawget(_G, "Constants") and rawget(_G, "Constants").EditModeConsts
Snap.MAX_LAYOUTS = EMC and tonumber(EMC.EditModeMaxLayoutsPerType) or 5

---The copy's layouts plus this character's that the copy does not have. Returns the list and whether it fits the game's
---limit of each type.
function Snap.MergeLayouts(now, em)
    local out, fits = {}, true
    local types, seen = {}, {}
    for _, from in ipairs({ em.layouts or {}, now and now.layouts or {} }) do
        for _, l in ipairs(from) do
            local t = l.layoutType or 0
            if not seen[t] then seen[t] = true types[#types + 1] = t end
        end
    end
    table.sort(types)
    for _, t in ipairs(types) do
        local list, left = {}, {}
        for _, l in ipairs(em.layouts or {}) do
            if (l.layoutType or 0) == t then
                list[#list + 1] = l
                left[l.layoutName or ""] = (left[l.layoutName or ""] or 0) + 1
            end
        end
        local mine = #list
        for _, l in ipairs(now and now.layouts or {}) do
            if (l.layoutType or 0) == t then
                local name, equal = l.layoutName or "", false
                for i = 1, #list do
                    if list[i].layoutName == l.layoutName and Snap.FramesChanged(list[i], l) == 0 then equal = true end
                end
                if equal then
                    -- already in the list
                elseif (left[name] or 0) > 0 then
                    left[name] = left[name] - 1          -- the one the copy puts back
                else
                    list[#list + 1] = l
                end
            end
        end
        if #list > mine and #list > Snap.MAX_LAYOUTS then fits = false end
        for _, l in ipairs(list) do out[#out + 1] = l end
    end
    return out, fits
end

---The Edit Mode: the copy's layouts and the player's others with the game's presets in front, the active one, the account
---settings. Returns true: the UI must be reloaded to show it. No room for all of them: nothing is written ("layouts").
function APPLY.editmode(em)
    local EM = G("C_EditMode")
    if not (EM and EM.SaveLayouts and em and em.layouts) then return false, "no api" end
    local layouts = {}
    local PM = G("EditModePresetLayoutManager")
    local okP, presets = pcall(function() return PM:GetCopyOfPresetLayouts() end)
    if okP and type(presets) == "table" then
        for _, p in ipairs(presets) do layouts[#layouts + 1] = p end
    end
    local front = #layouts
    local now = ReadEditMode()
    local merged, fits = Snap.MergeLayouts(now, em)
    if not fits then return false, "layouts" end
    local active = em.active
    local chosen = active and front > 0 and active > front and em.layouts[active - front]
    for i, l in ipairs(merged) do
        layouts[#layouts + 1] = Copy(l)
        if l == chosen then active = front + i end
    end
    -- exactly what is there already: nothing is written (03/12/2026, the layouts doubled when rewritten for nothing)
    if now and now.active == active and Snap.SameLayouts(now, { layouts = merged }) then return true end
    local ok, err = pcall(EM.SaveLayouts, { layouts = layouts, activeLayout = active })
    if not ok then return false, err end
    if active and EM.SetActiveLayout then pcall(EM.SetActiveLayout, active) end
    if em.account and EM.SetAccountSetting then
        for _, a in ipairs(em.account) do pcall(EM.SetAccountSetting, a.setting, a.value) end
    end
    return true, nil, true
end

function APPLY.bindings(b)
    if not (b and G("SetBinding") and G("SaveBindings")) then return false, "no api" end
    -- the keys that are not in the copy are cleared, then the copy's keys are bound
    for i = 1, GetNumBindings() do
        local cmd, _, k1, k2 = GetBinding(i)
        local want = b.map[cmd]
        for _, k in ipairs({ k1, k2 }) do
            if k and not (want and (want[1] == k or want[2] == k)) then pcall(SetBinding, k) end
        end
    end
    for cmd, keys in pairs(b.map) do
        for i = 1, 2 do
            if keys[i] then pcall(SetBinding, keys[i], cmd) end
        end
    end
    local set = b.set or (G("GetCurrentBindingSet") and GetCurrentBindingSet()) or 1
    pcall(SaveBindings, set)
    return true
end

-- NO MACRO OF THE PLAYER IS EVER LOST (13/12/2026, the user: "de macros, não podemos apagar nada, chegou no limite, para e
-- avisa"). The game sorts the list by name at each macro created, so every place read before belongs to another macro
-- after it (measured in the user's own copies): the list is read again after each write. At the limit it stops, and
-- Snap.macrosFull says how many stayed out.
---The place in `list` of a copy's macro: the one with the same name and text; else the `nth` of that name; else nil.
local function FindMacro(list, e, nth)
    local n, same
    local seen = 0
    for i, x in ipairs(list) do
        if x.name == e.name then
            if x.body == e.body then return i, true end
            seen = seen + 1
            if seen == nth then n, same = i, false end
        end
    end
    return n, same
end

---The icon of a copy's macro is another one (only a copy that kept the macro's own icon can say it, see MacroIcon).
local function IconDiffers(m, e, there) return m.kept and e.icon ~= nil and there.icon ~= e.icon or false end

---Takes away the macros the player chose to let go: each one only if it is still as the player saw it (name and text).
function Snap.RemoveMacros(leave)
    local n = 0
    if not G("DeleteMacro") then return n end
    for _, e in ipairs(leave or {}) do
        for i, x in ipairs(ReadMacros()[e.scope]) do
            if x.name == e.name and x.body == e.body then
                if pcall(DeleteMacro, (e.scope == "char" and Snap.MAX_ACCOUNT_MACROS or 0) + i) then n = n + 1 end
                break
            end
        end
    end
    return n
end

function APPLY.macros(m)
    if not (m and G("GetMacroInfo") and G("CreateMacro") and G("EditMacro")) then return false, "no api" end
    local failed, full, left = 0, 0, {}
    local now = ReadMacros()
    for _, scope in ipairs({ "account", "char" }) do
        local perChar = scope == "char"
        local base = perChar and Snap.MAX_ACCOUNT_MACROS or 0
        local limit = perChar and Snap.MAX_CHARACTER_MACROS or Snap.MAX_ACCOUNT_MACROS
        local count = {}
        for _, e in ipairs(m[scope] or {}) do
            count[e.name] = (count[e.name] or 0) + 1
            local i, same = FindMacro(now[scope], e, e.nth or count[e.name])
            local ok = true
            if i and not same and e.was ~= nil and now[scope][i].body ~= e.was then
                -- not the text the player agreed to replace (changed while the fight held the restore): it asks again
                ok, left[#left + 1] = false, e.key
            elseif i and not (same and not IconDiffers(m, e, now[scope][i])) then
                -- an older copy (icon shown, not kept): the macro keeps its own icon (nil leaves it as it is)
                ok = pcall(EditMacro, base + i, e.name, m.kept and e.icon or nil, e.body)
                now = ReadMacros()
            elseif not i and #now[scope] >= limit then
                ok, full, left[#left + 1] = false, full + 1, e.key
            elseif not i then
                ok = pcall(CreateMacro, e.name, e.icon, e.body, perChar)
                now = ReadMacros()
            end
            if not ok then failed = failed + 1 end
        end
    end
    Snap.macrosFull, Snap.macrosLeft = full, left
    return true, failed > 0 and failed or nil
end

--------------------------------------------------------------------------------
-- Which macros (13/12/2026, the user: copying from one character to another took every macro, and the game has a limit
-- of them: let the player choose which ones, or none)
--------------------------------------------------------------------------------
Snap.ReadMacros = ReadMacros

---Every macro of a copy, the account's first: { { key, scope, name, icon, body } ... }. The key is the scope, the name
---and which one of that name it is (two macros may have the same name).
function Snap.MacroList(m)
    local out = {}
    for _, scope in ipairs({ "account", "char" }) do
        local seen = {}
        for _, e in ipairs(m and m[scope] or {}) do
            seen[e.name] = (seen[e.name] or 0) + 1
            out[#out + 1] = { key = scope .. "\0" .. e.name .. "\0" .. seen[e.name], scope = scope, name = e.name,
                              icon = e.icon, body = e.body, nth = seen[e.name] }
        end
    end
    return out
end

---The copy's macros without the ones in `skip` (a set of keys). The copy itself is never changed. With a `plan` (the
---states and what is there, of Snap.MacroPlan), each one says what the player saw in its place: `was`, the text, or false.
function Snap.PickMacros(m, skip, plan)
    if not plan and not (m and skip and next(skip)) then return m end
    local out = { kept = m.kept, account = {}, char = {} }
    for _, e in ipairs(Snap.MacroList(m)) do
        -- which one of that name it was goes along: without the ones left out, counting again would point to another
        if not skip[e.key] then
            local there = plan and plan.there[e.key]
            table.insert(out[e.scope], { name = e.name, icon = e.icon, body = e.body, nth = e.nth, key = e.key,
                                         was = plan and (there and there.body or false) or nil })
        end
    end
    return out
end

---What restoring these macros does to the macros `now` (as ReadMacros gives them), with the ones in `leave` (keys of
---`now`) gone: the state of each key ("new", "same", "text" when the text of one of that name is replaced, "icon" when only
---its icon is); per scope, how many there are now, leave, go in, the total, the limit and how many are over it; and the
---macro each one meets here: { key, body }.
function Snap.MacroPlan(m, skip, now, leave)
    local states, room, there = {}, {}, {}
    local limit = { account = Snap.MAX_ACCOUNT_MACROS, char = Snap.MAX_CHARACTER_MACROS }
    local keys = { account = {}, char = {} }
    for scope, max in pairs(limit) do
        room[scope] = { copy = 0, now = #(now and now[scope] or {}), leave = 0, new = 0, limit = max }
    end
    for _, e in ipairs(Snap.MacroList(now)) do
        table.insert(keys[e.scope], e.key)
        if leave and leave[e.key] then room[e.scope].leave = room[e.scope].leave + 1 end
    end
    for _, e in ipairs(Snap.MacroList(m)) do
        local list = now and now[e.scope] or {}
        local i, same = FindMacro(list, e, e.nth)
        local state = not i and "new" or not same and "text" or IconDiffers(m, e, list[i]) and "icon" or "same"
        states[e.key] = state
        if i then there[e.key] = { key = keys[e.scope][i], body = list[i].body } end
        local r = room[e.scope]
        r.copy = r.copy + 1
        if state == "new" and not (skip and skip[e.key]) then r.new = r.new + 1 end
    end
    for _, r in pairs(room) do
        r.total = r.now - r.leave + r.new
        r.over = r.new > 0 and math.max(0, r.total - r.limit) or 0
    end
    return states, room, there
end

local function PickUp(e)
    local CS, CI = G("C_Spell"), G("C_Item")
    if e.t == "spell" then
        if CS and CS.PickupSpell then return pcall(CS.PickupSpell, e.id) end
        return pcall(G("PickupSpell"), e.id)
    elseif e.t == "macro" then
        return pcall(G("PickupMacro"), e.name or e.id)
    elseif e.t == "item" then
        if CI and CI.PickupItem then return pcall(CI.PickupItem, e.id) end
        return pcall(G("PickupItem"), e.id)
    elseif e.t == "summonmount" then
        local MJ = G("C_MountJournal")
        local ok, _, spellID = pcall(MJ and MJ.GetMountInfoByID or function() end, e.id)
        if ok and spellID and CS and CS.PickupSpell then return pcall(CS.PickupSpell, spellID) end
    elseif e.t == "summonpet" then
        local PJ = G("C_PetJournal")
        if PJ and PJ.PickupPet then return pcall(PJ.PickupPet, e.id) end
    elseif e.t == "equipmentset" then
        local ES = G("C_EquipmentSet")
        if ES and ES.GetEquipmentSetID and ES.PickupEquipmentSet then
            local ok, id = pcall(ES.GetEquipmentSetID, e.id)
            if ok and id then return pcall(ES.PickupEquipmentSet, id) end
        end
    end
    return false
end

---The action buttons, slot by slot (only the slots that differ). Returns how many could not be put back.
function APPLY.bars(b)
    if not (b and G("PlaceAction") and G("PickupAction") and G("ClearCursor")) then return false, "no api" end
    local failed = 0
    for slot = 1, Snap.SLOTS do
        local want = b.slots[slot]
        local t, id = GetActionInfo(slot)
        local same = want and t == want.t and id == want.id or (not want and not t)
        if not same then
            ClearCursor()
            if want then
                PickUp(want)
                local onCursor = G("GetCursorInfo") and GetCursorInfo()
                if onCursor then PlaceAction(slot) else failed = failed + 1 end
            else
                PickupAction(slot)
            end
            ClearCursor()
        end
    end
    return true, failed > 0 and failed or nil
end

---The options: the copy's values; the ones changed since (and not the game's bookkeeping) back to the default.
---`onlyChar`: the character's options only (giving one character's options to the others).
function APPLY.cvars(cv, onlyChar)
    local set = G("SetCVar") or (G("C_CVar") and G("C_CVar").SetCVar)
    if not (cv and set) then return false, "no api" end
    for name, e in pairs(cv.list) do
        if not onlyChar or e.c then
            local value = CVarInfo(name)
            if value ~= nil and value ~= e.v then pcall(set, name, e.v) end
        end
    end
    if not onlyChar then
        local now = ReadCVars()
        for name in pairs(now and now.list or {}) do
            if not cv.list[name] then
                local _, default = CVarInfo(name)
                if default ~= nil then pcall(set, name, default) end
            end
        end
    end
    return true
end

Snap.APPLY = APPLY

---Puts the chosen parts of a copy back. Returns { [part] = { ok, problem } } and whether the UI must be reloaded.
function Snap.Apply(s, parts)
    local result, reload = {}, false
    for _, part in ipairs(Snap.PARTS) do
        if parts[part] and s[part] then
            if part == "bars" and s.bars.class then
                -- another class's buttons would be spells this character does not have
                local _, _, cls = pcall(G("UnitClass") or function() end, "player")
                if cls ~= s.bars.class then result.bars = { ok = false, problem = "class" } end
            end
            if not result[part] then
                local ok, a, b, c = pcall(APPLY[part], s[part])
                result[part] = { ok = ok and a, problem = (not ok and a) or b }
                if ok and c then reload = true end
            end
        end
    end
    return result, reload
end
