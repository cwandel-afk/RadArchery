-- Adds this mod's ONE keybind to the global keyBinding table, shipped UNBOUND (Keyboard.KEY_NONE),
-- the same convention vanilla uses for "PanCamera"/"Toggle UI" -- which removes any default-key
-- collision with another mod outright. The player binds it under Options > Key Bindings.

require "RadArcheryHandbookData"

-- lua/shared, like vanilla's own copy -- inert on a dedicated server, where Options never opens.

-- NEVER REASSIGN keyBinding: only vanilla may, loading first (LuaManager.java:1180-1182).

-- A copy of that line here would wipe every other mod's bindings, with nothing in console.txt.
keyBinding = keyBinding or {}

-- A value in brackets and no key field is a SECTION HEADER, not a bind (MainOptions.lua:2170).
table.insert(keyBinding, { value = RadArchery.HandbookKeySectionValue })

-- Parses at startup only: a full restart is needed before MainOptions.loadKeys() registers this.
table.insert(keyBinding, {
    value = RadArchery.HandbookKeyBindingValue,
    key = Keyboard.KEY_NONE,
})
