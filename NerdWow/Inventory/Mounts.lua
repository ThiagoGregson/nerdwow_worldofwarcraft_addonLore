local _, addon = ...
local M, Search = {}, addon.ItemSearch
addon.Mounts = M

M.drops={}
function M.Chance(d)
    if d and type(d.chance)=="number" and d.chance>=0 and d.chance<=100 and
        type(d.reference)=="string" and d.reference:find("%S") then return d.chance end
end
function M.Rate(d)
    local rate=M.Chance(d)
    return rate and ("Chance: "..rate.."% · fonte: "..d.reference) or "Chance não informada pelo jogo"
end
-- Restrições conhecidas por feitiço. A usabilidade do jogador vem do diário.
local classes={
    [13819]="PALADIN",[23214]="PALADIN",[5784]="WARLOCK",[23161]="WARLOCK",[48778]="DEATHKNIGHT",
    [229376]="MAGE",[229377]="PRIEST",[229385]="MONK",[229386]="HUNTER",[229387]="DEATHKNIGHT",
    [229388]="WARRIOR",[229417]="DEMONHUNTER",[229438]="HUNTER",[229439]="HUNTER",
    [231434]="ROGUE",[231435]="PALADIN",[231437]="DRUID",[231442]="SHAMAN",
    [231523]="ROGUE",[231524]="ROGUE",[231525]="ROGUE",[231587]="PALADIN",
    [231588]="PALADIN",[231589]="PALADIN",[232412]="WARLOCK",
}
-- sourceType segue a numeração BATTLE_PET_SOURCE, com zero para fonte sem categoria.
local sources = {[0]="outra","saque","missão","vendedor","criação","batalha","conquista","evento","promoção","cartas","loja","descoberta"}
-- Exceções sem chefe no Diário. A referência identifica a origem, nunca uma taxa.
local exceptions={
    [265]={spell=60002,source="raro",exp="wotlk",origin="AllTheThings · Zones · item 44168"},
    [366]={spell=73313,source="missão",exp="wotlk",origin="AllTheThings · Instances · item 52200"},
    [219]={spell=48025,source="evento",exp="tbc",origin="AllTheThings · Holidays · item 37012"},
}
function M.Read(j,id)
    local name,spell,icon,_,usable,source,_,specific,faction,hide,owned = j.GetMountInfoByID(id)
    if not name or (hide and not owned) then return end
    local _,description,text = j.GetMountInfoExtraByID(id)
    local routes=M.drops[id]
    local drop=routes and routes[1]
    if drop and addon.JournalLoot then addon.JournalLoot.Describe(drop) end
    local extra=not drop and exceptions[id]
    if extra and extra.spell~=spell then extra=nil end
    return {id=id,name=name,class=classes[spell],spell=spell,icon=icon,usable=usable,sourceType=source,sourceText=text or "",description=description,
        origin=extra and extra.origin,exp=extra and extra.exp,
        source=drop and "chefe" or extra and extra.source or sources[source] or "outra",faction=specific and (faction==0 and "Horde" or "Alliance") or nil,
        owned=owned,routes=routes,drop=drop,key=Search.Fold(name)}
end

function M.Track(data,id)
    data.tracks=data.tracks or {}
    local t=data.tracks[id] or {attempts=0}
    data.tracks[id]=t
    t.active=not t.active
end

function M.Kill(data,boss,difficulty,now,reset)
    for id,routes in pairs(M.drops) do
        for _,d in ipairs(routes) do
            if d.boss==boss and d.difficulty==difficulty then
                data.kills=data.kills or {}
                local key=id..":"..boss..":"..difficulty
                if (data.kills[key] or 0)<=now then
                    data.kills[key]=reset
                    local t=data.tracks and data.tracks[id]
                    if t and t.active then t.attempts=t.attempts+1 end
                end
            end
        end
    end
end

local function routeStatus(m,d,data,now)
    if d.quest then return "Livre" end
    local reset=data.kills and (data.kills[m.id..":"..d.boss..":"..d.difficulty] or data.kills[m.id])
    if reset and reset>now then return "Derrotado",reset end
    if not data.locks then return "Sem leitura" end
    for _,l in ipairs(data.locks) do
        if l.reset>now and l.map==d.map and l.difficulty==d.difficulty then
            if l.dead[d.boss] or l.dead[d.index] then return "Derrotado",l.reset end
            if l.count<d.index then return "Sem leitura" end
        end
    end
    return "Livre"
end

function M.Status(m,c,now)
    if not m.drop then return end
    if m.faction and c.faction~=m.faction or m.class and m.class~=c.class or
        m.classes and not m.classes[c.class] then return "Incompatível" end
    if m.owned then return "Coletada" end
    local earliest,unknown
    for _,d in ipairs(m.routes or {m.drop}) do
        local state,reset=routeStatus(m,d,c.mounts,now)
        if state=="Livre" then return state,nil,d end
        if reset then earliest=math.min(earliest or reset,reset) else unknown=true end
    end
    if unknown then return "Sem leitura" end
    return "Derrotado",earliest
end

function M.Filter(query,chars,now)
    local terms,words={},{}
    for token in Search.Fold(query):gmatch("%S+") do
        local source=token:match("^fonte:(.+)")
        local exp=token:match("^exp:(.+)")
        local chance=tonumber((token:gsub(",","."):match("^chance<([%d%.]+)$") or ""))
        local who=token:match("^@(.+)")
        local kind=token:match("^tipo:(.+)")
        if kind then terms[#terms+1]=function(m) return m.kind==kind end
        elseif source then terms[#terms+1]=function(m) return Search.Fold(m.source)==source end
        elseif exp then terms[#terms+1]=function(m) return m.exp==exp or m.drop and m.drop.exp==exp end
        elseif chance then terms[#terms+1]=function(m) return M.Chance(m.drop) and m.drop.chance<chance end
        elseif who then terms[#terms+1]=function(m)
            for _,c in ipairs(chars) do
                if Search.Fold(c.name):find(who,1,true)==1 and M.Status(m,c,now)=="Livre" then return true end
            end
        end
        else words[#words+1]=token end
    end
    local tree,err=Search.Parse(table.concat(words," "))
    return function(m)
        if err then return false end
        for _,f in ipairs(terms) do if not f(m) then return false end end
        return #words==0 or Search.Match(tree,{name=m.name.." "..m.sourceText.." "..(m.drop and m.drop.name.." "..m.drop.place or "")})
    end,err
end

function M.Suggest(query,chars)
    local tail=Search.Fold(query):match("%S*$")
    local opts={"tipo:arma","tipo:armadura","exp:classic","exp:cata","exp:mop","exp:legion","exp:wod","exp:bfa","exp:sl","exp:df","exp:tww","exp:midnight","fonte:raro","fonte:evento","fonte:chefe","fonte:vendedor","fonte:conquista","fonte:missão","exp:tbc","exp:wotlk","chance<2","fonte:criação","fonte:saque","-palavra"}
    for _,c in ipairs(chars) do opts[#opts+1]="@"..c.name end
    local out={}
    for _,s in ipairs(opts) do
        if Search.Fold(s):find(tail,1,true)==1 then out[#out+1]=s end
    end
    return out
end
