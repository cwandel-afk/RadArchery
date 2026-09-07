-- Offline proof that RadArchery.installTableHook (RadArcheryHookGuard.lua) closes the delegate
-- CYCLE that naively generalising the tap-R fix would have opened, across every load order a
-- real installed mod is known to produce.
--
--   luajit tools/mod-compat-hook-test.lua
--
-- Part 1 reproduces the cycle with the OLD shape (RadArcheryArrowSelect.lua before this
-- feature) copied verbatim and bounded at 50 hops -- a real run hangs rather than overflows
-- (both `return original(...)` calls are proper tail calls), and nothing in console.txt would
-- ever name RadArchery. This is the defect the rest of the file exists to close.
--
-- Part 2 drives the REAL RadArchery.installTableHook across every load order the Stage 1
-- conflict report found among the four installed mods: nobody else touches the field; a
-- well-behaved mod wraps us and calls through; a mod clobbers us with no call-through at all;
-- two well-behaved wrappers stack; and our own reassert firing a SECOND time after a foreign
-- mod has already wrapped us -- the exact precondition Part 1 hangs on.
--
-- Part 3 confirms the re-entrancy flag resets on the error path, so one throwing mod degrades
-- only that one call rather than permanently disabling every later call for the session.
--
-- Part 4 confirms hook 4's install-or-refuse outcome (RadArcheryRack.lua, unchanged by this
-- feature) reaches the same report through RadArchery.recordHookStatus.
--
-- Part 5 pins the ORDER the two OnGameBoot listeners run in. The report registers when this
-- file parses, ahead of every install, so before 2026-09-07 it read the field one dispatch
-- too early and cried DEGRADED over a healthy hook -- masked on a client by the later OnLoad
-- burst, and the only report a dedicated server ever prints.
--
-- THIS CANNOT SEE A REAL Events.OnGameBoot/OnGameStart FIRING. It proves the delegate chain's
-- arithmetic, not that the event fires -- tools/arrow-selection-audit.py owns the wiring; a
-- real client and a real dedicated server own the rest (Task 7).

local here = (arg and arg[0] or ""):match("^(.*)[/\\][^/\\]*$") or "."
package.path = here .. "/../42/media/lua/shared/?.lua;" .. package.path

local failures = 0
local function check(label, got, want)
    if got ~= want then
        print(string.format("  *** %-58s got %s, want %s", label, tostring(got), tostring(want)))
        failures = failures + 1
    else
        print(string.format("      %-58s %s", label, tostring(got)))
    end
end

print("== Part 1: the naive generalisation, un-fixed ==")

do
    local T = { Reload = function(p, gun) return "vanilla" end }
    local hops = 0
    local originalBegin
    local function radArcheryBegin(p, gun)
        hops = hops + 1
        if hops > 50 then error("CYCLE", 0) end
        if gun ~= "bow" then return originalBegin(p, gun) end
        return "nock"
    end
    local function install()
        local current = T.Reload
        if current == radArcheryBegin then return end
        originalBegin = current
        T.Reload = radArcheryBegin
    end
    install()                                  -- our parse-time install
    local otherOriginal = T.Reload             -- a mod parsing after us captures OURS
    T.Reload = function(p, gun)
        if gun == "magazinegun" then return "other" end
        return otherOriginal(p, gun)
    end
    install()                                  -- OUR reassert, over THAT mod

    local ok = pcall(T.Reload, "p", "shotgun")
    check("the naive shape cycles on the first non-bow call", ok, false)
end

print("")
print("== Part 2: RadArchery.installTableHook, across every known load order ==")

-- OnLoad is stubbed too: RadArcheryHookGuard.lua registers reportHooks on it at file scope.
Events = {
    OnGameBoot  = { Add = function() end, Remove = function() end },
    OnGameStart = { Add = function() end },
    OnLoad      = { Add = function() end },
}

require "RadArcheryHookGuard"

local function scenario(name, build, expectNonBow)
    RadArchery._hookState = {}
    local T = { Reload = function(p, gun) return "vanilla" end }
    local function handleBow(callThrough, p, gun)
        if gun == "bow" then return "nock" end
        return callThrough(p, gun)
    end

    local install = RadArchery.installTableHook("t", T, "Reload", handleBow)
    if build then build(T, install) end
    install()   -- our own reassert firing AFTER whatever `build` did (OnGameBoot/OnGameStart)

    local okBow, bow = pcall(T.Reload, "p", "bow")
    local okNon, non = pcall(T.Reload, "p", "shotgun")
    local okTheirs, theirs = pcall(T.Reload, "p", "magazinegun")

    check(name .. ": bow still nocks", okBow and bow, "nock")
    check(name .. ": non-bow terminates", okNon, true)
    if expectNonBow ~= nil then
        check(name .. ": non-bow resolves to", non, expectNonBow)
    end
    return okTheirs, theirs
end

scenario("nobody else touches the field", nil, "vanilla")

scenario("a well-behaved mod wraps us, calls through (THE CYCLE PRECONDITION)", function(T)
    local cap = T.Reload
    T.Reload = function(p, g)
        if g == "magazinegun" then return "theirs" end
        return cap(p, g)
    end
end, "vanilla")

do
    local okTheirs, theirs = scenario(
        "a mod clobbers us, no call-through at all", function(T)
        T.Reload = function(p, g)
            if g == "magazinegun" then return "theirs" end
            return "theirs-vanilla-path"
        end
    end, "theirs-vanilla-path")
    check("its own feature still resolves", okTheirs and theirs, "theirs")
end

scenario("two well-behaved wrappers stack after us", function(T)
    for i = 1, 2 do
        local cap = T.Reload
        T.Reload = function(p, g)
            if g == "magazinegun" then return "theirs" .. tostring(i) end
            return cap(p, g)
        end
    end
end, "vanilla")

print("")
print("-- repeated reassertion (both OnGameBoot AND OnGameStart firing, nobody else in between) --")
do
    RadArchery._hookState = {}
    local T = { Reload = function(p, gun) return "vanilla" end }
    local function handleBow(callThrough, p, gun)
        if gun == "bow" then return "nock" end
        return callThrough(p, gun)
    end
    local install = RadArchery.installTableHook("t", T, "Reload", handleBow)
    install(); install(); install()
    check("trueOriginal is still vanilla, not re-captured as our own wrapper",
        RadArchery._hookState.t.trueOriginal == T.Reload, false)
    local ok, non = pcall(T.Reload, "p", "shotgun")
    check("three consecutive installs still resolve to vanilla", ok and non, "vanilla")
end

print("")
print("== Part 3: the re-entrancy flag resets on the error path too ==")

do
    RadArchery._hookState = {}
    local T = { Reload = function(p, gun) return "vanilla" end }
    local function handleBow(callThrough, p, gun)
        if gun == "bow" then return "nock" end
        return callThrough(p, gun)
    end
    RadArchery.installTableHook("t", T, "Reload", handleBow)

    local cap = T.Reload
    T.Reload = function(p, g)
        if g == "boom" then error("a foreign mod's own bug", 0) end
        return cap(p, g)
    end

    local ok1 = pcall(T.Reload, "p", "boom")
    check("the throwing call fails, as it would with no hook installed", ok1, false)

    local ok2, non = pcall(T.Reload, "p", "shotgun")
    check("the NEXT call still calls through normally", ok2 and non, "vanilla")
end

print("")
print("== Part 4: hook 4's outcome reaches the same report ==")

do
    RadArchery._hookState = {}
    RadArchery._hookStatus = {}

    RadArchery.recordHookStatus("OnPressRackButton", "installed.")
    check("a successful install is recorded", RadArchery._hookStatus.OnPressRackButton,
        "installed.")

    RadArchery.recordHookStatus("OnPressRackButton",
        "NOT installed: ISReloadWeaponAction.OnPressRackButton was not found.")
    check("a refused install overwrites the previous status",
        RadArchery._hookStatus.OnPressRackButton,
        "NOT installed: ISReloadWeaponAction.OnPressRackButton was not found.")
end
print("")
print("== Part 5: the report is the LAST OnGameBoot listener, so it never reads pre-reassert ==")

-- Mirrors Event.java: callbacks is an ArrayList, Add appends (:104), Remove drops the first
-- identity match (:129), and trigger walks it front to back (:54-66).
local function newBus()
    local function channel()
        local list = {}
        return {
            list = list,
            Add = function(fn) list[#list + 1] = fn end,
            Remove = function(fn)
                for i = 1, #list do
                    if list[i] == fn then
                        table.remove(list, i)
                        return
                    end
                end
            end,
        }
    end
    return { OnGameBoot = channel(), OnGameStart = channel(), OnLoad = channel() }
end

local function fireCapturing(channel)
    local lines = {}
    local realPrint = print
    print = function(s) lines[#lines + 1] = s end
    for i = 1, #channel.list do channel.list[i]() end
    print = realPrint
    return lines
end

-- Rebuilds the harness against a fresh bus, with a mod wrapping us AFTER our parse-time install.
local function bootScenario()
    Events = newBus()
    package.loaded.RadArcheryHookGuard = nil
    RadArchery._hookState = {}
    RadArchery._hookStatus = {}
    require "RadArcheryHookGuard"

    local T = { Reload = function(p, gun) return "vanilla" end }
    local function handleBow(callThrough, p, gun)
        if gun == "bow" then return "nock" end
        return callThrough(p, gun)
    end
    RadArchery.installTableHook("t", T, "Reload", handleBow)

    local cap = T.Reload
    T.Reload = function(p, g) return cap(p, g) end
    return Events.OnGameBoot
end

do
    local boot = bootScenario()
    check("one install leaves exactly 2 OnGameBoot listeners", #boot.list, 2)

    -- THE SHIPPED SHAPE: registered at file scope, the report sat AHEAD of every install.
    local lines = fireCapturing({ list = { boot.list[2], boot.list[1] } })
    check("pre-fix ordering cries DEGRADED over a healthy hook",
        (lines[1] or ""):find("DEGRADED", 1, true) ~= nil, true)
end

do
    local boot = bootScenario()
    local lines = fireCapturing(boot)
    check("one hook, one report line", #lines, 1)
    check("the reassert runs first, so the report reads the field it just wrote",
        (lines[1] or ""):find("installed (ours)", 1, true) ~= nil, true)
end


print("")
if failures == 0 then
    print("PASS -- the installer closes the cycle, and the report reads the field after the reassert")
    os.exit(0)
else
    print(string.format("FAIL -- %d check(s) failed", failures))
    os.exit(1)
end
