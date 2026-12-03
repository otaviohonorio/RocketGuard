-- RocketGuard | Locales/enUS.lua
-- The base: the key IS the English text (Core.lua's ns.L returns the key), so this file only
-- makes sure the table exists in any client language. The other languages override it.
local ADDON, ns = ...

ns.L = ns.L or setmetatable({}, { __index = function(_, key) return key end })
