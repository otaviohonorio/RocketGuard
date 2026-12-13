-- RocketGuard | Guard.lua
-- The copies and the watch. Every copy is a version in RocketGuardDB.versions: "named" (the player saved it: "Otto
-- v2"), "auto" (taken by itself at login and when leaving, when the setup changed and nothing was lost; the last one of
-- each character is its LAST GOOD copy; 3 kept by default, the player chooses) and "before" (how the setup was just before a restore: the undo).
-- At login (and /reload) it waits for the Edit Mode to load, reads the setup and compares it with the character's last
-- good copy (Snapshot.lua, Snap.Loss): a big loss at once opens the window with what was lost and the choice to put it
-- back; no loss, the copy becomes the new last good one. In another game mode (Talebound) it does nothing.
local ADDON, ns = ...
local L = ns.L
local Snap = ns.Snap

local Guard = {}
ns.Guard = Guard

Guard.SETTLE = 4        -- seconds after the Edit Mode loaded, before reading (the bindings and macros arrive late)
Guard.KEEP_BEFORE = 5   -- undo copies kept per character

Guard.lost = nil        -- { prev = version, cur = copy, parts = Snap.Loss(...) } while the player has not decided
Guard.ready = false     -- the first look of this session is done

local function Versions() return ns.db.versions end

---The versions, newest first (optionally only one kind or one character's).
function Guard.List(kind, char)
    local out = {}
    for _, v in ipairs(Versions()) do
        if (not kind or v.kind == kind) and (not char or v.char == char) then out[#out + 1] = v end
    end
    table.sort(out, function(a, b)
        if (a.time or 0) ~= (b.time or 0) then return (a.time or 0) > (b.time or 0) end
        return (a.id or 0) > (b.id or 0)
    end)
    return out
end

function Guard.Find(id)
    for i, v in ipairs(Versions()) do
        if v.id == id then return v, i end
    end
end

local function Char(key)
    key = key or Snap.CharKey()
    if not key then return {} end
    ns.db.chars[key] = type(ns.db.chars[key]) == "table" and ns.db.chars[key] or {}
    return ns.db.chars[key]
end
Guard.Char = Char

---This character's last good copy.
function Guard.LastGood(key)
    local c = Char(key)
    return c.good and Guard.Find(c.good) or nil
end

-- PINNED VERSIONS (03/12/2026, the user: "os 3 gravados fica por char, pessoal costuma ter muitos chars, isso vai ficar
-- gigante, podemos fixar alguns e a rolagem começar a partir dali"): a pinned version stays at the top of the list, out
-- of the scroll, and the rotation of automatic copies never takes it. The player's named versions start pinned; any
-- version can be pinned or unpinned (the game's words: "Pin" / "Unpin", its Recent Allies list).
function Guard.IsPinned(v)
    if v.pinned ~= nil then return v.pinned and true or false end
    return v.kind == "named"
end

function Guard.Pin(id, on)
    local v = Guard.Find(id)
    if not v then return end
    v.pinned = on and true or false
    if ns.RefreshWindow then ns.RefreshWindow() end
end

local function Prune(kind, char, keep)
    local list, n = Guard.List(kind, char), 0
    for _, v in ipairs(list) do
        if not Guard.IsPinned(v) then
            n = n + 1
            if n > keep then
                local _, at = Guard.Find(v.id)
                if at then table.remove(Versions(), at) end
            end
        end
    end
end

---The "before" copies made before they were marked (the first versions): one whose Edit Mode, bindings or macros were
---different from the last automatic copy before it was the state the game had changed -- what was restored over. The
---user, 03/12/2026: the old "Before restoring" ones stayed without the red.
function Guard.MarkOldBefores()
    for _, v in ipairs(Versions()) do
        -- checkedOld 2: the rule of 03/12 (night) -- a "before" with no copy before it counts as changed by the game
        if v.kind == "before" and v.gameChanged == nil and v.checkedOld ~= 2 then
            v.checkedOld = 2
            local prev
            for _, a in ipairs(Versions()) do
                if a.kind == "auto" and a.char == v.char and (a.time or 0) <= (v.time or 0)
                    and (not prev or (a.time or 0) > (prev.time or 0)
                         or ((a.time or 0) == (prev.time or 0) and (a.id or 0) > (prev.id or 0))) then prev = a end
            end
            -- no copy before it: the first version kept "before" copies only when restoring over a change the game made
            if not prev then
                v.gameChanged = true
            else
                local c = Snap.Changed(prev, v)
                if c.editmode or c.bindings or c.macros then v.gameChanged = true end
            end
        end
    end
end

---Each character's automatic copies down to the limit the player chose (3 by default).
function Guard.PruneAll()
    for key in pairs(ns.db.chars) do Prune("auto", key, math.max(1, tonumber(ns.db.autoKeep) or 3)) end
    if ns.RefreshWindow then ns.RefreshWindow() end
end

---Keeps a copy as a version. `kind`: "named", "auto" or "before".
function Guard.Save(copy, kind, name)
    copy.id = ns.db.nextId
    ns.db.nextId = ns.db.nextId + 1
    copy.kind = kind
    copy.name = name
    copy.sig = copy.sig or Snap.Signature(copy)
    table.insert(Versions(), copy)
    if kind == "auto" then
        Char(copy.char).good = copy.id
        Prune("auto", copy.char, math.max(1, tonumber(ns.db.autoKeep) or 3))
    elseif kind == "before" then
        Prune("before", copy.char, Guard.KEEP_BEFORE)
    end
    if ns.RefreshWindow then ns.RefreshWindow() end
    return copy
end

---The named version with this name (the player's own, any character), or nil.
function Guard.Named(name)
    for _, v in ipairs(Versions()) do
        if v.kind == "named" and v.name == name then return v end
    end
end

---Saves the setup as it is now under a name: the version with that name is UPDATED (same place in the list), else a
---new one is made. (03/12/2026, the user: saving again "Otto v1" made a second "Otto v1".)
function Guard.SaveNamed(name)
    local copy = Snap.Capture()
    local old = Guard.Named(name)
    if not old then return Guard.Save(copy, "named", name), false end
    for _, part in ipairs(Snap.PARTS) do old[part] = copy[part] end
    old.time, old.char = copy.time, copy.char
    old.sig = Snap.Signature(copy)
    if ns.RefreshWindow then ns.RefreshWindow() end
    return old, true
end

---An automatic copy, only when the setup is different from the last good one.
function Guard.SaveAuto(copy)
    copy.sig = Snap.Signature(copy)
    local good = Guard.LastGood(copy.char)
    if good and good.sig == copy.sig then return good end
    return Guard.Save(copy, "auto")
end

function Guard.Delete(id)
    local v, at = Guard.Find(id)
    if not at then return end
    table.remove(Versions(), at)
    local c = Char(v.char)
    if c.good == id then
        local list = Guard.List("auto", v.char)
        c.good = list[1] and list[1].id or nil
    end
    if ns.RefreshWindow then ns.RefreshWindow() end
end

function Guard.Rename(id, name)
    local v = Guard.Find(id)
    if v and type(name) == "string" and name ~= "" then
        v.name = name
        if v.kind == "auto" then v.kind = "named" end    -- a name keeps it: automatic copies are pruned
        if ns.RefreshWindow then ns.RefreshWindow() end
    end
end

--------------------------------------------------------------------------------
-- Restoring
--------------------------------------------------------------------------------
-- the game's own words for each part, in the player's language (GlobalStrings)
Guard.PART_NAMES = {
    editmode = ns.G("HUD_EDIT_MODE_MENU", "Edit Mode"),
    bindings = ns.G("KEY_BINDINGS", "Key Bindings"),
    macros = ns.G("MACROS", "Macros"),
    bars = ns.G("ACTIONBARS_LABEL", "Action Bars"),
    cvars = ns.G("GAMEOPTIONS_MENU", "Options"),
}

-- (03/12/2026, the user: "clico e nada acontece") RELOADING IS PROTECTED: the reload called from our click was blocked
-- ([ADDON_ACTION_BLOCKED] 'RocketGuard' tried to call the protected function 'Reload()', 19:08). What reloads is a
-- SECURE button of the game running "/reload" as a macro, from the player's own click -- the pattern of the Rocket
-- Swap's Load button (UIPanelButtonTemplate + SecureActionButtonTemplate, our bronze skin). It sits over the question
-- box's first button (Style.lua is the family's shared file: not changed). Set up out of combat only.
local reloadButton
function Guard.AskReload(key, text, yes)
    if not (ns.Style and ns.Style.Ask) then return ns.Print(L["Type /reload to see %s back."]:format(Guard.PART_NAMES.editmode)) end
    ns.Style.Ask(key, { text = text, buttons = { { text = yes }, { text = L["Later"] } } })
    local f = ns.Style.AskFrame and ns.Style.AskFrame()
    local under = f and f.buttons and f.buttons[1]
    if not under or (InCombatLockdown and InCombatLockdown()) then return end
    if not reloadButton then
        reloadButton = CreateFrame("Button", "RocketGuardReloadButton", f, "UIPanelButtonTemplate, SecureActionButtonTemplate")
        ns.Style.SkinButton(reloadButton)
        reloadButton:RegisterForClicks("AnyUp")
        reloadButton:SetAttribute("useOnKeyDown", false)
        reloadButton:SetAttribute("type", "macro")
        reloadButton:SetAttribute("macrotext", "/reload")
        reloadButton:SetFrameLevel((f:GetFrameLevel() or 1) + 10)
        f:HookScript("OnHide", function()
            if not (InCombatLockdown and InCombatLockdown()) then reloadButton:Hide() end
        end)
    end
    reloadButton:ClearAllPoints()
    reloadButton:SetAllPoints(under)
    reloadButton:SetText(yes)
    reloadButton:Show()
end

local function AskReload()
    Guard.AskReload("ROCKETGUARD_RELOAD",
        L["%s is back. The interface must be reloaded to show it."]:format(Guard.PART_NAMES.editmode),
        ns.G("RELOADUI", "Reload UI"))
end

---What could not be put back, in the player's words. The macros that met the game's limit are told apart: the copy
---stopped there and nothing of the player's was deleted.
local function Problem(part, n, out)
    if part == "macros" and (Snap.macrosFull or 0) > 0 then
        out[#out + 1] = L["Macro limit reached: %d not copied. None of your macros was deleted."]:format(Snap.macrosFull)
        n = n - Snap.macrosFull
    end
    if n > 0 then out[#out + 1] = L["%s: %d could not be put back"]:format(Guard.PART_NAMES[part], n) end
end

---The macros that stayed out halfway (the game's limit met, or one changed meanwhile) go back to the player: what to take
---out, what to put in, or leave it so. `again(pick)` goes on; `done()` runs when it ends there.
local function AskLeft(from, macros, pick, again, done)
    local left = Snap.macrosLeft
    if not (pick and ns.AskLeft and left and #left > 0) then return done() end
    ns.AskLeft(from, macros, left, again, done)
end

---Puts the chosen parts of a version back (out of combat), keeping first how it was (the undo). `pick`: the player's
---choice of macros (Window.lua: the ones that go in, the ones that leave). `rest`: going on with what stayed out.
function Guard.Restore(v, parts, quiet, pick, rest)
    if not v then return end
    local from, which = v, {}
    for k, on in pairs(parts) do which[k] = on end
    if which.macros and v.macros and pick then
        from = setmetatable({ macros = pick.macros }, { __index = v })
        if #pick.macros.account + #pick.macros.char + #pick.leave == 0 then which.macros = nil end
    end
    Snap.macrosFull, Snap.macrosLeft = 0, {}
    ns.WhenSafe(function()
        -- the copy of how it was: when the restore answers a change the game made, that state IS what the game broke
        -- (the user, 03/12/2026: the list must say so, in red)
        if not rest then
            local before = Guard.Save(Snap.Capture(), "before", L["Before restoring"])
            before.gameChanged = Guard.lost ~= nil or nil
        end
        if which.macros and pick then Snap.RemoveMacros(pick.leave) end
        local result, reload = Snap.Apply(from, which)
        reload = reload or rest and rest.reload
        Guard.lost = nil
        local done, problems = {}, {}
        for _, part in ipairs(Snap.PARTS) do
            local r = result[part]
            if r and r.ok then
                done[#done + 1] = Guard.PART_NAMES[part]
                if type(r.problem) == "number" then
                    Problem(part, r.problem, problems)
                end
            elseif r then
                problems[#problems + 1] = r.problem == "class"
                    and L["%s: the copy is of another class"]:format(Guard.PART_NAMES[part])
                    or r.problem == "layouts"
                    and L["%s: your layouts and the copy's do not fit together (the limit is %d). Nothing was changed: delete one of yours and restore again."]:format(Guard.PART_NAMES[part], Snap.MAX_LAYOUTS)
                    or L["%s: the game refused"]:format(Guard.PART_NAMES[part])
            end
        end
        if not quiet then
            if #done > 0 then ns.Print(L["Restored from %s: %s."]:format(Guard.VersionName(v), table.concat(done, ", "))) end
            for _, p in ipairs(problems) do ns.Print(p) end
        end
        if ns.RefreshWindow then ns.RefreshWindow() end
        AskLeft(Guard.VersionName(v), v.macros, which.macros and pick,
            function(more) Guard.Restore(v, { macros = true }, quiet, more, { reload = reload }) end,
            function() if reload then AskReload() end end)
    end)
end

---Restores, but asks first when the version is a "before" copy: that is the state before a fix, and putting it back
---brings the problem back (the user, 03/12/2026: "o usuário entenda que esse antes de restaurar pode ser um problema").
function Guard.ConfirmRestore(v, parts, pick)
    if v.kind ~= "before" or not (ns.Style and ns.Style.Ask) then return Guard.Restore(v, parts, nil, pick) end
    ns.Style.Ask("ROCKETGUARD_RESTORE_BEFORE", {
        text = L["%s keeps the state from before the fix. If you restore it, the problem comes back. Restore it anyway?"]:format(Guard.VersionName(v)),
        buttons = { { text = L["Restore anyway"], onClick = function() Guard.Restore(v, parts, nil, pick) end },
                    { text = ns.G("CANCEL", "Cancel") } },
    })
end

---Undoes the last restore of this character.
function Guard.Undo()
    local before = Guard.List("before", Snap.CharKey())[1]
    if not before then return ns.Print(L["There is no restore to undo."]) end
    local parts = {}
    for _, p in ipairs(Snap.PARTS) do parts[p] = true end
    -- the macros it would replace are shown first, marked: undoing is what the player asked for
    if ns.RestoreAsking then
        return ns.RestoreAsking(before, parts, { id = "undo", mark = true, go = function(pick) Guard.Restore(before, parts, nil, pick) end })
    end
    Guard.Restore(before, parts)
end

---Keeps the setup as it is now (the loss was the player's own change).
function Guard.Keep()
    local cur = Guard.lost and Guard.lost.cur
    Guard.lost = nil
    if cur then Guard.SaveAuto(cur) end
    if ns.RefreshWindow then ns.RefreshWindow() end
end

---A version's name for the player: its own, or the date of an automatic copy.
function Guard.VersionName(v)
    local when = date("%d/%m %H:%M", v.time or 0)
    if v.kind == "named" and v.name then return v.name end
    if v.kind == "before" and v.gameChanged then return L["Changed by the game (%s)"]:format(when) end
    if v.kind == "before" then return L["Before the restore (%s)"]:format(when) end
    return L["Automatic copy (%s)"]:format(when)
end

---The line under the title and in the minimap tooltip.
function Guard.StateText()
    if Guard.lost then return L["Setup lost: choose what to put back"] end
    local good = ns.db and Guard.LastGood()
    if good then return L["Last good copy: %s"]:format(date("%d/%m %H:%M", good.time or 0)) end
    return L["No copy of this character yet"]
end

--------------------------------------------------------------------------------
-- One character's options for all
--------------------------------------------------------------------------------
---Gives this character's options (the ones the game keeps per character) to every other character: each one gets them
---at its next login.
-- (03/12/2026, the user) WHAT TO COPY, chosen in boxes ("Mark all" ticks every one): the options the game keeps per
-- character, the character's macros, its own key bindings and its action bar buttons (only to characters of the same
-- class: they are its spells). Each character gets them at its next login -- an addon only acts on the character in
-- play -- and the window lists who already got them.
Guard.SHARE_PARTS = { "cvars", "macros", "bindings", "bars" }

---The characters where the chosen macros do not fit, by the last copy of each one: { { char, over } ... }. The player
---sees it before copying; a character without a copy yet is not judged.
function Guard.NoRoom(m, skip)
    local out, me = {}, Snap.CharKey()
    for key in pairs(ns.db.chars) do
        local last = key ~= me and Guard.LastGood(key)
        if last and last.macros then
            local _, room = Snap.MacroPlan(m, skip, last.macros)
            if room.char.over > 0 then out[#out + 1] = { char = key, over = room.char.over } end
        end
    end
    table.sort(out, function(a, b) return a.char < b.char end)
    return out
end

---Gives this character's chosen parts to every other character. `parts` = { cvars = true, macros = true, ... }; `skip`:
---the macros the player left out.
function Guard.Share(parts, skip)
    parts = parts or { cvars = true }
    local cur = Snap.Capture()
    local share = { from = cur.char, time = time(), parts = {} }
    if parts.cvars then
        local list = {}
        for name, e in pairs(cur.cvars and cur.cvars.list or {}) do
            if e.c then list[name] = e end
        end
        share.cvars = { list = list }
        share.parts.cvars = true
    end
    if parts.macros and cur.macros then
        share.macros = { account = {}, char = Snap.PickMacros(cur.macros, skip).char }
        share.parts.macros = true
    end
    -- the character's own set only: the account's bindings are already the same on every character
    if parts.bindings and cur.bindings and cur.bindings.set == 2 then
        share.bindings = cur.bindings
        share.parts.bindings = true
    end
    if parts.bars and cur.bars then
        share.bars = cur.bars
        share.parts.bars = true
    end
    ns.db.share = share
    local c = Char()
    c.shareApplied, c.shareAt = share.time, share.time
    ns.Print(L["%s's setup goes to every other character at its next login."]:format(cur.char or "?"))
    if ns.RefreshWindow then ns.RefreshWindow() end
    return share
end

function Guard.StopShare()
    ns.db.share = nil
    if ns.RefreshWindow then ns.RefreshWindow() end
end

---Who already got the copy: { { char, done = time or nil, from = true } ... } of every character the addon has seen.
function Guard.ShareStatus()
    local share = ns.db.share
    local out, done, total = {}, 0, 0
    if not share then return out, 0, 0 end
    for key, c in pairs(ns.db.chars) do
        local e = { char = key, from = key == share.from }
        if c.shareApplied == share.time and not e.from then e.done = c.shareAt end
        out[#out + 1] = e
        if not e.from then
            total = total + 1
            if e.done then done = done + 1 end
        end
    end
    table.sort(out, function(a, b)
        if a.from ~= b.from then return a.from end
        return a.char < b.char
    end)
    return out, done, total
end

local function FinishShare(share, pick, rest)
    ns.WhenSafe(function()
        -- stopped or replaced by another copy while the player was choosing
        if ns.db.share ~= share then return end
        local c = Char()
        local got, problems = {}, {}
        local macros = pick and pick.macros
        Snap.macrosFull, Snap.macrosLeft = 0, {}
        -- how this character was, to undo: nothing of it is replaced without a copy
        if not rest then Guard.Save(Snap.Capture(), "before", L["Before restoring"]) end
        local function Left(part, _, n)
            if type(n) == "number" then Problem(part, n, problems) end
        end
        if share.cvars and not rest then Snap.APPLY.cvars(share.cvars, true) got[#got + 1] = Guard.PART_NAMES.cvars end
        if pick then Snap.RemoveMacros(pick.leave) end
        if macros and (#macros.account + #macros.char) > 0 then
            Left("macros", Snap.APPLY.macros(macros))
            got[#got + 1] = Guard.PART_NAMES.macros
        end
        if share.bindings and not rest then Snap.APPLY.bindings(share.bindings) got[#got + 1] = Guard.PART_NAMES.bindings end
        if share.bars and not rest then
            local _, _, cls = pcall(rawget(_G, "UnitClass") or function() end, "player")
            if cls == share.bars.class then
                Left("bars", Snap.APPLY.bars(share.bars))
                got[#got + 1] = Guard.PART_NAMES.bars
            end
        end
        c.shareApplied, c.shareAt = share.time, time()
        if #got > 0 then
            ns.Print(L["%s's setup was copied to this character: %s."]:format(share.from or "?", table.concat(got, ", ")))
        end
        for _, p in ipairs(problems) do ns.Print(p) end
        if ns.RefreshWindow then ns.RefreshWindow() end
        AskLeft(share.from or "?", share.macros, pick, function(more) FinishShare(share, more, true) end, function() end)
    end)
end

---This character gets the copy at login. Macros that do not fit, or that would replace one of this character's, stop it:
---the list opens here and nothing is copied until the player answers (closed without an answer, it asks next time).
local function ApplyShare()
    local share = ns.db.share
    local key = Snap.CharKey()
    if not (share and key and share.from ~= key) then return end
    if Char(key).shareApplied == share.time then return end
    ns.WhenSafe(function()
        local ask = false
        if share.macros and ns.AskShare then
            local states, room = Snap.MacroPlan(share.macros, nil, Snap.ReadMacros())
            ask = room.char.over > 0   -- no room
            for _, st in pairs(states) do if st == "text" or st == "icon" then ask = true end end
        end
        if not ask then return FinishShare(share, share.macros and { macros = share.macros, leave = {} }) end
        ns.Print(L["%s's macros wait for you: some do not fit or would replace one of yours. Nothing was copied yet."]:format(share.from or "?"))
        ns.AskShare(share, function(pick) FinishShare(share, pick) end)
    end)
end

--------------------------------------------------------------------------------
-- The watch
--------------------------------------------------------------------------------
---What the setup was when the game was last left, as seen from this character: the ACCOUNT's parts (its Edit Mode
---layouts, the account's key bindings and macros) from the newest copy of any character -- they are shared, a change made
---on another character is not a loss here --, the CHARACTER's parts (its own layouts, the active layout, its bindings
---when it has its own set, its macros, buttons and options) from its own last good copy. nil without any copy.
function Guard.Reference(key)
    local own = Guard.LastGood(key)
    local newest
    for _, v in ipairs(Versions()) do
        if v.kind == "auto" and (not newest or (v.time or 0) > (newest.time or 0)) then newest = v end
    end
    local all = newest or own
    if not all then return nil end
    own = own or {}
    local E = rawget(_G, "Enum") and rawget(_G, "Enum").EditModeLayoutType
    local CHARACTER = E and E.Character or 2
    local ref = { id = own.id, time = math.max(all.time or 0, own.time or 0), char = key, synthetic = true,
                  bars = own.bars, cvars = own.cvars }
    if all.editmode then
        local layouts = {}
        for _, l in ipairs(all.editmode.layouts or {}) do
            if l.layoutType ~= CHARACTER then layouts[#layouts + 1] = l end
        end
        for _, l in ipairs(own.editmode and own.editmode.layouts or {}) do
            if l.layoutType == CHARACTER then layouts[#layouts + 1] = l end
        end
        ref.editmode = { layouts = layouts, active = own.editmode and own.editmode.active or all.editmode.active,
                         account = all.editmode.account }
    end
    -- the bindings: the account's set from the newest copy that used it; a character's own set from its copy
    if own.bindings and own.bindings.set == 2 then
        ref.bindings = own.bindings
    else
        local b
        for _, v in ipairs(Versions()) do
            if v.kind == "auto" and v.bindings and v.bindings.set ~= 2 and (not b or (v.time or 0) > (b.time or 0)) then b = v end
        end
        ref.bindings = b and b.bindings or nil
    end
    if all.macros then
        ref.macros = { account = all.macros.account, char = own.macros and own.macros.char or {} }
    end
    return ref
end

---Reads the setup and compares it with the last good copy. A loss opens the window; else the copy is kept.
function Guard.Check(opening)
    if not ns.db or not Snap.Standard() then return end
    local cur = Snap.Capture()
    if not cur.char then return end
    -- at login: any change of the Edit Mode, bindings or macros since the game was left (Snap.Changed); later in the
    -- session (/rg check): only a big loss at once (Snap.Loss)
    local good = opening and Guard.Reference(cur.char) or Guard.LastGood(cur.char)
    local parts = good and (opening and Snap.Changed(good, cur) or Snap.Loss(good, cur)) or {}
    if next(parts) then
        Guard.lost = { prev = good, cur = cur, parts = parts }
        if ns.db.watch ~= false and ns.ShowWindow then ns.ShowWindow() end
        if ns.RefreshWindow then ns.RefreshWindow() end
        return parts
    end
    local first = not ns.db.welcomed and #Versions() == 0
    if not Guard.lost then Guard.SaveAuto(cur) end
    if opening then ApplyShare() end
    -- (03/12/2026, the user) THE FIRST TIME: the window opens by itself so the player saves a version with a name of
    -- theirs right away (the automatic copy is already taken; a named one is never pruned)
    if first then
        ns.db.welcomed = true
        Guard.welcome = true
        if ns.ShowWindow then ns.ShowWindow() end
    end
    return nil
end

local function FirstLook()
    if Guard.ready then return end
    C_Timer.After(Guard.SETTLE, function()
        if Guard.ready then return end
        Guard.ready = true
        Guard.SeeActive()
        -- two named versions with the same name (made before saving again UPDATED one): the newest stays
        local newest = {}
        for _, v in ipairs(Versions()) do
            if v.kind == "named" and v.name then
                local n = newest[v.name]
                if not n or (v.time or 0) > (n.time or 0) then newest[v.name] = v end
            end
        end
        for i = #Versions(), 1, -1 do
            local v = Versions()[i]
            if v.kind == "named" and v.name and newest[v.name] ~= v then table.remove(Versions(), i) end
        end
        -- the automatic copies beyond the limit (a smaller limit, or the first version's 10) go
        Guard.PruneAll()
        Guard.MarkOldBefores()
        Guard.Check(true)
    end)
end

ns.On("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
    if not (isLogin or isReload) then return end
    Guard.ready = false
    local EMF = rawget(_G, "EditModeManagerFrame")
    if EMF and EMF.IsInitialized and EMF:IsInitialized() then
        FirstLook()
    else
        -- the Edit Mode layouts arrive in EDIT_MODE_LAYOUTS_UPDATED; the timeout covers a client without them
        C_Timer.After(15, FirstLook)
    end
end)
ns.On("EDIT_MODE_LAYOUTS_UPDATED", function()
    if not Guard.ready then FirstLook() else Guard.RemindSoon() end
end)

-- (03/12/2026, the user: "muita gente sai no alt f4 do jogo") THE "SAVE NOW" NOTICE. The addon's file reaches the disk
-- only when the game is left through the menu, the character changes or the UI reloads; Alt+F4 or a crash loses what was
-- only in memory, the copies included (and the game's own bindings and macros of that session). So when the player
-- changes the Edit Mode, the key bindings or the macros, a quiet moment later a small notice offers to write it now: one
-- click reloads the UI (the game allows a reload only from the player's click), which writes the game's files and ours.
Guard.REMIND_QUIET = 15
local remindPending, remindedSig

local function SetupSig(copy)
    local part = { editmode = copy.editmode, bindings = copy.bindings, macros = copy.macros }
    return Snap.Signature(part)
end
Guard.SetupSig = SetupSig

function Guard.Remind()
    if not (ns.db and Guard.ready) or Guard.lost or ns.db.remind == false or not Snap.Standard() then return end
    local cur = Snap.Capture()
    local good = Guard.LastGood(cur.char)
    if not good then return end
    local sig = SetupSig(cur)
    if sig == SetupSig(good) or sig == remindedSig then return end
    remindedSig = sig
    if not (ns.Style and ns.Style.Ask) then return end
    Guard.AskReload("ROCKETGUARD_SAVE_NOW",
        L["You changed your setup. Write it now? The interface reloads in a few seconds; after that, closing the game with Alt+F4 loses nothing."],
        L["Write now"])
end

-- (03/12/2026, the user: "não dá para perguntar logo depois que mudou e fechou as janelas?") The question comes when the
-- window of the change CLOSES: leaving the Edit Mode (the game's EventRegistry "EditMode.Exit"), the Options with the key
-- bindings ("SettingsPanel.OnHide"), the Macros window (its OnHide). A change made with none of them open (another
-- addon) still asks after a quiet moment.
local function SetupWindowOpen()
    for _, name in ipairs({ "EditModeManagerFrame", "SettingsPanel", "MacroFrame" }) do
        local f = rawget(_G, name)
        if type(f) == "table" and f.IsShown and f:IsShown() then return true end
    end
    return false
end

local function RemindSoon()
    if not Guard.ready or remindPending then return end
    remindPending = true
    C_Timer.After(Guard.REMIND_QUIET, function()
        remindPending = false
        if SetupWindowOpen() then return end          -- the question comes when it closes
        if InCombatLockdown and InCombatLockdown() then return RemindSoon() end
        Guard.Remind()
    end)
end

local function WindowClosed()
    if not Guard.ready then return end
    C_Timer.After(0.3, function()
        if InCombatLockdown and InCombatLockdown() then return RemindSoon() end
        Guard.Remind()
    end)
end
Guard.WindowClosed = WindowClosed

local macroHooked
local function HookMacroFrame()
    local f = rawget(_G, "MacroFrame")
    if macroHooked or type(f) ~= "table" or not f.HookScript then return end
    macroHooked = true
    f:HookScript("OnHide", WindowClosed)
end
ns.On("PLAYER_LOGIN", function()
    local ER = rawget(_G, "EventRegistry")
    if ER and ER.RegisterCallback then
        pcall(ER.RegisterCallback, ER, "EditMode.Exit", WindowClosed, Guard)
        pcall(ER.RegisterCallback, ER, "SettingsPanel.OnHide", WindowClosed, Guard)
    end
    HookMacroFrame()
end)
ns.On("ADDON_LOADED", function(name) if name == "Blizzard_MacroUI" then HookMacroFrame() end end)
Guard.RemindSoon = RemindSoon
ns.On("UPDATE_BINDINGS", RemindSoon)
ns.On("UPDATE_MACROS", RemindSoon)

-- (03/12/2026, the user) THE AUTOMATIC COPIES ONLY AT THE START AND THE END OF A SESSION: at login (the look above)
-- and when leaving -- logout, /reload, another character. While playing nothing is taken: setting up the bars made a
-- copy at every pause (10 in 7 minutes). The game writes the addon's file right after PLAYER_LOGOUT.
-- (03/12/2026, the user's file) WHILE THE GAME CLOSES, the Edit Mode reports the game's first preset as the active layout
-- (the copy of 20:43:10 had active 1, "Modern"; the one at login 9 s later, 4, the player's "Otto"): restoring that copy
-- would have switched the player to the preset. The active layout seen during the session is the one kept.
Guard.activeSeen = nil
local function SeeActive()
    local EM = rawget(_G, "C_EditMode")
    local ok, info = pcall(EM and EM.GetLayouts or function() end)
    if ok and type(info) == "table" and info.activeLayout then Guard.activeSeen = info.activeLayout end
end
Guard.SeeActive = SeeActive
ns.On("EDIT_MODE_LAYOUTS_UPDATED", function() if Guard.ready then SeeActive() end end)

ns.On("PLAYER_LOGOUT", function()
    if not (Guard.ready and ns.db and not Guard.lost and Snap.Standard()) then return end
    local ok, cur = pcall(Snap.Capture)
    if ok and cur and cur.editmode and Guard.activeSeen then cur.editmode.active = Guard.activeSeen end
    if ok and cur and cur.char then
        local good = Guard.LastGood(cur.char)
        -- a loss is never kept as good (the defect can happen while leaving)
        if not (good and next(Snap.Loss(good, cur))) then Guard.SaveAuto(cur) end
    end
end)
