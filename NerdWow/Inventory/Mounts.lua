local _, addon = ...
local M, Search = {}, addon.ItemSearch
addon.Mounts = M

-- IDs de montaria, feitiço, mapa e DungeonEncounter (não JournalEncounter).
M.drops = {
    [183]={spell=40192,map=550,index=4,chance=1.7,boss=733,difficulty=4,place="O Olho, Bastilha da Tormenta · 25",exp="tbc",name="Kael'thas Andassol"},
    [185]={spell=41252,map=556,index=2,chance=1.61,boss=1904,difficulty=2,place="Salões dos Sethekk · Heroico",exp="tbc",name="Anzu"},
    [363]={spell=72286,map=631,index=12,chance=.77,boss=1106,difficulty=6,place="Cidadela da Coroa de Gelo · 25 Heroico",exp="wotlk",name="O Lich Rei"},
    [213]={spell=46628,map=585,index=4,boss=1894,difficulty=2,place="Terraço dos Magísteres · Heroico",exp="tbc",name="Kael'thas Andassol"},
}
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
function M.Read(j,id)
    local name,spell,icon,_,usable,source,_,specific,faction,hide,owned = j.GetMountInfoByID(id)
    if not name or (hide and not owned) then return end
    local _,_,text = j.GetMountInfoExtraByID(id)
    local drop=M.drops[id]
    if drop and drop.spell~=spell then drop=nil end
    return {id=id,name=name,class=classes[spell],spell=spell,icon=icon,usable=usable,sourceType=source,sourceText=text or "",
        source=drop and "chefe" or sources[source] or "outra",faction=specific and (faction==0 and "Horde" or "Alliance") or nil,
        owned=owned,drop=drop,key=Search.Fold(name)}
end

function M.Track(data,id)
    data.tracks=data.tracks or {}
    local t=data.tracks[id] or {attempts=0}
    data.tracks[id]=t
    t.active=not t.active
end

function M.Kill(data,boss,difficulty,now,reset)
    for id,d in pairs(M.drops) do
        if d.boss==boss and d.difficulty==difficulty then
            data.kills=data.kills or {}
            if (data.kills[id] or 0)>now then return end
            data.kills[id]=reset
            local t=data.tracks and data.tracks[id]
            if t and t.active then t.attempts=t.attempts+1 end
        end
    end
end

function M.Status(m,c,now)
    local d,data=m.drop,c.mounts
    if not d or m.owned then return end
    if m.faction and c.faction~=m.faction or m.class and m.class~=c.class then return "Incompatível" end
    local reset=data.kills and data.kills[m.id]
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

function M.Filter(query,chars,now)
    local terms,words={},{}
    for token in Search.Fold(query):gmatch("%S+") do
        local source=token:match("^fonte:(.+)")
        local exp=token:match("^exp:(.+)")
        local chance=tonumber((token:gsub(",","."):match("^chance<([%d%.]+)$") or ""))
        local who=token:match("^@(.+)")
        if source then terms[#terms+1]=function(m) return Search.Fold(m.source)==source end
        elseif exp then terms[#terms+1]=function(m) return m.drop and m.drop.exp==exp end
        elseif chance then terms[#terms+1]=function(m) return m.drop and m.drop.chance and m.drop.chance<chance end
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
    local opts={"fonte:chefe","fonte:vendedor","fonte:conquista","fonte:missão","exp:tbc","exp:wotlk","chance<2","fonte:criação","fonte:saque","-palavra"}
    for _,c in ipairs(chars) do opts[#opts+1]="@"..c.name end
    local out={}
    for _,s in ipairs(opts) do
        if Search.Fold(s):find(tail,1,true)==1 then out[#out+1]=s end
    end
    return out
end
