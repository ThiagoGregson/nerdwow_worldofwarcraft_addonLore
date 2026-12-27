local _,addon=...
-- Inventário da conta (Roadmap 3.8, Dev/Inventário-da-conta.md). Lua puro: guarda e lê NerdWow_Inventory, sem API do
-- jogo. Quem fotografa as bolsas e os bancos é Integration/AccountInventory.lua; quem busca é Inventory/ItemSearch.lua.
--
-- Esquema 1 (aditivo; campo desconhecido é preservado):
--   NerdWow_Inventory = {
--     schemaVersion = 1,
--     chars = { [GUID] = { name, realm, class, level, faction, guild = chave da guilda ou nil, updated = hora,
--               places = { bags = lugar, bank = lugar, equip = lugar },
--               newSeen = "chave;chave;..." } },             -- 0.56.4 (aditivo): itens novos já vistos (NewItemsSeen)
--     warband = lugar,                                   -- banco do Bando de Guerra: um só para a conta
--     guilds = { ["Guilda-Reino"] = { name, realm, place = lugar } },
--   }
--   lugar = { t = hora da última foto, tabs = { [aba] = itens codificados }, seen = { [aba] = hora } }
--   itens codificados: "itemString*quantidade*marcas;..." (Encode/Decode). itemString sem o prefixo "item:" e sem os
--   campos vazios do fim; outros tipos de link ("battlepet:", "keystone:") ficam com o prefixo. Marcas: "b" vinculado
--   no momento da foto, "u" ligado ao Bando de Guerra até equipar.
-- Privacidade: só os personagens do próprio jogador (GUID, nome, reino) e o nome da guilda dele. Nunca nome de outro
-- jogador (o registro de transações do banco da guilda não é lido nem gravado).
local A={SCHEMA=1,MAX_CHARS=60,MAX_GUILDS=12,MAX_TABS=12,MAX_TEXT=48,MAX_NEW_SEEN=256*97}
addon.AccountInventory=A
-- Lugares e abas. bags: 1 = bolsas (0 a 4), 2 = bolsa de reagentes (5). bank: abas do banco do personagem (BagIndex 6 a
-- 14). warband: abas do Bando de Guerra (15 a 23). guild: abas do banco da guilda (1 a 8). equip: 1 = equipado.
A.PLACES={"bags","bank","warband","guild","equip"}
A.CHAR_PLACES={bags=true,bank=true,equip=true}
A.BAG_TAB={[0]=1,[1]=1,[2]=1,[3]=1,[4]=1,[5]=2}
A.BANK_FIRST,A.WARBAND_FIRST=6,15
-- Contrato para as próximas entregas (mover, reunir e guardar): de lugar e aba para o BagIndex da 12.1.7.
function A.BagIndexOf(place,tab)
    if place=="bank" and type(tab)=="number" then return A.BANK_FIRST+tab-1 end
    if place=="warband" and type(tab)=="number" then return A.WARBAND_FIRST+tab-1 end
    if place=="bags" then return tab==2 and 5 or 0 end
end

local function text(value,limit)
    if type(value)~="string" or value=="" then return nil end
    if #value>(limit or A.MAX_TEXT) then value=value:sub(1,limit or A.MAX_TEXT) end
    return value
end
local function count(value) return type(value)=="number" and value>=0 and value==math.floor(value) and value<2^31 end
local function copy(value)
    if type(value)~="table" then return value end
    local result={}; for key,item in pairs(value) do result[key]=copy(item) end; return result
end
A.Copy=copy

-- Links ---------------------------------------------------------------------------------------------------------------
-- "|cnIQ4:|Hitem:212345::::::::80:253::13:2:10354:1540|h[Nome]|h|r" -> "212345::::::::80:253::13:2:10354:1540"
function A.ItemString(link)
    if type(link)~="string" then return nil end
    local kind,body=link:match("|H(%a+):([^|]+)|h")
    if not kind then kind,body=link:match("^(%a+):(.+)$") end
    if not kind then if link:match("^%d+[%d:%-]*$") then kind,body="item",link else return nil end end
    body=body:gsub(":+$","")
    if body=="" then return nil end
    if kind=="item" then return body end
    return kind..":"..body
end
-- itemString -> link para a dica e para C_Item ("item:..." ou o tipo original).
function A.Link(itemString)
    if type(itemString)~="string" then return nil end
    if itemString:match("^%a+:") then return itemString end
    return "item:"..itemString
end
function A.ItemID(itemString)
    if type(itemString)~="string" then return nil end
    return tonumber(itemString:match("^(%d+)"))
end

-- Itens de uma aba: { { item = itemString, count, bound = bool, untilEquip = bool }, ... } <-> texto compacto. Pilhas
-- iguais (mesmo item e mesmas marcas) somam.
function A.Encode(entries)
    local order,merged={},{}
    for _,entry in ipairs(type(entries)=="table" and entries or {}) do
        local item=type(entry)=="table" and A.ItemString(entry.item or entry.link)
        local n=type(entry)=="table" and (entry.count or 1)
        if item and count(n) and n>0 and not item:find("[;%*]") then
            local marks=(entry.bound and "b" or "")..(entry.untilEquip and "u" or "")
            local key=item.."*"..marks
            if not merged[key] then merged[key]={item=item,count=0,marks=marks}; order[#order+1]=key end
            merged[key].count=merged[key].count+n
        end
    end
    local parts={}
    for _,key in ipairs(order) do
        local e=merged[key]
        parts[#parts+1]=e.item..(e.count~=1 and "*"..e.count or (e.marks~="" and "*1" or ""))..(e.marks~="" and "*"..e.marks or "")
    end
    return table.concat(parts,";")
end
function A.Decode(textValue,yield)
    local list={}
    if type(textValue)~="string" or textValue=="" then return list end
    for part in textValue:gmatch("[^;]+") do
        if yield then yield() end
        local item,n,marks=part:match("^([^%*]+)%*?(%d*)%*?(%a*)$")
        if item then
            list[#list+1]={item=item,count=tonumber(n) or 1,bound=marks:find("b",1,true)~=nil,untilEquip=marks:find("u",1,true)~=nil}
        end
    end
    return list
end

-- Raiz ------------------------------------------------------------------------------------------------------------
local function validPlace(place)
    if type(place)~="table" then return nil end
    local clean={t=count(place.t) and place.t or nil,tabs={},seen={}}
    if type(place.tabs)=="table" then
        for tab,value in pairs(place.tabs) do
            if type(tab)=="number" and tab>=1 and tab<=A.MAX_TABS and type(value)=="string" then clean.tabs[tab]=value end
        end
    end
    if type(place.seen)=="table" then
        for tab,value in pairs(place.seen) do if clean.tabs[tab] and count(value) then clean.seen[tab]=value end end
    end
    return clean
end

-- Tarefas (0.28.0): { owner = GUID de um personagem da conta, item = itemString, count, key = aba de destino (chave da
-- organização: "warband:<BagIndex>" ou "guild:<Guilda-Reino>:<aba>"), label = nome da aba, created = hora, done = hora ou
-- nil }. Só personagens do próprio jogador; nenhum nome de outro jogador. Até A.MAX_TASKS.
A.MAX_TASKS=200
function A.CleanTasks(list)
    local out={}
    if type(list)~="table" then return out end
    for _,task in ipairs(list) do
        if #out>=A.MAX_TASKS then break end
        if type(task)=="table" and text(task.owner,96) and text(task.item,160) and count(task.count) and task.count>0
            and text(task.key,96) and count(task.created) and (task.done==nil or count(task.done)) then
            out[#out+1]={owner=task.owner,item=task.item,count=task.count,key=task.key,label=text(task.label,64),created=task.created,done=task.done}
        end
    end
    return out
end

-- Transporte para a guilda (0.34.0): pilhas separadas nas bolsas "a caminho da guilda", por personagem do jogador.
-- carry[GUID]: bag (0 a 5), slot, item, count total, amount transportada, key (aba de destino) e since.
-- Sem amount, a pilha inteira está marcada (marcas das versões anteriores).
-- Só a marca: se a pilha sair das bolsas por outro caminho (vendida, usada, movida), a marca some sem erro.
A.MAX_CARRY=120
function A.CleanCarry(list)
    local out,seen={},{}
    if type(list)~="table" then return out end
    for _,c in ipairs(list) do
        if #out>=A.MAX_CARRY then break end
        if type(c)=="table" and count(c.bag) and c.bag<=5 and count(c.slot) and c.slot>=1 and text(c.item,160) and count(c.count) and c.count>0
            and (c.amount==nil or count(c.amount) and c.amount>0 and c.amount<=c.count)
            and (c.key==nil or text(c.key,96)) and (c.since==nil or count(c.since)) then
            local k=c.bag..":"..c.slot
            if not seen[k] then seen[k]=true; out[#out+1]={bag=c.bag,slot=c.slot,item=c.item,count=c.count,amount=c.amount,key=c.key,since=c.since} end
        end
    end
    return out
end

-- saved: o valor gravado (ou nil). Devolve handle, raiz, código. Raiz de esquema mais novo: só leitura (code
-- "schema_newer"); raiz com outro formato é trocada por uma nova (code "repaired").
-- Limite do texto de missões das histórias concluídas por personagem (cerca de 20 mil missões).
A.MAX_STORY_DONE=65536
function A.Open(saved)
    local root,code=saved,nil
    if type(root)~="table" then root={}; if saved~=nil then code="repaired" end end
    local version=root.schemaVersion
    local readOnly=false
    if version==nil then root.schemaVersion=A.SCHEMA
    elseif type(version)~="number" then root.schemaVersion=A.SCHEMA; code="repaired"
    elseif version>A.SCHEMA then readOnly=true; code="schema_newer" end
    if not readOnly then
        -- Migração aditiva: só o que falta é criado; personagem, lugar ou guilda inválidos saem um a um.
        if type(root.chars)~="table" then root.chars={} end
        for guid,char in pairs(root.chars) do
            if type(guid)~="string" or type(char)~="table" then root.chars[guid]=nil
            else
                char.places=type(char.places)=="table" and char.places or {}
                -- 0.56.4 (aditivo): itens novos já vistos; texto inválido ou grande demais sai.
                if char.newSeen~=nil and (type(char.newSeen)~="string" or char.newSeen=="" or #char.newSeen>A.MAX_NEW_SEEN) then char.newSeen=nil end
                -- 0.59.0 (aditivo): missões das histórias concluídas (Integration/QuestStories.lua). "" vale (personagem
                -- registrado sem nenhuma); outro tipo ou texto grande demais sai e o personagem volta a "sem registro".
                if char.storyDone~=nil and (type(char.storyDone)~="string" or #char.storyDone>A.MAX_STORY_DONE) then char.storyDone=nil end
                for name,place in pairs(char.places) do
                    if A.CHAR_PLACES[name] then char.places[name]=validPlace(place) else char.places[name]=nil end
                end
            end
        end
        root.warband=root.warband~=nil and validPlace(root.warband) or nil
        -- 0.28.0 (aditivo): tarefas da organização dos bancos para outros personagens. Inválidas saem uma a uma.
        if root.tasks~=nil then root.tasks=A.CleanTasks(root.tasks) end
        -- 0.34.0 (aditivo): marcas "a caminho da guilda" por personagem. Inválidas saem.
        if root.carry~=nil then
            if type(root.carry)~="table" then root.carry=nil
            else for guid,list in pairs(root.carry) do
                if type(guid)~="string" then root.carry[guid]=nil else root.carry[guid]=A.CleanCarry(list); if #root.carry[guid]==0 then root.carry[guid]=nil end end
            end end
        end
        if type(root.guilds)~="table" then root.guilds={} end
        for key,guild in pairs(root.guilds) do
            if type(key)~="string" or type(guild)~="table" then root.guilds[key]=nil
            else guild.place=validPlace(guild.place) end
        end
    end
    local h={}
    local function writable() return not readOnly end
    function h.ReadOnly() return readOnly end
    function h.Root() return root end
    -- info = { name, realm, class, level, faction, guild }
    function h.SetCharacter(guid,info,at)
        if not writable() or type(guid)~="string" or guid=="" or type(info)~="table" then return false end
        local char=root.chars[guid]
        if not char then
            local n=0; for _ in pairs(root.chars) do n=n+1 end
            if n>=A.MAX_CHARS then return false,"char_limit" end
            char={places={}}; root.chars[guid]=char
        end
        char.name=text(info.name) or char.name; char.realm=text(info.realm) or char.realm
        char.class=text(info.class,16) or char.class; char.faction=text(info.faction,16) or char.faction
        char.level=count(info.level) and info.level or char.level
        char.guild=text(info.guild,96)
        char.updated=count(at) and at or char.updated
        return true
    end
    local function placeOf(owner,name,create)
        if name=="warband" then
            if create and not root.warband then root.warband={tabs={},seen={}} end
            return root.warband
        end
        if name=="guild" then
            local guild=root.guilds[owner]
            if not guild then return nil end
            if create and not guild.place then guild.place={tabs={},seen={}} end
            return guild.place
        end
        local char=root.chars[owner]
        if not char or not A.CHAR_PLACES[name] then return nil end
        if create and not char.places[name] then char.places[name]={tabs={},seen={}} end
        return char.places[name]
    end
    -- Foto de uma aba: entries como em Encode. Devolve true se mudou algo.
    function h.SetTab(owner,name,tab,entries,at)
        if not writable() or type(tab)~="number" or tab<1 or tab>A.MAX_TABS or tab~=math.floor(tab) then return false end
        local place=placeOf(owner,name,true)
        if not place then return false end
        local value=A.Encode(entries)
        local changed=place.tabs[tab]~=value
        place.tabs[tab]=value
        if count(at) then place.seen[tab]=at; place.t=math.max(place.t or 0,at) end
        return changed
    end
    -- Abas que deixaram de existir (banco com menos abas compradas, aba da guilda sem acesso): saem da foto.
    function h.KeepTabs(owner,name,keep)
        if not writable() then return end
        local place=placeOf(owner,name,false)
        if not place then return end
        local changed=false
        for tab in pairs(place.tabs) do if not keep[tab] then place.tabs[tab]=nil; place.seen[tab]=nil; changed=true end end
        return changed
    end
    function h.SetGuild(key,info)
        if not writable() or type(key)~="string" or key=="" or type(info)~="table" then return false end
        if not root.guilds[key] then
            local n=0; for _ in pairs(root.guilds) do n=n+1 end
            if n>=A.MAX_GUILDS then return false,"guild_limit" end
            root.guilds[key]={}
        end
        root.guilds[key].name=text(info.name,96); root.guilds[key].realm=text(info.realm)
        return true
    end
    -- "Esquecer este personagem": sai tudo dele (a guilda e o Bando de Guerra são da conta e ficam).
    function h.Forget(guid)
        if not writable() or not root.chars[guid] then return false end
        root.chars[guid]=nil
        return true
    end
    function h.ForgetGuild(key)
        if not writable() or not root.guilds[key] then return false end
        root.guilds[key]=nil
        return true
    end
    -- Tarefas da organização (0.28.0): lista copiada; SetTasks troca a lista inteira (limpa e limitada).
    function h.Tasks() return copy(root.tasks or {}) end
    function h.SetTasks(list)
        if not writable() then return false end
        root.tasks=A.CleanTasks(list)
        return true
    end
    -- Transporte para a guilda (0.34.0): marcas do personagem; SetCarry troca a lista inteira (vazia apaga).
    function h.Carry(guid) return copy(root.carry and root.carry[guid] or {}) end
    function h.SetCarry(guid,list)
        if not writable() or type(guid)~="string" then return false end
        local clean=A.CleanCarry(list)
        if #clean==0 then if root.carry then root.carry[guid]=nil end; return true end
        root.carry=root.carry or {}
        root.carry[guid]=clean
        return true
    end
    function h.Character(guid) return copy(root.chars[guid]) end
    -- 0.56.4: itens novos já vistos do personagem (texto de NewItemsSeen.Encode). Ler devolve "" sem registro.
    function h.NewSeen(guid)
        local char=type(guid)=="string" and root.chars[guid]
        return char and char.newSeen or ""
    end
    -- Grava o texto; "" apaga. false: só leitura, personagem sem registro ou texto inválido.
    function h.SetNewSeen(guid,value)
        local char=writable() and type(guid)=="string" and root.chars[guid]
        if not char or type(value)~="string" or #value>A.MAX_NEW_SEEN then return false end
        char.newSeen=value~="" and value or nil
        return true
    end
    -- Tamanho de todos os conjuntos de vistos da conta (bytes do texto), para o leitor do autoteste.
    function h.NewSeenBytes()
        local bytes=0
        for _,char in pairs(root.chars) do if type(char.newSeen)=="string" then bytes=bytes+#char.newSeen end end
        return bytes
    end
    -- A profissão guarda só perícias e listas de IDs; o esquema de cada receita pertence à conta.
    function h.ProfessionData(overview)
        local snapshot={characters={},cache=not overview and copy(root.professionRecipes or {}) or nil}
        for _,c in ipairs(h.Characters()) do
            local char=root.chars[c.guid]
            c.groups=addon.Professions.CleanGroups(char.professions)
            c.professionRead=char.professionRead==true
            c.professionAt=addon.Professions.ID(char.professionAt)
            c.tracked=type(char.professionTracked)=="string" and char.professionTracked or nil
            snapshot.characters[#snapshot.characters+1]=c
        end
        return snapshot
    end
    function h.SetProfessionMetadata(guid,metadata,complete,at)
        local char=writable() and root.chars[guid]
        if not char then return false end
        local P=addon.Professions
        local groups=P.CleanGroups(char.professions)
        local current=P.CleanGroups(metadata)
        for id,g in pairs(groups) do
            if current[g.base] then
                if current[id] then current[id].recipes=g.recipes else current[id]=g end
            end
        end
        local present,changed=false,false
        for id,g in pairs(current) do
            present=true
            local old=groups[id]
            if not old or old.rank~=g.rank or old.max~=g.max or old.kind~=g.kind or old.icon~=g.icon or old.recipes~=g.recipes then changed=true end
        end
        for id in pairs(groups) do if not current[id] then changed=true end end
        char.professions=present and current or nil
        if complete then
            at=P.ID(at) or char.professionAt
            changed=changed or char.professionRead~=true or char.professionAt~=at
            char.professionRead,char.professionAt=true,at
        end
        return true,changed
    end
    function h.RecordProfession(guid,base,groups,cache)
        local char=writable() and root.chars[guid]
        if not char then return false end
        local P=addon.Professions
        local current=P.CleanGroups(char.professions)
        if not current[base] then return false end
        for id,g in pairs(P.CleanGroups(groups)) do
            if g.base==base then current[id]=g end
        end
        local listBytes,referenced=0,{}
        for otherGuid,other in pairs(root.chars) do
            local list=otherGuid==guid and current or other.professions
            for _,g in pairs(type(list)=="table" and list or {}) do
                if type(g)=="table" and type(g.recipes)=="string" then
                    listBytes=listBytes+#g.recipes
                    for id in pairs(P.DecodeIDs(g.recipes)) do referenced[id]=true end
                end
            end
        end
        if listBytes>P.MAX_ACCOUNT_LIST_BYTES then return false,0,true end
        local retained={}
        for id,encoded in pairs(type(root.professionRecipes)=="table" and root.professionRecipes or {}) do
            if referenced[id] then retained[id]=encoded end
        end
        local merged,bytes,capped=P.MergeCache(retained,cache)
        char.professions=current
        root.professionRecipes=merged
        return true,bytes,capped
    end
    function h.SetProfessionTracked(guid,encoded)
        local char=writable() and root.chars[guid]
        if not char or type(encoded)~="string" then return false end
        encoded=addon.Professions.EncodeIDs(addon.Professions.DecodeIDs(encoded))
        if not encoded then return false end
        local value=encoded~="" and encoded or nil
        if char.professionTracked==value then return false end
        char.professionTracked=value
        return true
    end
    function h.Mounts(guid)
        local char=writable() and root.chars[guid]
        if not char then return end
        if type(char.mounts)~="table" then char.mounts={} end
        return char.mounts
    end
    function h.SetEconomy(guid,snapshot,at,seen)
        if not writable() or not root.chars[guid] or type(snapshot)~="table" or not count(at) then return false end
        local char=root.chars[guid]
        char.economy=type(char.economy)=="table" and char.economy or {}
        return addon.Economy.Update(char.economy,snapshot,at,seen)
    end
    function h.Economy(guid)
        local char=type(root.chars)=="table" and root.chars[guid]
        return char and type(char.economy)=="table" and copy(char.economy) or {}
    end
    function h.WarbandGold() return root.warbandGold end
    function h.GoldSummary()
        local total, registered, known = 0, 0, 0
        for _, char in pairs(root.chars) do
            registered=registered+1
            local gold=type(char.economy)=="table" and char.economy.gold
            if type(gold)=="number" and gold>=0 and gold<2^53 and gold==math.floor(gold) then
                total,known=total+gold,known+1
            end
        end
        local bank=root.warbandGold
        return (known>0 or bank~=nil) and total+(bank or 0) or nil,registered,known==registered and bank~=nil
    end
    function h.SetWarbandGold(gold)
        if not writable() or type(gold)~="number" or gold<0 or gold>=2^53 or gold~=math.floor(gold)
            or root.warbandGold==gold then return false end
        root.warbandGold=gold
        return true
    end
    -- Lista dos personagens (nome mais recente pelo GUID), na ordem do nome.
    function h.Characters()
        local list={}
        for guid,char in pairs(root.chars) do
            list[#list+1]={guid=guid,name=char.name or "?",realm=char.realm,class=char.class,level=char.level,faction=char.faction,
                guild=char.guild,updated=char.updated}
        end
        table.sort(list,function(a,b) if a.name~=b.name then return a.name<b.name end; return a.guid<b.guid end)
        return list
    end
    function h.Guilds()
        local list={}
        for key,guild in pairs(root.guilds) do list[#list+1]={key=key,name=guild.name or key,realm=guild.realm,t=guild.place and guild.place.t} end
        table.sort(list,function(a,b) return a.key<b.key end)
        return list
    end
    function h.Seen(owner,name,tab)
        local place=placeOf(owner,name,false)
        if not place then return nil end
        if tab then return place.seen[tab] end
        return place.t
    end
    -- Todas as posses: callback(holder) com holder = { owner, kind ("char"|"warband"|"guild"), place, tab, item, count,
    -- bound, untilEquip, seen }. Ordem estável: personagens pelo GUID, depois o Bando de Guerra, depois as guildas.
    function h.Each(callback,yield)
        local function walk(owner,kind,name,place)
            if not place then return end
            local tabs={}
            for tab in pairs(place.tabs) do tabs[#tabs+1]=tab end
            table.sort(tabs)
            for _,tab in ipairs(tabs) do
                if yield then yield() end
                for _,entry in ipairs(A.Decode(place.tabs[tab],yield)) do
                    if yield then yield() end
                    callback({owner=owner,kind=kind,place=name,tab=tab,item=entry.item,count=entry.count,bound=entry.bound,
                        untilEquip=entry.untilEquip,seen=place.seen[tab] or place.t})
                end
            end
        end
        local guids={}
        for guid in pairs(root.chars) do guids[#guids+1]=guid end
        table.sort(guids)
        for _,guid in ipairs(guids) do
            local char=root.chars[guid]
            if char then
                for _,name in ipairs({"bags","bank","equip"}) do walk(guid,"char",name,char.places[name]) end
            end
        end
        walk("warband","warband","warband",root.warband)
        local keys={}
        for key in pairs(root.guilds) do keys[#keys+1]=key end
        table.sort(keys)
        for _,key in ipairs(keys) do walk(key,"guild","guild",root.guilds[key].place) end
    end
    return h,root,code
end
