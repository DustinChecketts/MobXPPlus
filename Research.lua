local _, A = ...
local C,E=A.Compat,A.Experience
local R={}
A.Research=R
local target, previous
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
    if t.guid~=target then target=t.guid; previous=t
    elseif t.guid then previous=t end
    if t.level and t.maximum then
        A.db.xpLevels=A.db.xpLevels or {}
        A.db.xpLevels[t.level]=t.maximum
    end
end
function R.Record(message)
    if not A.db.collectResearch or not C.Readable(message) or type(message)~="string" then return end
    local t=previous or context()
    if t.group>0 and not A.db.researchGroups then return end
    local store=A.db.research
    local fields={t.level,t.mob,t.name,t.guid and t.guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)"),t.classification,t.health,t.zone,t.group,t.groupLevels,t.class,t.bonus,t.rested,t.auras}
    local parts={}
    for i=1,13 do parts[i]=tostring(fields[i] or "") end
    local key=table.concat(parts,"|").."|"..message
    local actual=tonumber(message:match("you gain (%d+) experience"))
    local estimate=t.level and t.mob and t.mob>0 and E.Modified(E.Base(t.level,t.mob,C.forever),t.bonus or 0,t.rested or 0) or nil
    local delta=actual and estimate and actual-estimate or nil
    local row=store.rows[key]
    if row then row.count=row.count+1
    elseif store.unique<10000 then
        store.rows[key]={count=1,context=parts,message=message,actual=actual,delta=delta,confidence="unverified target context",estimate=t.level and t.mob and t.mob>0 and E.Modified(E.Base(t.level,t.mob,C.forever),t.bonus or 0,t.rested or 0) or nil}
        store.unique=store.unique+1
    else store.dropped=store.dropped+1 end
    store.total=store.total+1
    if delta and delta~=0 then
        store.candidateDiscrepancies=(store.candidateDiscrepancies or 0)+1
        if A.db.researchDebug and t.group==0 and t.name and message:find(t.name.." dies",1,true)==1 then
            print("MobXPPlus possible discrepancy:",estimate,actual,delta)
        end
    end
end
function R.Stats()
    local s=A.db.research
    print("MobXPPlus research:",s.total,"observations,",s.unique,"unique,",s.dropped,"dropped,",s.candidateDiscrepancies or 0,"candidate discrepancies. Export: MobXPPlus.lua in SavedVariables.")
end
