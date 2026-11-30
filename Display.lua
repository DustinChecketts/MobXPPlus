local _, A = ...
local bar, buttons, ticker
local function tick()
    local timed = false
    for _, b in ipairs(buttons) do
        if b:IsShown() then
            local d = b.data
            local remaining = d.active and d.expires and d.expires > 0 and math.max(0,d.expires-GetTime())
            if remaining then
                if remaining == 0 then A.Refresh(); return end
                timed = true
            end
            b.timer:SetText(remaining and (remaining >= 60 and math.ceil(remaining/60).."m" or math.ceil(remaining).."s") or "")
            local warning = remaining and remaining <= A.db.warnSeconds and A.db.flashBuffs
            b.icon:SetAlpha(warning and (0.65+0.35*math.cos(GetTime()*5)) or 1)
            b.timer:SetTextColor(warning and 1 or 1,warning and 0.55 or 1,warning and 0.1 or 1)
        end
    end
    if not timed and ticker then ticker:Cancel(); ticker=nil end
end

function A.LayoutBuffs(parent, data, top, suppressed)
    local db=A.db
    if not bar then
        bar=CreateFrame("Frame",nil,parent)
        buttons={}
        for i=1,3 do
            local b=CreateFrame("Frame",nil,bar)
            b.icon=b:CreateTexture(nil,"ARTWORK")
            b.icon:SetPoint("TOP")
            b.stack=b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
            b.stack:SetPoint("TOPRIGHT",b.icon,"TOPRIGHT")
            b.value=b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
            b.value:SetPoint("TOP",b.icon,"BOTTOM",0,-1)
            b.timer=b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
            b.timer:SetPoint("TOP",b.value,"BOTTOM",0,-1)
            b:EnableMouse(true)
            b:SetScript("OnEnter",function(self)
                local d=self.data
                GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
                GameTooltip:AddLine(d.name)
                GameTooltip:AddLine(d.included and "Included in XP estimates" or "Not included in XP estimates",1,1,1)
                if d.pool then GameTooltip:AddLine("Remaining rested XP: "..d.pool) end
                if d.active then GameTooltip:AddLine("Bonus: +"..d.percent.."%") end
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave",function() GameTooltip:Hide() end)
            buttons[i]=b
        end
        bar:SetScript("OnHide",function() if ticker then ticker:Cancel(); ticker=nil end end)
        bar:SetScript("OnShow",function()
            for _, b in ipairs(buttons) do
                if b:IsShown() and b.data and b.data.active and b.data.expires and b.data.expires>GetTime() then
                    if not ticker then ticker=C_Timer.NewTicker(0.25,tick) end
                    break
                end
            end
        end)
    end
    local count=0
    local cell=db.iconSize
    local hasTimer=false
    for _,d in ipairs(data) do
        if d.active and d.expires and d.expires>GetTime() then hasTimer=true end
    end
    local height=db.iconSize+(db.showBuffValues and 12 or 0)+(db.showBuffTimers and hasTimer and 12 or 0)
    for i,b in ipairs(buttons) do
        local d=data[i]
        d.included=d.active and (i==1 and db.rested or i~=1 and db.buffs)
        b.data=d
        local show=not suppressed and db.showBuffIcons and db.visible and (d.active or db.showInactiveBuffs)
        b:SetShown(show)
        if show then
            b:SetSize(cell,height)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT",count*(cell+db.iconGap),0)
            b.icon:SetSize(db.iconSize,db.iconSize)
            b.icon:SetTexture(d.icon)
            b.icon:SetDesaturated(not d.included)
            b.stack:SetText(db.showBuffStacks and d.active and d.stacks or "")
            b.value:SetText(d.active and (i==1 and "2x" or d.percent.."%") or "-")
            b.value:SetShown(db.showBuffValues)
            b.timer:ClearAllPoints()
            b.timer:SetPoint("TOP",db.showBuffValues and b.value or b.icon,"BOTTOM",0,-1)
            b.timer:SetShown(db.showBuffTimers and hasTimer)
            count=count+1
        end
    end
    local width=math.max(0,count*cell+(count-1)*db.iconGap)
    bar:ClearAllPoints()
    bar:SetPoint("TOP",parent,"TOP",0,-top)
    bar:SetSize(math.max(1,width),math.max(1,height))
    bar:SetShown(count>0)
    if count>0 then
        tick()
        if not ticker and bar:IsVisible() then
            for _,b in ipairs(buttons) do
                if b:IsShown() and b.data.active and b.data.expires and b.data.expires>GetTime() then
                    ticker=C_Timer.NewTicker(0.25,tick)
                    break
                end
            end
        end
    end
    return width,count>0 and height+db.buffGap or 0
end

-- Notifications
local _, A = ...
local previous, timer = {}, nil
local function notify(message)
    local db = A.db
    if db.notifyChat then print("|cff80ccffMobXPPlus:|r "..message) end
    if db.notifyScreen and UIErrorsFrame then UIErrorsFrame:AddMessage(message,1,0.8,0.2) end
    if db.notifySound and PlaySound and SOUNDKIT then
        local sound = SOUNDKIT.READY_CHECK or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
        if sound then PlaySound(sound,"Master") end
    end
end
function A.PreviewNotification()
    notify("XP buff notification test")
end
function A.UpdateNotifications(data, level)
    local db, now = A.db, GetTime()
    local nextDelay
    if timer then timer:Cancel(); timer=nil end
    for _, d in ipairs(data) do
        local old = previous[d.key]
        local enabled = db["monitor_"..d.key]
        local expires = d.active and d.expires and d.expires > 0 and d.expires or nil
        local warned = old and old.expires == expires and old.warned
        if d.key == "rest" then
            local low = d.active and d.pool <= db.restKills * A.Experience.Base(level,level,A.Compat.forever)
            if enabled and db.warnRest and low and old and not old.low then notify("Rested XP running low.") end
            if enabled and db.expireRest and old and old.active and not d.active then notify("Rested XP depleted.") end
            previous[d.key]={active=d.active,low=low}
        else
            if enabled and db.notifyExpired and old and old.active and not d.active and old.expires and now >= old.expires-1 then
                notify(d.name.." expired.")
            end
            if expires then
                local remaining=expires-now
                if enabled and db.notifySoon and remaining <= db.warnSeconds and not warned then
                    notify(d.name.." expires in "..math.ceil(remaining).." seconds.")
                    warned=true
                end
                local delay=remaining
                if enabled and db.notifySoon and not warned then delay=math.min(delay,remaining-db.warnSeconds) end
                nextDelay=math.min(nextDelay or delay,delay)
            end
            previous[d.key]={active=d.active,expires=expires,warned=warned}
        end
    end
    if nextDelay then timer=C_Timer.NewTimer(math.max(0.1,nextDelay+0.05),function() timer=nil; A.Refresh() end) end
end

-- XP table
local _, A = ...
local C,E = A.Compat,A.Experience
local frame = CreateFrame("Frame", "MobXPPlusFrame", UIParent)
frame:SetSize(100, 40)
frame:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
frame:SetMovable(true)
frame:SetClampedToScreen(true)
frame:RegisterForDrag("LeftButton")
frame:Hide()
local bg = frame:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
title:SetPoint("TOP", 0, -5)
local rows = {}
frame:SetScript("OnDragStart", function(self)
    if not A.db.locked then self:StartMoving() end
end)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local x, y = self:GetCenter()
    local cx, cy = UIParent:GetCenter()
    local ratio = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
    A.db.x, A.db.y = x * ratio - cx, y * ratio - cy
    A.ApplyPosition()
end)

function A.ApplyPosition()
    local ratio = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if type(A.db.x) ~= "number" or type(A.db.y) ~= "number" then
        A.db.x, A.db.y = nil, nil
    end
    frame:ClearAllPoints()
    frame:SetPoint("CENTER", UIParent, "CENTER", (A.db.x or 200) / ratio, (A.db.y or 0) / ratio)
end

function A.ResetPosition()
    A.db.x, A.db.y = nil, nil
    A.ApplyPosition()
end

function A.Refresh()
    if not A.db then return end
    local p = C.Number(UnitLevel("player"))
    if not p or p < 1 then return end
    local bonus, rested, auras, modifierData = C.Modifiers()
    A.snapshot = { level = p, bonus = bonus, rested = rested, auras = auras,
        target = C.Number(UnitLevel("target")) }
    bonus = A.db.buffs and bonus or 0
    rested = A.db.rested and rested or 0
    A.UpdateNotifications(modifierData,p)
    title:SetText("Mob XP")
    bg:SetColorTexture(0, 0, 0, A.db.opacity)
    frame:EnableMouse(not A.db.locked)
    local db = A.db
    local scale = db.scale / 100
    if frame:GetScale() ~= scale then
        frame:SetScale(scale)
        A.ApplyPosition()
    end
    local font, _, flags = GameFontHighlightSmall:GetFont()
    title:SetFont(font, db.fontSize, flags)
    title:ClearAllPoints()
    title:SetPoint("TOP", 0, -db.padY)
    title:SetShown(db.showTitle and p<C.maxLevel)
    local capped = p >= C.maxLevel
    local rowHeight = math.max(db.rowHeight, db.fontSize + 2)
    local top = db.padY + (db.showTitle and not capped and (title:GetStringHeight() + db.titleGap) or 0)
    local buffWidth, buffHeight = A.LayoutBuffs(frame, modifierData, top, capped)
    top = top + buffHeight
    local low = math.max(1, E.Grey(p) + 1, db.customRange and p - db.below or 1)
    local high = math.min(C.maxLevel, p + (db.customRange and db.above or 5))
    local combined = db.combineCap and high >= p+4
    if combined then high=p+4 end
    local plus = combined or high == C.maxLevel
    if capped then low, high = E.Grey(p)+1, E.Grey(p)+1 end
    local remaining = db.showKills and not capped and A.Progression.Remaining() or nil
    local first, last, step = high, low, -1
    if db.ascending then first, last, step = low, high, 1 end
    local count, levelWidth, xpWidth, killsWidth = 0, 0, 0, 0
    for m = first, last, step do
        count = count + 1
        local row = rows[count]
        if not row then
            row = CreateFrame("Frame", nil, frame)
            row.highlight = row:CreateTexture(nil, "BACKGROUND")
            row.highlight:SetAllPoints()
            row.border = {}
            for _, edge in ipairs({"TOP","BOTTOM","LEFT","RIGHT"}) do
                local line = row:CreateTexture(nil,"ARTWORK")
                if edge=="TOP" or edge=="BOTTOM" then
                    line:SetHeight(1)
                    line:SetPoint(edge.."LEFT")
                    line:SetPoint(edge.."RIGHT")
                else
                    line:SetWidth(1)
                    line:SetPoint("TOP"..edge)
                    line:SetPoint("BOTTOM"..edge)
                end
                row.border[#row.border+1]=line
            end
            row.kills = row:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
            row.kills:SetPoint("RIGHT")
            row.level = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.level:SetPoint("LEFT")
            row.xp = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.xp:SetPoint("RIGHT")
            rows[count] = row
        end
        local r, g, b = C.Color(p, m)
        local dr,dg,dbb = r,g,b
        if not db.colored then r, g, b = 1, 1, 1 end
        row.level:SetFont(font, db.fontSize, flags)
        row.xp:SetFont(font, db.fontSize, flags)
        row.level:SetText(capped and ("Non-trivial: "..m.."+") or (plus and m==high and (m.."+") or m))
        row.level:SetTextColor(r, g, b)
        local base = E.Base(p,m,C.forever)
        row.xp:SetText(capped and "" or E.Modified(base,bonus,rested))
        row.kills:SetFont(font,db.fontSize,flags)
        local kills = remaining and A.Progression.Kills(remaining,base,bonus,rested)
        row.kills:SetText(db.showKills and not capped and (kills or "-") or "")
        row.kills:SetShown(db.showKills and not capped)
        killsWidth = math.max(killsWidth,row.kills:GetStringWidth())
        row.xp:SetTextColor(r, g, b)
        local own = not capped and db.highlight and m==p
        local target = not capped and db.targetHighlight and (m==A.snapshot.target or (plus and m==high and A.snapshot.target and A.snapshot.target>high))
        if own then row.highlight:SetColorTexture(1,1,1,db.playerAlpha/100)
        elseif target then row.highlight:SetColorTexture(dr,dg,dbb,db.targetAlpha/100) end
        row.highlight:SetShown(not not (own or target))
        for _,line in ipairs(row.border) do
            line:SetColorTexture(dr,dg,dbb,1)
            line:SetShown(not not target)
        end
        levelWidth = math.max(levelWidth, row.level:GetStringWidth())
        xpWidth = math.max(xpWidth, row.xp:GetStringWidth())
        row:Show()
    end
    for i = count + 1, #rows do rows[i]:Hide() end
    local extra = db.showKills and not capped and (killsWidth+db.killsGap) or 0
    local width = math.max(buffWidth, levelWidth + xpWidth + (capped and 0 or db.columnGap) + extra)
    if db.showTitle and not capped then width = math.max(width, title:GetStringWidth()) end
    for i = 1, count do
        local row = rows[i]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", db.padX, -top - (i - 1) * rowHeight)
        row:SetSize(width, rowHeight)
        row.xp:ClearAllPoints()
        row.xp:SetPoint("RIGHT",-extra,0)
    end
    frame:SetSize(math.max(1, width + 2 * db.padX), math.max(1, top + count * rowHeight + db.padY))
    local combat = UnitAffectingCombat("player")
    local inside = IsInInstance()
    frame:SetAlpha(db.overall/100 * (db.fadeIdle and not combat and db.idle/100 or 1))
    frame:SetShown((not capped or db.endgame) and db.visible and (not db.combatOnly or combat) and (not db.hideRest or not IsResting()) and (not db.hideInstance or not inside))
end

