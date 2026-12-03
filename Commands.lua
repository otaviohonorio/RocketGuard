-- RocketGuard | Commands.lua
-- `/rg` opens the window; `/rg save <name>` keeps a named version; `/rg check` compares the setup with the last good
-- copy now; `/rg undo` undoes the last restore.
local ADDON, ns = ...
local L = ns.L

SLASH_ROCKETGUARD1 = "/rg"

SlashCmdList["ROCKETGUARD"] = function(msg)
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S+)%s*(.*)$")
    cmd = (cmd or ""):lower()
    if cmd == "save" and rest ~= "" then
        local _, updated = ns.Guard.SaveNamed(rest)
        ns.Print((updated and L["Version updated: %s."] or L["Version saved: %s."]):format(rest))
    elseif cmd == "check" then
        if not ns.Guard.Check() then ns.Print(L["Nothing was lost since the last good copy."]) end
    elseif cmd == "undo" then
        ns.Guard.Undo()
    elseif cmd == "help" then
        ns.Print(L["/rg: open the window.  /rg save <name>: keep a version.  /rg check: look for a lost setup now.  /rg undo: undo the last restore."])
    else
        ns.ToggleWindow()
    end
end
