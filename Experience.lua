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
local C = A.Compat or {}
-- Observed Forever Well Fed variants granting 5% kill XP.
local foodSpells = { [1249520] = true, [1248406] = true, [1249519] = true, [1249521] = true, [1248420] = true, [1248422] = true }
local cached, missingSince, lastRested
local descriptions = {}
local lastAuras = {}
local function readableText(v)
    if C.Readable(v) and type(v)=="string" then return v end
end
-- Read structured tooltip data first; unavailable text remains unknown.
local function tooltipText(aura,index,filter)
    if not index or not C_TooltipInfo then return end
    local function read(fn,...)
        if not fn then return end
        local ok,tip=pcall(fn,...)
        if not ok or not C.Readable(tip) or not tip or not C.Readable(tip.lines) or not tip.lines then return end
        local lines={}
        for _,line in ipairs(tip.lines) do
            if C.Readable(line) then
                local value=readableText(line.leftText)
                if value and value ~= readableText(aura.name) and not value:find("remaining%s*$") and not value:match("^Spell ID:") then lines[#lines+1]=value end
            end
        end
        if #lines>0 then return table.concat(lines," ")
        end
    end
    local instance=C.Number(aura.auraInstanceID)
    local fn
    if filter=="HELPFUL" then fn=C_TooltipInfo.GetUnitBuffByAuraInstanceID else fn=C_TooltipInfo.GetUnitDebuffByAuraInstanceID end
    return (instance and read(fn,"player",instance)) or read(C_TooltipInfo.GetUnitAura,"player",index,filter)
end

function E.FoodXP(desc)
    if type(desc)~="string" then return nil end
    local lower=desc:lower():gsub("%s+"," ")
    for sentence in lower:gmatch("[^.!?]+") do
        local n=sentence:match("experience gained from kills increased by (%d+)%%")
            or sentence:match("increases experience gained by (%d+)%%")
            or sentence:match("(%d+)%% increased experience gained from kills")
        if n then return tonumber(n) end
    end
end

local attempts={}
local observed={}
local retryPending=false
local function retryDiscovery()
    if retryPending then return end
    retryPending=true
    C_Timer.After(10.1,function()
        retryPending=false
        if A.Refresh then A.Refresh() end
    end)
end

local function spellDescription(id)
    local fn=C_Spell and C_Spell.GetSpellDescription or GetSpellDescription
    if not fn then return end
    local ok,value=pcall(fn,id)
    if ok then return readableText(value) end
end
local function discover(aura,index,filter)
    local id=C.Number(aura.spellId)
    local name=readableText(aura.name)
    if not id then return end
    local db=A.db
    local research=db and db.collectResearch
    local food=name=="Well Fed"
    if not research and not food then return end
    local known=foodSpells[id] or (db and (db.foodSpellID==id or (db.foodSpells and db.foodSpells[id])))
    if not research and known then return end
    local desc=descriptions[id]
    local now=GetTime()
    if not desc and index and (not attempts[id] or now-attempts[id]>=10) then
        attempts[id]=now
        desc=tooltipText(aura,index,filter)
        if food and not known and not E.FoodXP(desc) then
            local alternate=spellDescription(id)
            if E.FoodXP(alternate) then desc=alternate end
        end
        if desc and (not food or known or E.FoodXP(desc)) then descriptions[id]=desc end
    end
    if food and not known and not E.FoodXP(desc) and index then retryDiscovery() end
    if food and db then
        db.foodSpells=db.foodSpells or {}
        if E.FoodXP(desc)==5 then db.foodSpells[id]=true end
    end
    if research then
        local log=db.buffDiscovery or {}; db.buffDiscovery=log
        local row=log[id]
        if not row then row={}; log[id]=row end
        row.name=name or row.name
        row.id=id
        row.icon=C.Number(aura.icon) or row.icon
        row.description=desc or row.description
        row.filter=filter or row.filter
        row.duration=C.Number(aura.duration) or row.duration
        row.maxStacks=math.max(row.maxStacks or 0,C.Number(aura.applications) or 0)
        row.firstSeen=row.firstSeen or time()
        row.lastSeen=time()
        row.build=select(2,GetBuildInfo())
        if not observed[id] then row.observations=(row.observations or 0)+1; observed[id]=true end
        row.xpBonus=(foodSpells[id] or (db.foodSpells and db.foodSpells[id])) and 5 or E.FoodXP(desc)
    end
    return desc
end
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
    local function apply(aura,index)
        local id=C.Number(aura.spellId)
        local name=readableText(aura.name)
        discover(aura,index,"HELPFUL")
        local food=id and (foodSpells[id] or (A.db and (A.db.foodSpellID==id or (A.db.foodSpells and A.db.foodSpells[id]))))
        local entry=(id==429959 or (name=="Well-Rested" or name=="Sleeping Bag")) and data[2] or (food and data[3])
        if entry then
            local stacks=C.Number(aura.applications)
            entry.active=true; entry.stacks=math.max(1,stacks or (cached and cached[entry.key=="bag" and 2 or 3].stacks) or 1)
            entry.icon=C.Number(aura.icon) or entry.icon
            entry.expires=C.Number(aura.expirationTime)
            if entry.key=="bag" then entry.percent=math.min(3,entry.stacks) end
        end
    end
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i=1,40 do
            local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex,"player",i,"HELPFUL")
            if not ok or not C.Readable(aura) then complete=false; break end
            if not aura then
                if i == 1 and #lastAuras > 0 then complete = false end
                break
            end
            local id = C.Number(aura.spellId)
            if not id then complete=false end
            if id then auras[#auras+1]=id end
            apply(aura,i)
        end
    end
    if A.db and A.db.collectResearch and C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i=1,40 do
            local ok,aura=pcall(C_UnitAuras.GetAuraDataByIndex,"player",i,"HARMFUL")
            if not ok or not C.Readable(aura) or not aura then break end
            discover(aura,i,"HARMFUL")
        end
    end
    if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        local ids={429959}
        for id in pairs(foodSpells) do ids[#ids+1]=id end
        for id in pairs(A.db and A.db.foodSpells or {}) do
            if not foodSpells[id] then ids[#ids+1]=id end
        end
        for _,id in ipairs(ids) do
            local ok,aura=pcall(C_UnitAuras.GetPlayerAuraBySpellID,id)
            if ok and C.Readable(aura) and aura then apply(aura) end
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
    if complete then
        lastAuras = auras
    elseif #auras == 0 then
        auras = lastAuras
    end
    return bonus, rested, auras, data
end
