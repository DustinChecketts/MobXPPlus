local _, A = ...
local C,E=A.Compat,A.Experience
local R={}
A.Research=R
local previous
local recent = {}
local MAX_AGE = 30
local MAX_RECENT = 32
local function read(v)
    if C.Readable(v) and (type(v)=="string" or type(v)=="number") then return v end
end
local function context()
    local s=A.snapshot or {}
    local t={level=s.level,bonus=s.bonus,rested=s.rested,auras=table.concat(s.auras or {},","),mob=C.Number(UnitLevel("target")),name=read(UnitName("target")),guid=read(UnitGUID("target")),classification=read(UnitClassification("target")),health=C.Number(UnitHealthMax("target")),zone=read(GetRealZoneText()),group=GetNumGroupMembers(),raid=IsInRaid(),maximum=C.Number(UnitXPMax("player"))}
    local _,class=UnitClass("player")
    t.class=read(class)
    local levels={}
    for i=1,t.group do
        local unit=t.raid and "raid"..i or (i==t.group and "player" or "party"..i)
        levels[#levels+1]=C.Number(UnitLevel(unit)) or 0
    end
    table.sort(levels)
    t.groupLevels=table.concat(levels,",")
    return t
end
function R.Capture()
    if not A.db.collectResearch then return end
    local t=context()
    previous=t
    local now=GetTime()
    local count, oldest, oldestTime=0,nil,now
    for guid, entry in pairs(recent) do
        if now-entry.seen>MAX_AGE then recent[guid]=nil
        else
            count=count+1
            if not oldest or entry.seen<oldestTime then oldest,oldestTime=guid,entry.seen end
        end
    end
    if t.guid and t.guid:match("^Creature%-") and t.name and t.mob and t.mob>0 then
        if not recent[t.guid] and count>=MAX_RECENT then recent[oldest]=nil end
        t.seen=now
        recent[t.guid]=t
    end
    if t.level and t.maximum then
        A.db.xpLevels=A.db.xpLevels or {}
        A.db.xpLevels[t.level]=t.maximum
    end
end
function R.Record(message)
    if not A.db.collectResearch or not C.Readable(message) or type(message)~="string" then return end
    local t=previous or context()
    local slain=message:match("^(.-) dies, you gain ")
    local actual=tonumber(message:lower():match("you gain (%d+) experience"))
    local groupBonus=tonumber(message:match("%(%+(%d+) group bonus%)"))
    local source=slain and (t.group>0 and "group" or "solo") or "other"
    local confidence="unmatched"
    local mob=t
    if slain then
        if t.name==slain and t.guid and t.guid:match("^Creature%-") and t.mob and t.mob>0 then
            confidence="target-name"
        else
            local candidate, matches=nil,0
            for _,entry in pairs(recent) do
                if entry.name==slain and GetTime()-entry.seen<=MAX_AGE then
                    candidate=entry
                    matches=matches+1
                end
            end
            if matches==1 then mob=candidate; confidence="recent-name" end
        end
    end
    local store=A.db.research
    store.schema=2
    store.v2Fields="source|confidence|playerLevel|mobLevel|mobName|npcID|classification|groupSize|groupLevels|bonus|priorRested|observedRested|auras|actual|groupBonus|estimate|zone"
    store.v2=store.v2 or {rows={},unique=0,total=0,dropped=0}
    local v=store.v2
    if t.group>0 and not A.db.researchGroups then return end
    local estimate
    if source=="solo" and confidence~="unmatched" and mob.classification=="normal" and t.level and mob.mob then
        estimate=E.Modified(E.Base(t.level,mob.mob,C.forever),t.bonus or 0,t.rested or 0)
    end
    local rawRested=GetXPExhaustion()
    local postRested=C.Number(rawRested)
    if C.Readable(rawRested) and rawRested==nil then postRested=0 end
    local row={source,confidence,t.level or 0,confidence~="unmatched" and mob.mob or 0,slain or "",confidence~="unmatched" and (mob.guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)") or "") or "",mob.classification or "",t.group or 0,t.groupLevels or "",t.bonus or 0,t.rested or 0,postRested or -1,t.auras or "",actual or -1,groupBonus or 0,estimate or -1,t.zone or ""}
    local key=table.concat(row,"|")
    local existing=v.rows[key]
    if existing then existing.count=existing.count+1
    elseif v.unique<10000 then v.rows[key]={count=1}; v.unique=v.unique+1
    else v.dropped=v.dropped+1 end
    v.total=v.total+1
    if estimate and actual and estimate~=actual then
        v.discrepancies=(v.discrepancies or 0)+1
        if A.db.researchDebug then print("MobXPPlus possible discrepancy:",estimate,actual,actual-estimate) end
    end
end
function R.Stats()
    local s=A.db.research
    local v=s.v2
    if v then print("MobXPPlus v2:",v.total,"observations,",v.unique,"unique,",v.dropped,"dropped,",v.discrepancies or 0,"candidate discrepancies.") end
    print("MobXPPlus research:",s.total,"observations,",s.unique,"unique,",s.dropped,"dropped,",s.candidateDiscrepancies or 0,"candidate discrepancies. Export: MobXPPlus.lua in SavedVariables.")
end
