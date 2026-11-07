-- State: values an interface shows and changes. A control bound to a value shows it, and changes it when the player
-- uses the control; whatever else changes the value updates every control that shows it.
--
--   local s = OGP.UI.State{ name = "", volume = 30, fps = true }
--   s.volume:Get()        s.volume:Set(50)        s.volume:Subscribe(nil, function(value) end)
--   OGP.UI.Slider{ bind = s.volume }
--
--   OGP.UI.State({ volume = 30 }, { persist = "my_addon" })     -- the values are kept on the player's computer
--
-- A value (s.volume) can also be derived: s.volume:Map(function(v) return v .. "%" end) shows as text, read only.

local UI = OGP.UI

local Ref = {}
Ref.__index = Ref

function UI.IsRef(value) return getmetatable(value) == Ref end

-- The current value.
function Ref:Get() return self._get() end

-- Changes the value; whoever shows it is told. Setting the value it already has does nothing.
function Ref:Set(value)
    if not self._set then error("this value is derived (Map) and cannot be set", 2) end
    self._set(value)
end

-- Calls fn(value) each time the value changes, for as long as `owner` (a panel) is valid; nil owner = for ever.
-- Returns a function that stops it.
function Ref:Subscribe(owner, fn)
    return self._subscribe(owner, fn)
end

-- A read-only value computed from this one.
function Ref:Map(map)
    local source = self
    return setmetatable({
        _get = function() return map(source:Get()) end,
        _subscribe = function(owner, fn) return source:Subscribe(owner, function(v) fn(map(v)) end) end,
    }, Ref)
end

local function same(a, b) return a == b and type(a) ~= "table" end

function UI.State(initial, opts)
    if type(initial) ~= "table" then error("OGP.UI.State: give a table of first values", 2) end
    opts = opts or {}
    local values, refs, listeners = {}, {}, {}
    for key, value in pairs(initial) do
        values[key] = value
        if opts.persist then
            local saved = UI.Prefs.Get(opts.persist, key)
            if saved ~= nil and type(saved) == type(value) then values[key] = saved end
        end
    end

    local function notify(key)
        local subs = listeners[key]
        if not subs then return end
        local value = values[key]
        for i = #subs, 1, -1 do
            local sub = subs[i]
            if sub.owner ~= nil and type(sub.owner) ~= "string" and not IsValid(sub.owner) then
                table.remove(subs, i)
            end
        end
        for _, sub in ipairs({ unpack(subs) }) do
            if not sub.dead then
                local ok, err = pcall(sub.fn, value)
                if not ok then OGP.Log.Error("a state subscriber for '%s' failed: %s", tostring(key), tostring(err)) end
            end
        end
    end

    local function set(key, value)
        if same(values[key], value) then return end
        values[key] = value
        if opts.persist then UI.Prefs.Set(opts.persist, key, value) end
        notify(key)
    end

    local function refOf(key)
        if refs[key] then return refs[key] end
        local ref = setmetatable({
            _get = function() return values[key] end,
            _set = function(value) set(key, value) end,
            _subscribe = function(owner, fn)
                local sub = { owner = owner, fn = fn }
                listeners[key] = listeners[key] or {}
                table.insert(listeners[key], sub)
                return function() sub.dead = true end
            end,
        }, Ref)
        refs[key] = ref
        return ref
    end

    local state = {}
    local methods = {
        Get = function(_, key) return values[key] end,
        Set = function(_, key, value)
            if initial[key] == nil then error("this state has no value '" .. tostring(key) .. "'", 2) end
            set(key, value)
        end,
        Values = function()
            local copy = {}
            for k, v in pairs(values) do copy[k] = v end
            return copy
        end,
    }
    return setmetatable(state, {
        __index = function(_, key)
            if methods[key] then return methods[key] end
            if initial[key] == nil then error("this state has no value '" .. tostring(key) .. "' (it has: " .. table.concat((function()
                local names = {}
                for k in pairs(initial) do names[#names + 1] = tostring(k) end
                table.sort(names)
                return names
            end)(), ", ") .. ")", 2) end
            return refOf(key)
        end,
        __newindex = function(_, key)
            error("write s." .. tostring(key) .. ":Set(value), not s." .. tostring(key) .. " = value", 2)
        end,
    })
end

-- A read-only value computed from several others: ui.Derive({ s.layout, s.gap }, function(layout, gap) return ... end).
function UI.Derive(refs, compute)
    local function get()
        local values = {}
        for i, ref in ipairs(refs) do values[i] = ref:Get() end
        return compute(unpack(values, 1, #refs))
    end
    return setmetatable({
        _get = get,
        _subscribe = function(owner, fn)
            local stops = {}
            for i, ref in ipairs(refs) do stops[i] = ref:Subscribe(owner, function() fn(get()) end) end
            return function() for _, stop in ipairs(stops) do stop() end end
        end,
    }, Ref)
end
