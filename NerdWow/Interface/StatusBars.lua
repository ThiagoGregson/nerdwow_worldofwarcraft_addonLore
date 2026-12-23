local _,addon=...
local S={}
addon.StatusBars=S

local function number(value)
    return type(value)=="number" and value==value and math.abs(value)<math.huge and value or nil
end
local function clamp(value,limit) return math.max(0,math.min(value,limit)) end

function S.Experience(value,maximum,level,rest,state,name,multiplier)
    value,maximum,level=number(value),number(maximum),number(level)
    if not value or not maximum or maximum<=0 or not level or level<=0 then return end
    value=clamp(value,maximum)
    rest=number(rest)
    return {value=value,max=maximum,level=level,rested=state==1,restName=name,restMultiplier=multiplier,
        rest=rest and rest>0 and rest or nil,
        forecast=rest and rest>0 and clamp(value+rest,maximum) or nil}
end

-- Valores absolutos, quando a API os fornece, nunca se confundem com o progresso da faixa atual.
function S.Reputation(data)
    if not data.id or not data.name then return end
    local value,maximum=number(data.value),number(data.max)
    if data.capped and (not maximum or maximum<=0) then
        data.value,data.max=nil,nil
    elseif value and maximum and maximum>0 then
        data.value,data.max=clamp(value,maximum),maximum
    else return end
    return data
end

function S.Paragon(total,threshold,pending)
    total,threshold=number(total),number(threshold)
    if not total or total<0 or not threshold or threshold<=0 then return end
    return pending and threshold or total%threshold,threshold
end

function S.Session(now)
    local start=now
    local state={xpTotal=0,reputation={}}
    function state.XP(current,level)
        local previous=state.xp
        state.xp=current
        if not previous then return end
        if not current then
            if level==previous.level+1 then state.xpTotal=state.xpTotal+previous.max-previous.value end
            return
        end
        local gain
        if current.level==previous.level then gain=math.max(0,current.value-previous.value)
        elseif current.level==previous.level+1 then gain=previous.max-previous.value+current.value end
        if gain then state.xpTotal=state.xpTotal+gain end
        return gain,previous
    end
    function state.Reputation(current)
        if not current then return end
        local entry=state.reputation[current.id] or {total=0}
        local old=entry.last
        if old then
            -- Uma mudança de régua (renome → paragão) exige uma nova base. Baús descontados não são perda de reputação.
            if old.kind==current.kind and old.absolute and current.absolute then
                local delta=current.absolute-old.absolute
                if current.kind~="paragon" or delta>0 then entry.total=entry.total+delta end
            elseif old.kind==current.kind and old.rank==current.rank and old.value and current.value then
                entry.total=entry.total+current.value-old.value
            end
        end
        entry.last=current
        state.reputation[current.id]=entry
        return old
    end
    function state.Rate(now,id)
        local entry=id and state.reputation[id]
        local total=id and (entry and entry.total or 0) or state.xpTotal
        local elapsed=now-start
        return total,elapsed>0 and total*3600/elapsed or nil
    end
    return state
end

-- Distância da base da faixa até a base do contêiner que pousa nela, em unidades de UIParent.
function S.Dock(width,height,scale,body,xp,rep)
    if not xp and not rep then return end
    local unit=math.min(width,height*3440/1440)/100
    local row=math.max(.62*unit*scale,body*addon.Typography.CLICK+4)
    local pad=.46*unit*scale
    local seam=math.max(1,.07*unit*scale)
    local count=xp and rep and 2 or 1
    local extent=row*count+pad*2+(count==2 and seam or 0)
    return {left=1.4*unit,right=width-1.4*unit,bottom=31*unit/34.4,extent=extent,
        row=row,pad=pad,seam=seam,foot=math.min(.28*unit*scale,pad)}
end

-- A faixa inteira tem de caber na área livre, inclusive a moldura. Origem no alto, em unidades de UIParent.
function S.Intersections(dock,obstacles)
    local hits={}
    for _,r in ipairs(obstacles) do
        if dock.left<r.right and dock.right>r.left and dock.top<r.bottom and dock.top+dock.extent>r.top then
            hits[#hits+1]=r
        end
    end
    return hits
end

function S.Place(dock,height,obstacles)
    dock.top=height-dock.bottom-dock.extent
    local hits=S.Intersections(dock,obstacles)
    if dock.top<0 or #hits>0 then return nil,hits end
    return dock,hits
end
