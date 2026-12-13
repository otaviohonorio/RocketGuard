-- RocketGuard | Window.lua
-- The window, in the Rocket identity (Style.Window): on top, when the game lost the setup, what was lost and the three
-- choices (put it all back, choose, keep it so); on the left the versions (named and automatic, newest first); on the
-- right what to restore and the buttons; at the bottom, one character's options for every character.
local ADDON, ns = ...
local L = ns.L
local S = ns.Style

-- (03/12/2026, the user: "deixar a janela um pouco só mais larga para colocar mais um botão de fixar") 40 wider, all of
-- it to the list and its row of buttons
local W = 760
local X0 = 22
local LIST_W = 440
local COL = 490                -- the right column
local ROW_H = 34
local BAR_W = 14               -- a scroll bar beside its list
local ROWS = 8
local ALERT_H = 104
local BASE_H = 600

local window
local selected                 -- the version chosen in the list (id)
local parts = { editmode = true, bindings = true, macros = true, bars = true, cvars = true }

function ns.Window() return window end

local function Sel() return selected and ns.Guard.Find(selected) or nil end

local function KindText(v)
    if v.kind == "named" then return L["Saved by you"] end
    -- (03/12/2026, the user) a "before" copy is the state BEFORE a fix: restoring it brings the problem back
    if v.kind == "before" and v.gameChanged then return L["restoring it brings the problem back"] end
    if v.kind == "before" then return L["restoring it undoes the restore"] end
    if v.kind == "before" then return L["Before a restore"] end
    return L["Automatic"]
end

local function Lost() return ns.Guard.lost end

---Up to `max` names, then "and N more".
local function Some(names, max)
    local t = {}
    for i = 1, math.min(#names, max) do t[#t + 1] = names[i] end
    local s = table.concat(t, ", ")
    if #names > max then s = s .. " " .. L["and %d more"]:format(#names - max) end
    return s
end

---What changed, in the player's words: the part, then WHAT -- the layout and its frames by the game's own names
---("Edit Mode (Otto: Action Bar 1, Bags)"), the key bindings and the macros by name.
local function LostText(lost)
    local t = {}
    for _, part in ipairs(ns.Snap.PARTS) do
        local p = lost.parts[part]
        if p then
            local what = ns.Guard.PART_NAMES[part]
            if part == "editmode" and p.frameNames and #p.frameNames > 0 then
                t[#t + 1] = what .. " (" .. table.concat(p.names, ", ") .. ": " .. Some(p.frameNames, 4) .. ")"
            elseif p.names and #p.names > 0 then
                t[#t + 1] = what .. " (" .. Some(p.names, 4) .. ")"
            else
                t[#t + 1] = what .. " (" .. p.count .. ")"
            end
        end
    end
    return table.concat(t, "; ")
end

---How many things changed in all (the frames, bindings, macros...), to know when the list needs its own window.
local function LostCount(lost)
    local n = 0
    for _, p in pairs(lost.parts) do
        n = n + ((p.frameNames and #p.frameNames > 0) and #p.frameNames or p.names and #p.names or p.count or 1)
    end
    return n
end

-- THE WHOLE LIST of what changed (03/12/2026, the user: "e se for muitas mudanças vai ter que ter uma lista com
-- rolagem?"): the alert says the first ones; this window, every one, grouped by part, in the game's own scroll frame.
local changes
local function ShowChanges(lost)
    if not changes then
        local f = CreateFrame("Frame", "RocketGuardChanges", UIParent)
        f:SetSize(440, 460)
        f:SetPoint("CENTER", 0, 40)
        f:SetFrameStrata("DIALOG")
        f:SetToplevel(true)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f.head = S.Window(f, { seal = false, title = L["What changed"] })
        tinsert(UISpecialFrames, "RocketGuardChanges")
        local sf = CreateFrame("ScrollFrame", nil, f, "ScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 16, -44)
        sf:SetPoint("BOTTOMRIGHT", -30, 16)
        local child = CreateFrame("Frame", nil, sf)
        child:SetSize(380, 10)
        sf:SetScrollChild(child)
        f.child, f.lines = child, {}
        changes = f
    end
    local f = changes
    for _, l in ipairs(f.lines) do l:Hide() end
    local rows = {}
    local function Add(text, font) rows[#rows + 1] = { text, font } end
    for _, part in ipairs(ns.Snap.PARTS) do
        local p = lost.parts[part]
        if p then
            Add(ns.Guard.PART_NAMES[part], "GameFontNormal")
            if part == "editmode" and p.byLayout then
                for _, l in ipairs(p.byLayout) do
                    if l.gone then
                        Add("  " .. L["%s: the layout is gone"]:format(l.name), "GameFontHighlight")
                    else
                        Add("  " .. l.name, "GameFontHighlight")
                        for _, fr in ipairs(l.frames or {}) do Add("      " .. fr, "GameFontHighlightSmall") end
                    end
                end
            elseif p.names then
                for _, n in ipairs(p.names) do Add("  " .. n, "GameFontHighlight") end
            else
                Add("  " .. L["%d changed"]:format(p.count or 0), "GameFontHighlight")
            end
        end
    end
    local y = 0
    for i, r in ipairs(rows) do
        local fs = f.lines[i]
        if not fs then
            fs = f.child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            fs:SetJustifyH("LEFT")
            fs:SetWidth(370)
            f.lines[i] = fs
        end
        fs:SetFontObject(r[2])
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", f.child, "TOPLEFT", 0, -y)
        fs:SetText(r[1])
        fs:Show()
        y = y + (r[2] == "GameFontNormal" and 22 or 17)
    end
    f.child:SetHeight(math.max(10, y))
    f.count = #rows
    f:Show()
end
ns.ShowChanges = ShowChanges

local function AskName(title, default, onAccept)
    S.Ask("ROCKETGUARD_NAME", { text = title, input = { default = default, maxLetters = 40, onAccept = onAccept } })
end

-- WHICH MACROS (13/12/2026, the user: "não é melhor sempre ter a opção de escolher?", "a tela tem que poder escolher quais
-- saem das atuais e quais entram e com opção de substituir tudo", "não posso perder nada ou apagar sem o consentimento do
-- jogador"): one window for every place that writes macros. Whenever a macro here would change, it opens BEFORE. On the
-- left, the copy's: marked = goes in (one that replaces a macro of the player comes unmarked, unless replacing is what
-- was asked: what the game lost, the undo). On the right, the player's that the copy does not touch: marked = stays; taking
-- one out asks once more. On top, the count of each kind against the game's limit. The copy to all only has the left side.
local choices = {}             -- [version id, "share", ...] = { [copy's key, or "mine:" .. key] = true / false }: the clicks
local seenPick = {}            -- the player looked at that list since the last time it was used
local picker
local copyParts = { cvars = true, macros = false, bindings = false, bars = false }

---The choice as it stands, against this character's macros now. `o`: id, macros, share (nothing here to compare with),
---mark (the replaced ones start marked), charOnly (the general macros are not part of it).
local function PlanOf(o)
    local click = choices[o.id] or {}
    local now = not o.share and ns.Snap.ReadMacros() or {}
    if o.charOnly then now = { kept = now.kept, char = now.char } end
    local states, _, there = ns.Snap.MacroPlan(o.macros, nil, now)
    local plan = { states = states, there = there, now = now, skip = {}, mine = {}, leave = {}, gone = {}, marked = 0 }
    local met = {}
    for _, e in ipairs(ns.Snap.MacroList(o.macros)) do
        local st, on = states[e.key], click[e.key]
        if on == nil then on = o.mark or not (st == "text" or st == "icon") end
        if on then
            plan.marked = plan.marked + 1
            if there[e.key] then met[there[e.key].key] = true end
        else
            plan.skip[e.key] = true
        end
    end
    for _, e in ipairs(ns.Snap.MacroList(now)) do
        if not met[e.key] then
            plan.mine[#plan.mine + 1] = e
            if click["mine:" .. e.key] == false then
                plan.leave[e.key] = true
                plan.gone[#plan.gone + 1] = e
            end
        end
    end
    plan.room = select(2, ns.Snap.MacroPlan(o.macros, plan.skip, now, plan.leave))
    plan.over = plan.room.account.over > 0 or plan.room.char.over > 0
    return plan
end

---What goes on to the restore: the macros that go in, the ones that leave, and the ones left out (the copy to all).
local function PickOf(o)
    local plan = PlanOf(o)
    return { macros = ns.Snap.PickMacros(o.macros, plan.skip, plan), leave = plan.gone, skip = plan.skip }
end

local function Click(o, key, on)
    choices[o.id] = choices[o.id] or {}
    choices[o.id][key] = on
end

---The box of the macros was ticked: with none chosen, the choice starts again.
local function WantMacros(o)
    if not o.macros then return end
    local plan = PlanOf(o)
    if plan.marked == 0 and #plan.gone == 0 then choices[o.id] = nil end
end

local function ScopeName(scope)
    return scope == "account" and ns.G("GENERAL_MACROS", "General Macros") or L["Character macros"]
end

local PICK_W = { one = 460, two = 824 }
local PICK_COL = 380           -- a column: its rows, then the scroll bar
local PICK_X2 = 422

local function RefreshPicker()
    local f = picker
    if not (f and f:IsShown()) then return end
    local o = f.opts
    local plan = PlanOf(o)
    f.all:SetChecked(plan.marked == #o.list)
    f.mineAll:SetChecked(#plan.gone == 0)
    local lines = {}
    if o.share then
        lines[1] = { L["%s: %d of %d marked"]:format(ScopeName("char"), plan.marked, #o.list) }
        local full, names = ns.Guard.NoRoom(o.macros, plan.skip), {}
        for _, c in ipairs(full) do names[#names + 1] = ("%s (%d)"):format(c.char:match("^[^-]+") or c.char, c.over) end
        if #names > 0 then lines[2] = { L["No room on: %s"]:format(Some(names, 2)), true } end
    else
        for _, scope in ipairs({ "account", "char" }) do
            local r = plan.room[scope]
            if r.copy > 0 or r.now > 0 and not (o.charOnly and scope == "account") then
                local t = L["%s · now: %d · leave: %d · go in: %d · total: %d of %d"]:format(ScopeName(scope), r.now, r.leave, r.new, r.total, r.limit)
                if r.over > 0 then t = t .. " · " .. L["unmark %d"]:format(r.over) end
                lines[#lines + 1] = { t, r.over > 0 }
            end
        end
    end
    for i, fs in ipairs(f.lines) do
        local l = lines[i]
        fs:SetText(l and l[1] or "")
        fs:SetTextColor((l and l[2] and RED_FONT_COLOR or HIGHLIGHT_FONT_COLOR):GetRGB())
    end
    local function Fill(list, entries, Row)
        local rows, scope = {}, nil
        for _, e in ipairs(entries) do
            if e.scope ~= scope then
                scope = e.scope
                rows[#rows + 1] = { title = ScopeName(scope) }
            end
            rows[#rows + 1] = Row(e)
        end
        list:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
    end
    Fill(f.list, o.list, function(e)
        local st = not o.share and plan.states[e.key] or nil
        return { e = e, key = e.key, state = st, old = st == "text" and plan.there[e.key].body, on = not plan.skip[e.key] }
    end)
    Fill(f.mine, plan.mine, function(e)
        local stays = not plan.leave[e.key]
        return { e = e, key = "mine:" .. e.key, state = not stays and "gone" or nil, on = stays }
    end)
    -- going on waits for a choice that fits; the plain OK only closes
    f.ok:SetText(o.go and (o.goText or L["Restore"]) or ns.G("OKAY", "Okay"))
    f.ok:SetEnabled(not (o.go and plan.over))
    f.over = plan.over
end

---The choice changed: the box of the macros follows it (nothing in and nothing out = macros not touched).
local function PickChanged()
    local o = picker.opts
    if o.parts then
        local plan = PlanOf(o)
        o.parts.macros = plan.marked > 0 or #plan.gone > 0
    end
    RefreshPicker()
    ns.RefreshWindow()
    if ns.RefreshCopy then ns.RefreshCopy() end
end

local STATE = {
    new = function() return L["new"], GREEN_FONT_COLOR end,
    same = function() return L["already there"], LIGHTGRAY_FONT_COLOR end,
    text = function() return L["its text is replaced"], ORANGE_FONT_COLOR end,
    icon = function() return L["its icon is replaced"], ORANGE_FONT_COLOR end,
    gone = function() return L["will be deleted"], RED_FONT_COLOR end,
}

local function FillPick(holder, row)
    if not rawget(holder, "card") then
        local c = S.Card(holder)
        c:SetAllPoints()
        c.icon = c:CreateTexture(nil, "ARTWORK")
        c.icon:SetSize(20, 20)
        c.icon:SetPoint("LEFT", 8, 0)
        c.name = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        c.name:SetPoint("LEFT", 36, 0)
        c.state = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.state:SetPoint("RIGHT", -46, 0)
        -- the whole row is the button; the box only shows the choice
        c.check = CreateFrame("CheckButton", nil, c, "MinimalCheckboxTemplate")
        c.check:SetSize(30, 29)
        c.check:SetPoint("RIGHT", -8, 0)
        c.check:EnableMouse(false)
        S.SkinCheck(c.check)
        c:SetScript("OnClick", function(self)
            if not self.key then return end
            Click(picker.opts, self.key, not self.on)
            PickChanged()
        end)
        c:SetScript("OnEnter", function(self)
            if not self.key then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip_SetTitle(GameTooltip, self.name:GetText())
            -- (13/12/2026, the user) a macro whose text is replaced shows both, to compare before replacing
            if self.old then
                GameTooltip_AddHighlightLine(GameTooltip, L["Now"])
                GameTooltip_AddNormalLine(GameTooltip, self.old, true)
                GameTooltip_AddBlankLineToTooltip(GameTooltip)
                GameTooltip_AddHighlightLine(GameTooltip, L["In the copy"])
            end
            GameTooltip_AddNormalLine(GameTooltip, self.body or "", true)
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", function() GameTooltip:Hide() end)
        holder.title = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        holder.title:SetPoint("LEFT", 8, 0)
        holder.card = c
    end
    local c, e = holder.card, row.e
    holder.title:SetText(row.title or "")
    c:SetShown(e ~= nil)
    c.key, c.body, c.old = row.key or false, e and e.body or false, row.old or false
    if not e then return end
    c.icon:SetTexture(e.icon)
    c.name:SetText(e.name)
    c.name:SetTextColor((row.on and HIGHLIGHT_FONT_COLOR or LIGHTGRAY_FONT_COLOR):GetRGB())
    local text, color = "", LIGHTGRAY_FONT_COLOR
    if row.state then text, color = STATE[row.state]() end
    c.state:SetText(text)
    c.state:SetTextColor(color:GetRGB())
    c.on = row.on
    c.check:SetChecked(row.on)
end

---One column: its title, "Mark all" with what a mark means, and the list under the lines of the count.
local function PickColumn(f, parent, x, hint, onAll)
    local y, title = S.Section(parent, x, -40, PICK_COL, "")
    title:SetWidth(PICK_COL - 16)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    local bottom, all = S.Check(parent, x, y, x + PICK_COL - BAR_W - 4 - 38, L["Mark all"], nil, function() return false end, onAll)
    all.label:ClearAllPoints()
    all.label:SetPoint("LEFT", parent, "TOPLEFT", x + S.INDENT, y - 7)
    local sub = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub:SetPoint("LEFT", parent, "TOPLEFT", x + S.INDENT, y - 23)
    sub:SetText(hint)
    sub:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    local list = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
    list:SetPoint("TOPLEFT", f, "TOPLEFT", x, bottom - 54)
    list:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, 52)
    list:SetWidth(PICK_COL - BAR_W - 4)
    local bar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
    bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 4, 0)
    bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 4, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetPadding(0, 0, 0, 0, 4)
    view:SetElementExtent(30)
    view:SetElementFactory(function(factory) factory("Button", FillPick) end)
    ScrollUtil.InitScrollBoxListWithScrollBar(list, bar, view)
    return title, all, list, bottom
end

---Macros of the player leave only after this one question, with their names (the copy of before brings them back).
local function AskGone(pick, go)
    if #pick.leave == 0 then return go() end
    local names, general = {}, false
    for _, e in ipairs(pick.leave) do
        names[#names + 1] = e.name
        if e.scope == "account" then general = true end
    end
    local text = L["%d of your macros will be deleted: %s. A copy of how it is now is kept first, to undo."]:format(#names, Some(names, 6))
    if general then text = text .. "|n|n" .. L["General macros belong to the account: they leave every character."] end
    S.Ask("ROCKETGUARD_GONE", { text = text, buttons = { { text = ns.G("DELETE", "Delete"), onClick = go },
                                                         { text = ns.G("CANCEL", "Cancel") } } })
end

local function BuildPicker()
    local f = CreateFrame("Frame", "RocketGuardMacros", UIParent)
    f:SetSize(PICK_W.two, 580)
    f:SetPoint("CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    f.head = S.Window(f, { seal = false, title = L["Choose the macros"] })
    tinsert(UISpecialFrames, "RocketGuardMacros")
    local y
    f.from, f.all, f.list, y = PickColumn(f, f, X0, L["Marked: goes in."], function(on)
        for _, e in ipairs(f.opts.list) do Click(f.opts, e.key, on) end
        PickChanged()
    end)
    -- the player's own side, hidden in the copy to all (the others' macros are not here)
    f.side = CreateFrame("Frame", nil, f)
    f.side:SetAllPoints()
    f.mineTitle, f.mineAll, f.mine = PickColumn(f, f.side, PICK_X2, L["Marked: stays. Unmarked: is deleted."], function(on)
        for _, e in ipairs(PlanOf(f.opts).mine) do Click(f.opts, "mine:" .. e.key, on) end
        PickChanged()
    end)
    f.mineTitle:SetText(L["Yours now"])
    f.lines = {}
    for i = 1, 2 do
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", X0 + S.INDENT, y - 4 - (i - 1) * 16)
        fs:SetPoint("RIGHT", f, "RIGHT", -X0, 0)
        fs:SetJustifyH("LEFT")
        f.lines[i] = fs          -- the second one may take two lines (the characters without room): the list starts under it
    end
    local function Everything(copy, mine)
        local o = f.opts
        for _, e in ipairs(o.list) do Click(o, e.key, copy) end
        for _, e in ipairs(ns.Snap.MacroList(PlanOf(o).now)) do Click(o, "mine:" .. e.key, mine) end
        PickChanged()
    end
    f.leave = S.NewButton(f.side, L["Leave it as it is"], 130)
    f.leave:SetPoint("BOTTOMLEFT", X0, 16)
    f.leave:SetScript("OnClick", function() Everything(false, true) end)
    f.replace = S.NewButton(f.side, L["Replace all"], 130)
    f.replace:SetPoint("LEFT", f.leave, "RIGHT", 8, 0)
    f.replace:SetScript("OnClick", function() Everything(true, false) end)
    f.ok = S.NewButton(f, ns.G("OKAY", "Okay"), 150)
    f.ok:SetPoint("BOTTOMRIGHT", -X0, 16)
    f.ok:SetScript("OnClick", function()
        local o = f.opts
        if not o.go then return f:Hide() end
        local pick = PickOf(o)
        AskGone(pick, function()
            o.answered = true
            f:Hide()
            o.go(pick)
        end)
    end)
    f:SetScript("OnHide", function()
        local o = f.opts
        if o and o.closed and not o.answered then
            o.answered = true
            o.closed()
        end
    end)
    picker = f
    return f
end

---Opens the list of macros. `o`: see PlanOf, and from (the title), parts (the boxes it belongs to), go (what waits for the
---choice, called with PickOf), goText (its button), closed (the window was closed without an answer).
local function ShowPicker(o)
    local f = picker or BuildPicker()
    if f:IsShown() then f:Hide() end
    o.list = ns.Snap.MacroList(o.macros)
    f.opts = o
    seenPick[o.id] = true
    f.from:SetText(o.from)
    f.side:SetShown(not o.share)
    f:SetWidth(o.share and PICK_W.one or PICK_W.two)
    f:Show()
    f:Raise()
    RefreshPicker()
end
-- the player makes or deletes a macro with the list open: the count follows
ns.On("UPDATE_MACROS", RefreshPicker)

---The list of a version's macros.
local function OfVersion(v)
    return { id = v.id, from = ("%s (%s)"):format(ns.Guard.VersionName(v), v.char or "?"), macros = v.macros, parts = parts }
end

---Restores, the macros asked first: whenever one of this character's macros would change (the list not seen since the
---last restore) or they do not fit, the list opens and the restore waits in it. `o`: id, mark, go(pick).
function ns.RestoreAsking(v, which, o)
    local function Go(pick)
        choices[o.id], seenPick[o.id] = nil, nil
        o.go(pick)
    end
    if not (which.macros and v.macros) then return Go(nil) end
    local p = OfVersion(v)
    p.id, p.parts, p.mark, p.go = o.id, o.parts, o.mark, Go
    local plan = PlanOf(p)
    local ask = plan.over
    if not seenPick[o.id] then
        for _, st in pairs(plan.states) do if st ~= "same" then ask = true end end
    end
    if ask then return ShowPicker(p) end
    local pick = PickOf(p)
    AskGone(pick, function() Go(pick) end)
end

---The macros of another character that came with the copy to all and do not go in by themselves (Guard.ApplyShare).
function ns.AskShare(share, go)
    choices.received = nil
    ShowPicker({ id = "received", from = share.from or "?", macros = share.macros, charOnly = true, go = go, goText = L["Copy"] })
end

---Some macros stayed out halfway (`left`: their keys): the list comes back with them marked, and the player says what
---leaves, what goes in, or leaves it so (closing it). The rest of the copy comes unmarked.
function ns.AskLeft(from, macros, left, go, closed)
    choices.rest = {}
    local o = { id = "rest", from = from, macros = macros, go = go, closed = closed, charOnly = #(macros.account or {}) == 0 }
    for _, e in ipairs(ns.Snap.MacroList(macros)) do Click(o, e.key, false) end
    for _, key in ipairs(left) do Click(o, key, true) end
    ShowPicker(o)
end

---The "Choose (12/18)" button, to the left of a box of macros.
local function PickButton(parent, chk, onClick)
    local _, b = S.Button(parent, 0, 0, 90, L["Choose the macros"],
        L["Choose which macros go. None of yours is deleted, and one of yours is only replaced if you mark it."], onClick)
    b:ClearAllPoints()
    b:SetPoint("RIGHT", chk, "LEFT", -6, 0)
    return b
end

local function SetPickButton(b, o)
    local n = o and #ns.Snap.MacroList(o.macros) or 0
    b:SetEnabled(n > 0)
    b:SetText(L["Choose (%d/%d)"]:format(n > 0 and PlanOf(o).marked or 0, n))
    local fs = b.GetFontString and b:GetFontString()
    local w = fs and fs.GetStringWidth and fs:GetStringWidth()
    if type(w) == "number" and w > 0 then b:SetWidth(math.max(90, w + 16)) end
end

-- THE LIST (03/12/2026, the user: "os 3 gravados fica por char, pessoal costuma ter muitos chars, isso vai ficar gigante,
-- podemos fixar alguns e a rolagem começar a partir dali e não dá para perceber que é uma lista, que rola para baixo"):
-- the PINNED versions (up to PIN_MAX) at the top, out of the scroll; under them the rest in the game's own scroll box with
-- its scroll bar (WowScrollBoxList + MinimalScrollBar, as the Rocket Mount's lists), so it reads as a list that goes on.
-- Each row has the pin of the game's Recent Allies list (Pin / Unpin).
local PIN_MAX = 3

local function DecorateRow(r)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", 10, -4)
    r.name:SetPoint("RIGHT", r, "RIGHT", -130, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -1)
    r.sub:SetPoint("RIGHT", r, "RIGHT", -130, 0)
    r.sub:SetJustifyH("LEFT")
    r.sub:SetWordWrap(false)
    r.sub:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
    -- the mark on the left: green for a version the player saved, red for the state the game changed (the game's own
    -- text colours, GREEN_FONT_COLOR / RED_FONT_COLOR)
    r.mark = r:CreateTexture(nil, "OVERLAY")
    r.mark:SetPoint("TOPLEFT", 2, -3)
    r.mark:SetPoint("BOTTOMLEFT", 2, 3)
    r.mark:SetWidth(4)
    r.pin = CreateFrame("Button", nil, r)
    r.pin:SetSize(18, 18)
    r.pin:SetPoint("RIGHT", -8, 0)
    r.pin.tex = r.pin:CreateTexture(nil, "ARTWORK")
    r.pin.tex:SetAllPoints()
    r.pin:SetScript("OnClick", function()
        local v = r.id and ns.Guard.Find(r.id)
        if v then ns.Guard.Pin(v.id, not ns.Guard.IsPinned(v)) end
    end)
    r.pin:SetScript("OnEnter", function(self)
        local v = r.id and ns.Guard.Find(r.id)
        if not v then return end
        local on = ns.Guard.IsPinned(v)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip_SetTitle(GameTooltip, on and ns.G("RECENT_ALLIES_MENU_BUTTON_LABEL_UNPIN", "Unpin")
            or ns.G("RECENT_ALLIES_MENU_BUTTON_LABEL_PIN", "Pin"))
        GameTooltip_AddHighlightLine(GameTooltip, L["A pinned version stays at the top of the list and is never replaced by the automatic copies."])
        GameTooltip:Show()
    end)
    r.pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.when = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.when:SetPoint("RIGHT", r.pin, "LEFT", -6, 0)
    r:SetScript("OnClick", function(self)
        selected = self.id
        ns.RefreshWindow()
    end)
end

local function FillRow(r, v)
    r.id = v.id
    r.name:SetText(ns.Guard.VersionName(v))
    local color = (v.kind == "named" and GREEN_FONT_COLOR) or (v.kind == "before" and RED_FONT_COLOR) or nil
    r.name:SetTextColor((color or NORMAL_FONT_COLOR):GetRGB())
    r.mark:SetShown(color ~= nil)
    if color then r.mark:SetColorTexture(color.r, color.g, color.b, 0.9) end
    r.kindColor = color
    r.sub:SetText((v.char or "?") .. " · " .. KindText(v))
    r.when:SetText(date("%d/%m %H:%M", v.time or 0))
    local pinned = ns.Guard.IsPinned(v)
    r.pinned = pinned
    r.pin.tex:SetAtlas(pinned and "friendslist-recentallies-pin-yellow" or "friendslist-recentallies-pin")
    r.pin.tex:SetAlpha(pinned and 1 or 0.35)
    r:SetSelected(v.id == selected)
end

local function BuildRows(f)
    local c = f.content
    f.pinRows = {}
    for i = 1, PIN_MAX do
        local r = S.Card(c)
        r:SetSize(LIST_W, ROW_H - 4)
        r:SetPoint("TOPLEFT", c, "TOPLEFT", X0, -48 - (i - 1) * ROW_H)
        DecorateRow(r)
        r:Hide()
        f.pinRows[i] = r
    end
    local list = CreateFrame("Frame", nil, c, "WowScrollBoxList")
    local bar = CreateFrame("EventFrame", nil, c, "MinimalScrollBar")
    local view = CreateScrollBoxListLinearView()
    view:SetPadding(0, 0, 0, 0, 4)
    view:SetElementExtent(ROW_H - 4)
    view:SetElementFactory(function(factory)
        factory("Button", function(holder, v)
            if not rawget(holder, "card") then
                holder.card = S.Card(holder)
                holder.card:SetAllPoints()
                DecorateRow(holder.card)
            end
            FillRow(holder.card, v)
        end)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(list, bar, view)
    f.list, f.bar = list, bar
end

---Every row on screen (the pinned ones and the scroll box's): for the tests and the selection.
function ns.WindowRows()
    local f = window
    local out = {}
    if not f then return out end
    for _, r in ipairs(f.pinRows) do if r:IsShown() then out[#out + 1] = r end end
    local frames = rawget(f.list, "__linhas")
    if frames then
        for _, h in ipairs(frames) do if rawget(h, "card") then out[#out + 1] = h.card end end
    elseif f.list.ForEachFrame then
        f.list:ForEachFrame(function(h) if rawget(h, "card") then out[#out + 1] = h.card end end)
    end
    return out
end

local function Build()
    local f = CreateFrame("Frame", "RocketGuardWindow", UIParent)
    f:SetSize(W, BASE_H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:Hide()
    f.head = S.Window(f, { subtitle = L["Your setup, kept safe"] })
    tinsert(UISpecialFrames, "RocketGuardWindow")   -- Esc closes it

    -- the loss: what the game threw away, and the three choices
    local a = CreateFrame("Frame", nil, f)
    a:SetPoint("TOPLEFT", f, "TOPLEFT", X0, -(S.HEAD + 8))
    a:SetPoint("RIGHT", f, "RIGHT", -X0, 0)
    a:SetHeight(ALERT_H - 12)
    a.bg = S.Slice(a, "RocketCard.png", 16, 0)
    a.icon = a:CreateTexture(nil, "OVERLAY")
    a.icon:SetAtlas("services-icon-warning")
    a.icon:SetSize(22, 22)
    a.icon:SetPoint("TOPLEFT", 12, -12)
    a.text = a:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    a.text:SetPoint("TOPLEFT", a.icon, "TOPRIGHT", 8, 0)
    a.text:SetPoint("RIGHT", a, "RIGHT", -12, 0)
    a.text:SetJustifyH("LEFT")
    a.all = S.NewButton(a, L["Restore all"], 150)
    a.all:SetPoint("BOTTOMLEFT", 44, 12)
    a.all:SetScript("OnClick", function()
        local lost = Lost()
        if not lost then return end
        local which = {}
        for part in pairs(lost.parts) do which[part] = true end
        -- the game rewrote them: putting the player's text back is what was asked, so they come marked; the list still
        -- shows each one before
        choices.lost, seenPick.lost = nil, nil
        ns.RestoreAsking(lost.prev, which, { id = "lost", mark = true,
            go = function(pick) ns.Guard.Restore(lost.prev, which, nil, pick) end })
    end)
    a.choose = S.NewButton(a, L["Choose what to restore"], 190)
    a.choose:SetPoint("LEFT", a.all, "RIGHT", 8, 0)
    a.choose:SetScript("OnClick", function()
        local lost = Lost()
        if not lost then return end
        selected = lost.prev.id or selected
        for _, part in ipairs(ns.Snap.PARTS) do parts[part] = lost.parts[part] and true or false end
        ns.RefreshWindow()
    end)
    -- every change, in a list of its own (shown when there are more than the alert's line can say)
    a.more = S.NewButton(a, "", 110)
    a.more:SetPoint("BOTTOMRIGHT", -12, 12)
    a.more:SetScript("OnClick", function() if Lost() then ShowChanges(Lost()) end end)
    a.keep = S.NewButton(a, L["Keep it so"], 130)
    a.keep:SetPoint("LEFT", a.choose, "RIGHT", 8, 0)
    a.keep:SetScript("OnClick", function() ns.Guard.Keep() end)
    -- the first time: save a version now
    a.save = S.NewButton(a, L["Save version"], 150)
    a.save:SetPoint("BOTTOMLEFT", 44, 12)
    a.save:SetScript("OnClick", function() f.save:Click() end)
    a.later = S.NewButton(a, L["Later"], 130)
    a.later:SetPoint("LEFT", a.save, "RIGHT", 8, 0)
    a.later:SetScript("OnClick", function()
        ns.Guard.welcome = nil
        ns.RefreshWindow()
    end)
    f.alert = a

    -- the content, under the alert when there is one
    local c = CreateFrame("Frame", nil, f)
    c:SetPoint("LEFT")
    c:SetPoint("RIGHT")
    c:SetHeight(BASE_H - S.HEAD - 40)
    f.content = c

    S.Section(c, X0, 0, LIST_W, L["Versions"])
    BuildRows(f)
    f.empty = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.empty:SetPoint("TOPLEFT", X0 + 10, -56)
    f.empty:SetWidth(LIST_W - 20)
    f.empty:SetJustifyH("LEFT")
    f.empty:SetText(L["No copy yet: the first one is taken by itself a few seconds after you enter the world."])
    local by = -48 - ROWS * ROW_H - 6
    local _, save = S.Button(c, X0, by, 120, L["Save version"], L["Keeps the setup as it is now, with a name of yours (for example: Otto v2). With the name of a saved version, it updates that one."], function()
        -- the chosen named version's name comes filled in: saving with it UPDATES that version (asked first)
        local cur = Sel()
        local default = cur and cur.kind == "named" and cur.name or ""
        AskName(L["Name of this version:"], default, function(name)
            if name == "" then return end
            local function Do()
                local v, updated = ns.Guard.SaveNamed(name)
                ns.Guard.welcome = nil
                selected = v.id
                ns.Print((updated and L["Version updated: %s."] or L["Version saved: %s."]):format(name))
                ns.RefreshWindow()
            end
            if ns.Guard.Named(name) then
                S.Ask("ROCKETGUARD_UPDATE", {
                    text = L["%s already exists. Update it with the setup as it is now?"]:format(name),
                    buttons = { { text = L["Update"], onClick = Do }, { text = ns.G("CANCEL", "Cancel") } },
                })
            else
                Do()
            end
        end)
    end)
    f.save = save
    local _, rename = S.Button(c, X0 + 128, by, 100, L["Rename"], nil, function()
        local v = Sel()
        if not v then return end
        AskName(L["New name:"], v.name or "", function(name) ns.Guard.Rename(v.id, name) end)
    end)
    f.rename = rename
    local _, del = S.Button(c, X0 + 236, by, 100, ns.G("DELETE", "Delete"), nil, function()
        local v = Sel()
        if not v then return end
        S.Ask("ROCKETGUARD_DELETE", {
            text = L["Delete %s?"]:format(ns.Guard.VersionName(v)),
            buttons = { { text = ns.G("DELETE", "Delete"), onClick = function()
                ns.Guard.Delete(v.id)
                selected = nil
            end }, { text = ns.G("CANCEL", "Cancel") } },
        })
    end)
    f.delete = del
    -- Pin / Unpin the chosen version (the game's words, its Recent Allies list)
    local _, pin = S.Button(c, X0 + 344, by, 100, ns.G("RECENT_ALLIES_MENU_BUTTON_LABEL_PIN", "Pin"),
        L["A pinned version stays at the top of the list and is never replaced by the automatic copies."], function()
        local v = Sel()
        if v then ns.Guard.Pin(v.id, not ns.Guard.IsPinned(v)) end
    end)
    f.pin = pin
    -- each button right after the one before: a longer word in a language pushes, never covers (03/12, measured)
    rename:ClearAllPoints()
    rename:SetPoint("LEFT", save, "RIGHT", 8, 0)
    del:ClearAllPoints()
    del:SetPoint("LEFT", rename, "RIGHT", 8, 0)
    pin:ClearAllPoints()
    pin:SetPoint("LEFT", del, "RIGHT", 8, 0)
    f.rowButtons = { save, rename, del, pin }

    -- what to restore
    local y = S.Section(c, COL, 0, W - COL - X0, L["Restore"])
    f.checks = {}
    for _, part in ipairs(ns.Snap.PARTS) do
        local chk
        y, chk = S.Check(c, COL, y, COL + 218, ns.Guard.PART_NAMES[part], nil,
            function() return parts[part] end, function(on)
                parts[part] = on
                local v = Sel()
                if part == "macros" and on and v then
                    WantMacros(OfVersion(v))
                    ns.RefreshWindow()
                end
            end)
        f.checks[part] = chk
    end
    f.pick = PickButton(c, f.checks.macros, function()
        local v = Sel()
        if not (v and v.macros) then return end
        parts.macros = PlanOf(OfVersion(v)).marked > 0
        ShowPicker(OfVersion(v))
        ns.RefreshWindow()
    end)
    local _, restore = S.Button(c, COL + 12, y - 4, 230, L["Restore the chosen version"], L["Puts the checked parts of the version chosen on the left back; how it is now is kept first, to undo."], function()
        local v = Sel()
        if not v then return ns.Print(L["Choose a version in the list first."]) end
        local any = false
        for _, p in ipairs(ns.Snap.PARTS) do if parts[p] then any = true end end
        if not any then return ns.Print(L["Mark at least one thing to restore."]) end
        ns.RestoreAsking(v, parts, { id = v.id, parts = parts, go = function(pick) ns.Guard.ConfirmRestore(v, parts, pick) end })
    end)
    f.restore = restore
    local _, undo = S.Button(c, COL + 12, y - 40, 230, L["Undo the last restore"], nil, function()
        local before = ns.Guard.List("before", ns.Snap.CharKey())[1]
        if not before then return ns.Guard.Undo() end
        local all = {}
        for _, p in ipairs(ns.Snap.PARTS) do all[p] = true end
        ns.RestoreAsking(before, all, { id = "undo", mark = true, go = function(pick) ns.Guard.ConfirmRestore(before, all, pick) end })
    end)
    f.undo = undo
    -- how many automatic copies each character keeps (3 by default; the user, 03/12/2026)
    -- the name on its own line, the slider under it (the name does not fit beside it: 179 in deDE, measured 03/12)
    local keepLabel = S.Label(c, COL, y - 78, L["Automatic copies"], W - COL - X0)
    local _, keep = S.Slider(c, COL, y - 102, COL + 12, 200, L["Automatic copies"],
        L["How many automatic copies each character keeps (taken at login and when leaving the game). Your named versions are never deleted."],
        1, 10, 1, "%d", function() return tonumber(ns.db.autoKeep) or 3 end,
        function(v)
            ns.db.autoKeep = math.floor(v + 0.5)
            ns.Guard.PruneAll()
            ns.RefreshWindow()
        end)
    keep.label:SetText("")      -- the slider's own name is the line above
    f.keepSlider, f.keepLabel = keep, keepLabel

    -- one character's options for all
    local sy = by - 44
    sy = S.Section(c, X0, sy, W - X0 * 2, L["For all characters"])
    f.shareText = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.shareText:SetPoint("TOPLEFT", X0 + 12, sy - 2)
    f.shareText:SetPoint("RIGHT", c, "RIGHT", -X0, 0)
    f.shareText:SetJustifyH("LEFT")
    local _, share = S.Button(c, X0 + 12, sy - 40, 180, L["Copy to all"], L["Choose what goes to your other characters: options, character macros, key bindings, action bar buttons. Each one gets it at its next login."], function()
        ns.ShowCopy()
    end)
    f.share = share
    local _, stop = S.Button(c, X0 + 200, sy - 40, 160, L["Stop copying"], nil, function() ns.Guard.StopShare() end)
    f.stop = stop
    stop:ClearAllPoints()
    stop:SetPoint("LEFT", share, "RIGHT", 8, 0)

    f.donate = ns.DonateFooter(f)
    window = f
    return f
end

function ns.RefreshWindow()
    local f = window
    if not (f and f:IsShown() and ns.db) then return end
    local lost = Lost()
    local welcome = not lost and ns.Guard.welcome
    f.head.SetSubtitle(ns.Guard.StateText())
    f.alert:SetShown(lost ~= nil or welcome and true or false)
    for _, b in ipairs({ f.alert.all, f.alert.choose, f.alert.keep }) do b:SetShown(lost ~= nil) end
    f.alert.save:SetShown(welcome and true or false)
    f.alert.more:SetShown(lost ~= nil)
    if lost then f.alert.more:SetText(L["See all (%d)"]:format(LostCount(lost))) end
    f.alert.later:SetShown(welcome and true or false)
    if welcome then
        f.alert.icon:SetAtlas("glueannouncementpopup-icon-info")
        f.alert.text:SetText(L["Welcome! Your setup was copied by itself. Save a version with a name of yours now: if the game ever resets your layouts, key bindings or macros, it comes back from here."])
    else
        f.alert.icon:SetAtlas("services-icon-warning")
    end
    f.content:ClearAllPoints()
    local alertH = (lost or welcome) and ALERT_H or 0
    f.content:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(S.HEAD + 8 + alertH))
    f.content:SetPoint("RIGHT", f, "RIGHT")
    f:SetHeight(BASE_H + alertH + ns.DONATE_ROW)
    if lost then
        f.alert.text:SetText(L["The game changed your setup since you last left it (%s): %s."]:format(
            date("%d/%m %H:%M", lost.prev.time or 0), LostText(lost)))
    end
    local list = ns.Guard.List()
    f.empty:SetShown(#list == 0)
    -- the pinned ones on top (the newest first, at most PIN_MAX), the rest in the scroll box under them
    local pinned, rest = {}, {}
    for _, v in ipairs(list) do
        if ns.Guard.IsPinned(v) and #pinned < PIN_MAX then pinned[#pinned + 1] = v else rest[#rest + 1] = v end
    end
    for i, r in ipairs(f.pinRows) do
        local v = pinned[i]
        r:SetShown(v ~= nil)
        if v then FillRow(r, v) end
    end
    local top = -48 - #pinned * ROW_H - (#pinned > 0 and 4 or 0)
    f.list:ClearAllPoints()
    f.list:SetPoint("TOPLEFT", f.content, "TOPLEFT", X0, top)
    -- the list's area ends where it always did (ROWS rows under the section): the scroll box fills what the pins leave
    f.list:SetWidth(LIST_W - BAR_W - 4)
    f.list:SetHeight(ROWS * ROW_H + 48 + top)
    f.bar:ClearAllPoints()
    f.bar:SetPoint("TOPLEFT", f.list, "TOPRIGHT", 4, 0)
    f.bar:SetPoint("BOTTOMLEFT", f.list, "BOTTOMRIGHT", 4, 0)
    f.list:SetShown(#rest > 0)
    f.bar:SetShown(#rest > 0)
    f.list:SetDataProvider(CreateDataProvider(rest), ScrollBoxConstants.RetainScrollPosition)
    for part, chk in pairs(f.checks) do chk:SetChecked(parts[part] and true or false) end
    local has = Sel() ~= nil
    SetPickButton(f.pick, has and Sel().macros and OfVersion(Sel()))
    f.pin:SetEnabled(has)
    f.pin:SetText(has and ns.Guard.IsPinned(Sel()) and ns.G("RECENT_ALLIES_MENU_BUTTON_LABEL_UNPIN", "Unpin")
        or ns.G("RECENT_ALLIES_MENU_BUTTON_LABEL_PIN", "Pin"))
    f.rename:SetEnabled(has)
    -- each button of the row as wide as its text in the player's language (deDE "Pin hinzufügen", itIT "Rimuovi dalla
    -- cima"): measured in tools/rg_idiomas.py, the row fits the list in every language
    for _, b in ipairs(f.rowButtons) do
        local fs = b.GetFontString and b:GetFontString()
        local w = fs and fs.GetStringWidth and fs:GetStringWidth()
        if type(w) == "number" and w > 0 then b:SetWidth(math.max(84, w + 30)) end
    end
    f.delete:SetEnabled(has)
    f.restore:SetEnabled(has)
    local share = ns.db.share
    if share then
        local _, done, total = ns.Guard.ShareStatus()
        f.shareText:SetText(L["%s's setup is being copied: %d of %d characters got it."]:format(share.from or "?", done, total))
    else
        f.shareText:SetText(L["Set the options on one character, then copy them to all: each one gets them at its next login."])
    end
    f.stop:SetEnabled(share ~= nil)
    if ns.RefreshCopy then ns.RefreshCopy() end
end

-- THE COPY TO ALL (03/12/2026, the user: "caixas para selecionar o que quer copiar e dar ok e aparecer uma barra de
-- progresso por char"): the boxes of what to copy, "Mark all", Copy; under them, how many characters got it (a bar)
-- and each one's state. A character gets it at its next login: the list is the characters the addon has seen.
local copy
local COPY_ROWS = 9

---The list of this character's own macros, as the copy to all gives them.
local function OwnShare()
    local now = ns.Snap.ReadMacros()
    return { id = "share", from = ns.Snap.CharKey() or "?", macros = { char = now and now.char or {} }, parts = copyParts,
             share = true }
end

local function RefreshCopy()
    local f = copy
    if not (f and f:IsShown()) then return end
    local all = true
    for _, p in ipairs(ns.Guard.SHARE_PARTS) do
        f.checks[p]:SetChecked(copyParts[p] and true or false)
        if not copyParts[p] then all = false end
    end
    f.all:SetChecked(all)
    SetPickButton(f.pick, OwnShare())
    local list, done, total = ns.Guard.ShareStatus()
    local share = ns.db.share
    f.status:SetShown(share ~= nil)
    f.bar:SetShown(share ~= nil)
    f.bar:SetMinMaxValues(0, math.max(1, total))
    f.bar:SetValue(done)
    f.bar.text:SetText(L["%d of %d characters got it"]:format(done, total))
    for i, r in ipairs(f.rows) do
        local e = list[i]
        r:SetShown(share ~= nil and e ~= nil)
        if e then
            r.name:SetText(e.char)
            if e.from then
                r.state:SetText(L["copied from here"])
                r.state:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
            elseif e.done then
                r.state:SetText(L["got it on %s"]:format(date("%d/%m %H:%M", e.done)))
                r.state:SetTextColor(GREEN_FONT_COLOR:GetRGB())
            else
                r.state:SetText(L["waits for its next login"])
                r.state:SetTextColor(LIGHTGRAY_FONT_COLOR:GetRGB())
            end
        end
    end
    f.more:SetShown(share ~= nil and #list > COPY_ROWS)
    if #list > COPY_ROWS then f.more:SetText(L["and %d more"]:format(#list - COPY_ROWS)) end
end
ns.RefreshCopy = RefreshCopy

local COPY_NAMES = {
    cvars = function() return ns.Guard.PART_NAMES.cvars end,
    macros = function() return L["Character macros"] end,
    bindings = function() return L["Character key bindings"] end,
    bars = function() return L["Action bar buttons (same class only)"] end,
}

function ns.ShowCopy()
    if not copy then
        local f = CreateFrame("Frame", "RocketGuardCopy", UIParent)
        f:SetSize(460, 560)
        f:SetPoint("CENTER", 0, 20)
        f:SetFrameStrata("DIALOG")
        f:SetToplevel(true)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f.head = S.Window(f, { seal = false, title = L["Copy to all characters"] })
        tinsert(UISpecialFrames, "RocketGuardCopy")
        local y = S.Section(f, X0, -40, 416, L["What to copy"])
        local _, all = S.Check(f, X0, y, X0 + 360, L["Mark all"], nil,
            function() return false end,
            function(v)
                for _, p in ipairs(ns.Guard.SHARE_PARTS) do copyParts[p] = v end
                if v then WantMacros(OwnShare()) end
                RefreshCopy()
            end)
        f.all = all
        y = y - 32
        f.checks = {}
        for _, p in ipairs(ns.Guard.SHARE_PARTS) do
            local chk
            y, chk = S.Check(f, X0, y, X0 + 360, COPY_NAMES[p](), nil,
                function() return copyParts[p] end,
                function(v)
                    copyParts[p] = v
                    if p == "macros" and v then WantMacros(OwnShare()) end
                    RefreshCopy()
                end)
            f.checks[p] = chk
        end
        f.pick = PickButton(f, f.checks.macros, function()
            local own = OwnShare()
            copyParts.macros = PlanOf(own).marked > 0
            ShowPicker(own)
            RefreshCopy()
        end)
        local _, go = S.Button(f, X0 + 12, y - 2, 160, L["Copy"], nil, function()
            local any = false
            for _, p in ipairs(ns.Guard.SHARE_PARTS) do if copyParts[p] then any = true end end
            if not any then return ns.Print(L["Mark at least one thing to copy."]) end
            local own = OwnShare()
            local function Go(pick)
                choices.share, seenPick.share = nil, nil
                ns.Guard.Share(copyParts, pick.skip)
                RefreshCopy()
            end
            -- the macros are always seen before they go
            if copyParts.macros and #own.macros.char > 0 and not seenPick.share then
                own.go, own.goText = Go, L["Copy"]
                return ShowPicker(own)
            end
            Go(PickOf(own))
        end)
        f.go = go
        y = y - 40
        f.status = select(2, S.Section(f, X0, y, 416, L["Characters"]))
        y = y - 48
        local bar = CreateFrame("StatusBar", nil, f)
        bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        bar:SetStatusBarColor(GREEN_FONT_COLOR:GetRGB())
        bar:SetSize(400, 16)
        bar:SetPoint("TOPLEFT", X0 + 12, y)
        bar.bg = bar:CreateTexture(nil, "BACKGROUND")
        bar.bg:SetAllPoints()
        bar.bg:SetColorTexture(0, 0, 0, 0.5)
        bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        bar.text:SetPoint("CENTER")
        f.bar = bar
        y = y - 26
        f.rows = {}
        for i = 1, COPY_ROWS do
            local r = CreateFrame("Frame", nil, f)
            r:SetSize(400, 18)
            r:SetPoint("TOPLEFT", X0 + 12, y - (i - 1) * 19)
            r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            r.name:SetPoint("LEFT")
            r.state = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            r.state:SetPoint("RIGHT")
            f.rows[i] = r
        end
        f.more = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.more:SetPoint("TOPLEFT", X0 + 12, y - COPY_ROWS * 19)
        copy = f
    end
    copy:Show()
    RefreshCopy()
end

function ns.ShowWindow()
    local f = window or Build()
    f:Show()
    ns.RefreshWindow()
end

function ns.ToggleWindow()
    if window and window:IsShown() then window:Hide() else ns.ShowWindow() end
end
