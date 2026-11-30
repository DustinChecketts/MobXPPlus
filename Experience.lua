local _, A = ...
local E = {}
A.Experience = E

function E.Grey(p)
    if p <= 5 then return 0 end
    if p < 40 then return p - 5 - math.floor(p / 10) end
    return p - 1 - math.floor(p / 5)
end

function E.ZD(p)
    local bounds = {8, 10, 12, 16, 20, 30, 40, 45, 50, 55, 60}
    local values = {5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16}
    for i, bound in ipairs(bounds) do
        if p < bound then return values[i] end
    end
    return 17
end

-- Provisional nearest-even rule, using integer ratios to avoid half-tie drift.
function E.Round(n, d)
    local q = math.floor(n / d)
    local r = n - q * d
    if r * 2 > d or (r * 2 == d and q % 2 == 1) then return q + 1 end
    return q
end

function E.Base(p, m, forever)
    if m <= E.Grey(p) then return 0 end
    if m >= p then
        return E.Round((45 + 5 * p) * (100 + 5 * math.min(m - p, 4)), 100)
    end
    local zd = E.ZD(p)
    return E.Round((45 + 5 * (forever and m or p)) * math.max(0, zd + m - p), zd)
end

function E.Modified(base, percent, rested)
    return E.Round(base * (100 + percent), 100) + math.min(base, rested)
end

-- Progression
local _, A = ...
local P = {}
A.Progression = P

function P.Kills(remaining, base, percent, rested)
    if not remaining or base <= 0 then return nil end
    local normal = A.Experience.Modified(base, percent, 0)
    if normal <= 0 then return nil end
    local low, high = 0, math.ceil(remaining / normal)
    while low < high do
        local mid = math.floor((low + high) / 2)
        if mid * normal + math.min(rested, mid * base) >= remaining then
            high = mid
        else
            low = mid + 1
        end
    end
    return low
end

function P.Remaining()
    local current = A.Compat.Number(UnitXP("player"))
    local maximum = A.Compat.Number(UnitXPMax("player"))
    if current and maximum and maximum > 0 then
        return math.max(0, maximum - current)
    end
end

-- Modifier detection
local _, A = ...
local C = A.Compat
-- Verified Forever Well Fed: +5% kill XP, +22 spell damage.
local foodSpells = { [1249520] = true, [1248406] = true }
local cached, missingSince, lastRested
function C.Modifiers()
    local raw = GetXPExhaustion()
    local rested = C.Number(raw)
    if rested == nil then rested = C.Readable(raw) and raw == nil and 0 or lastRested or 0 end
    lastRested = rested
    local bonus, auras = 0, {}
    local complete = true
    local data = {
        {name="Rested XP", icon="Interface\\Icons\\Spell_Nature_Sleep", active=rested>0, pool=rested, percent=100, key="rest"},
        {name="Sleeping Bag", icon="Interface\\Icons\\INV_Misc_Bag_10", percent=0, key="bag"},
        {name="XP Food", icon=133943, percent=5, key="food"},
    }
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i=1,40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex,"player",i,"HELPFUL")
            if not ok or not C.Readable(aura) then complete=false; break end
            if not aura then break end
            local id = C.Number(aura.spellId)
            if not id then complete=false end
            if id then
                auras[#auras+1] = id
                local entry = id==429959 and data[2] or ((foodSpells[id] or (A.db and (A.db.foodSpellID==id or (A.db.foodSpells and A.db.foodSpells[id])))) and data[3])
                if entry then
                    local stacks = math.max(1,C.Number(aura.applications) or 1)
                    entry.active = true
                    entry.stacks = stacks
                    entry.icon = C.Number(aura.icon) or entry.icon
                    entry.expires = C.Number(aura.expirationTime)
                    if entry.key=="bag" then entry.percent=math.min(3,stacks) else entry.name="XP Food" end
                end
            end
        end
    end
    local now=GetTime()
    local missing=false
    if cached then
        for i=2,3 do
            local old=cached[i]
            if old.active and not data[i].active and (not old.expires or old.expires==0 or old.expires>now) then missing=true end
        end
    end
    if missing then
        if not missingSince then
            missingSince=now
            C_Timer.After(2.1,function() A.Refresh() end)
        end
        if not complete or now-missingSince<2 then
            for i=2,3 do if not data[i].active then data[i]=cached[i] end end
        end
    else missingSince=nil end
    cached=data
    for i=2,3 do
        local d=data[i]
        if d.active and (not d.expires or d.expires==0 or d.expires>GetTime()) then
            bonus=bonus+d.percent
        else d.active=false end
    end
    return bonus, rested, auras, data
end
