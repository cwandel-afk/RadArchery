-- Re-entrancy-safe, re-assertable installer for a contested vanilla table field, and the one
-- startup report naming every hook of this shape plus hook 4's listener swap. See
-- arrow-nocking.md, "The shared hook-install harness".

RadArchery = RadArchery or {}
RadArchery._hookState = RadArchery._hookState or {}
RadArchery._hookStatus = RadArchery._hookStatus or {}

-- Forward-declared: every install pushes this back to OnGameBoot's tail (see installTableHook).
local reportHooks

-- `name` keys this hook's OWN state so two hooks never share a re-entrancy flag.
function RadArchery.installTableHook(name, obj, field, handleBow)
    local state = { obj = obj, field = field, inFlight = false }
    RadArchery._hookState[name] = state

    local ours
    -- Re-entered mid-dispatch: our reassert wrapped a mod that captured US -- fall to true vanilla.
    local function callThrough(...)
        if state.inFlight then
            return state.trueOriginal(...)
        end
        state.inFlight = true
        -- pcall, not a bare call: one throwing mod must not leave inFlight stuck true forever.
        local ok, result = pcall(state.delegate, ...)
        state.inFlight = false
        if not ok then error(result, 0) end
        return result
    end

    ours = function(...)
        return handleBow(callThrough, ...)
    end
    state.ours = ours

    -- Idempotent by identity: a second firing must not nest the wrapper around itself.
    local function install()
        local current = obj[field]
        if current == ours then return end
        if state.trueOriginal == nil then state.trueOriginal = current end
        state.delegate = current
        obj[field] = ours
    end

    install()
    -- OnGameStart/OnLoad never fire on a dedicated server (IngameState.enter() is never called).
    Events.OnGameBoot.Add(install)
    Events.OnGameStart.Add(install)

    -- The report parsed BEFORE any install, so it would read the field before the reassert ran.
    Events.OnGameBoot.Remove(reportHooks)
    -- Remove+Add moves it to the tail -- Event.java:104 appends, :129 removes, :54-66 in order.
    Events.OnGameBoot.Add(reportHooks)

    return install
end

-- Hook 4 keeps its own install-or-refuse path; it only RECORDS the outcome here.
function RadArchery.recordHookStatus(name, status)
    RadArchery._hookStatus[name] = status
end

-- One line per hook that registered in THIS deployment -- a server never mentions lua/client.
function reportHooks()
    for name, state in pairs(RadArchery._hookState) do
        if state.obj[state.field] == state.ours then
            print("[RadArchery] " .. name .. " hook: installed (ours).")
        else
            print("[RadArchery] " .. name .. " hook DEGRADED: something replaced " .. name ..
                " after our own install last ran -- if bows stop nocking or racking, that mod "
                .. "likely replaces the field instead of calling through it.")
        end
    end
    for name, status in pairs(RadArchery._hookStatus) do
        print("[RadArchery] " .. name .. " hook: " .. status)
    end
end

-- Twice on SP/MP client (OnGameBoot then OnLoad); once on a server, where only OnGameBoot fires.
Events.OnGameBoot.Add(reportHooks)
Events.OnLoad.Add(reportHooks)
