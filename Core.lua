-- RocketGuard | Core.lua
-- Keeps the player's UI setup safe: Edit Mode layouts, key bindings, macros, action bar buttons and the game's
-- options, in named versions ("Otto v2") and in automatic copies; at login it notices when the game threw the setup
-- away at once (the 12.1.7 defect, 03/12/2026: leaving Talebound rewrote the account's Edit Mode file) and offers to
-- put it back. And the options of one character can be given to every other one. Nothing about builds or talents.
local ADDON, ns = ...

ns.TITLE = "|cffff6a00Rocket|r Guard"
ns.NAME = "Rocket Guard"
ns.LOGO = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\Logo.png"
ns.LOGO_SEAL = "Interface\\AddOns\\" .. ADDON .. "\\Textures\\Minimap.png"

-- The key is the English text, so a missing translation still reads.
ns.L = setmetatable({}, { __index = function(_, k) return k end })

---A word the GAME already has, in the player's language (GlobalStrings): never translated by us. `en` only when the
---client lacks it.
function ns.G(name, en)
    local v = rawget(_G, name)
    return type(v) == "string" and v ~= "" and v or en
end

---A plain value or nil: the game's secret values (12.x) never reach our tables.
function ns.Plain(v)
    if v == nil then return nil end
    local issecret = rawget(_G, "issecretvalue")
    if issecret and issecret(v) then return nil end
    return v
end

ns.defaults = {
    minimapButton = true,
    autoKeep = 3,          -- automatic copies kept per character (the user, 03/12/2026: 3)
    watch = true,          -- look for a lost setup at login and open the window
}

function ns.Print(...)
    print(ns.TITLE .. ":", ...)
end

--------------------------------------------------------------------------------
-- Events: many listeners per event, one frame.
--------------------------------------------------------------------------------
local listeners = {}
local frame = CreateFrame("Frame")

function ns.On(event, fn)
    if not listeners[event] then
        listeners[event] = {}
        frame:RegisterEvent(event)
    end
    table.insert(listeners[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
    local list = listeners[event]
    for i = 1, #list do
        list[i](...)
    end
end)

-- Out of combat only: the game refuses bindings, macros and action buttons while the combat lock is on.
local queue = {}
function ns.WhenSafe(fn)
    if InCombatLockdown and InCombatLockdown() then
        queue[#queue + 1] = fn
    else
        fn()
    end
end
ns.On("PLAYER_REGEN_ENABLED", function()
    local q = queue
    queue = {}
    for i = 1, #q do q[i]() end
end)

ns.On("ADDON_LOADED", function(addon)
    if addon ~= ADDON then return end
    RocketGuardDB = RocketGuardDB or {}
    for k, v in pairs(ns.defaults) do
        if RocketGuardDB[k] == nil then RocketGuardDB[k] = v end
    end
    ns.db = RocketGuardDB
    ns.db.minimap = type(ns.db.minimap) == "table" and ns.db.minimap or {}
    ns.db.versions = type(ns.db.versions) == "table" and ns.db.versions or {}
    ns.db.chars = type(ns.db.chars) == "table" and ns.db.chars or {}   -- per character: lastGood id, applied share
    ns.db.nextId = tonumber(ns.db.nextId) or 1
    if ns.db.autoKeep == 10 then ns.db.autoKeep = 3 end   -- the first version kept 10
end)

---The game's addon compartment (the menu by the minimap): a click opens the window, as every Rocket addon.
function RocketGuard_OnCompartmentClick()
    ns.ToggleWindow()
end
