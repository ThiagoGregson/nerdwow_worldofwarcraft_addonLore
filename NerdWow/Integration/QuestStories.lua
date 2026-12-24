local _,addon=...
-- Histórias e Conta da janela Missões (0.59.0; Dev/Missões.md, "Histórias e Conta").
--
-- Fontes:
--   * histórias = conquistas de missão da camada de conquistas (addon.Achievements.stories): critérios do tipo 27 (uma
--     missão por capítulo) e metaconquistas cujas conquistas são histórias (critérios do tipo 8);
--   * progresso da conta = critérios da conquista (A.StoryProgress);
--   * progresso de cada personagem = missões concluídas, gravadas ao entrar (storyDone, só as missões das histórias),
--     e missões no registro (questLog, gravado pelo Registro).
-- Correntes lendárias ficam de fora: o jogo não publica quais correntes são lendárias (Dev/Missões.md).
--
-- O modelo (Model, StoryRows, Detail, AccountRows) é Lua puro sobre uma entrada simples; só Initialize e Record tocam
-- o jogo. Personagem sem storyDone (não entrou depois desta versão) aparece como "sem registro", nunca "não iniciada".
local H,S={},addon.ItemSearch
addon.QuestStories=H
local db={}
H.MAX_LOG=35
H.STATUS={"Todas","Em andamento","Concluídas"}
H.ACCOUNT_STATUS={"Todas","Pendentes na conta","Em algum registro"}
H.UNREGISTERED="sem registro"
H.NOT_STARTED="não iniciada"

-- IDs de missão em ordem crescente, diferença com o anterior em grupos de cinco bits (mesmo alfabeto do Registro).
local alphabet="0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-"
local digits={}
for i=1,64 do digits[alphabet:byte(i)]=i-1 end
function H.EncodeIDs(set)
    local ids={}
    for id,on in pairs(set or {}) do
        if on and type(id)=="number" and id>0 and id<2^31 and id==math.floor(id) then ids[#ids+1]=id end
    end
    table.sort(ids)
    local out,last={},0
    for _,id in ipairs(ids) do
        local n=id-last
        last=id
        repeat
            local i=n%32+1+(n>=32 and 32 or 0)
            out[#out+1]=alphabet:sub(i,i)
            n=math.floor(n/32)
        until n==0
    end
    return table.concat(out)
end
-- Texto inválido: nil e o motivo (quem chama registra; nada vira conjunto vazio em silêncio).
function H.DecodeIDs(text)
    if type(text)~="string" then return nil,"story_type" end
    local set,p,last={},1,0
    while p<=#text do
        local n,m=0,1
        for _=1,7 do
            local d=digits[text:byte(p)]
            if not d then return nil,"story_digit" end
            p=p+1
            n=n+d%32*m
            if d<32 then m=nil; break end
            m=m*32
        end
        if m then return nil,"story_range" end
        if n==0 then return nil,"story_order" end
        last=last+n
        set[last]=true
    end
    return set
end
function H.Size(root)
    local n=0
    for _,char in pairs(root.chars or {}) do
        if type(char.storyDone)=="string" then n=n+#('["storyDone"] = "'..char.storyDone..'",\r\n') end
    end
    return n
end
function H.Bytes() return db.Root and not db.ReadOnly() and H.Size(db.Root()) or 0 end

local function fold(value) return S.Fold(value or "") end
local function slug(value) return fold(value):gsub("%s+","-") end

-- Entrada do modelo:
--   stories = { { key, id, name, icon, points, description, reward, category, account, complete,
--                 chapters = { { name, quest = id | sub = id da conquista, done = critério concluído na conta } } } }
--   chars   = { { name, class, color, icon, registered, done = { [missão] = true }, log = { [missão] = fração }, logCount } }
--   title(id) -> nome da missão ou nil (ainda carregando)
function H.Model(input)
    local model={stories=input.stories or {},chars=input.chars or {},title=input.title or function() end,byKey={},byID={}}
    for _,story in ipairs(model.stories) do model.byKey[story.key]=story; model.byID[story.id]=story end
    return model
end

-- Estado de uma missão num personagem: "done", "log" (com a fração), "unknown" (sem registro) ou "none".
function H.Cell(char,quest)
    if char.done and char.done[quest] then return "done",1 end
    local f=char.log and char.log[quest]
    if f then return "log",f end
    if not char.registered then return "unknown" end
    return "none"
end
-- Missão concluída na conta: critério da conquista ou algum personagem com a missão concluída.
function H.QuestDone(model,chapter)
    if chapter.done then return true end
    for _,c in ipairs(model.chars) do if c.done and c.done[chapter.quest] then return true end end
    return false
end
local function names(list)
    local out={}
    for i,c in ipairs(list) do out[i]=c.name end
    return table.concat(out,", ")
end

-- Resumo de uma história: capítulos concluídos (critério na conta ou, na meta, a conquista concluída), total e fração.
function H.Summary(model,story,depth)
    local have,total=0,0
    for _,chapter in ipairs(story.chapters) do
        total=total+1
        local done=chapter.done
        if not done and chapter.quest then done=H.QuestDone(model,chapter) end
        if not done and chapter.sub and (depth or 0)<3 then
            local sub=model.byID[chapter.sub]
            done=sub~=nil and H.Summary(model,sub,(depth or 0)+1).complete
        end
        if done then have=have+1 end
    end
    local complete=story.complete==true or total>0 and have==total
    return {have=have,total=total,fraction=complete and 1 or have/math.max(1,total),complete=complete,
        unit=story.meta and "conquistas" or "capítulos"}
end

-- Um capítulo da linha do tempo: estado, fração, texto e para onde Abrir leva (personagem com a missão no registro).
function H.Chapter(model,chapter)
    if chapter.sub then
        local sub=model.byID[chapter.sub]
        if not sub then return {state=chapter.done and "done" or "none",fraction=chapter.done and 1 or 0,sub=chapter.done and "Concluída" or ""} end
        local r=H.Summary(model,sub)
        return {state=r.complete and "done" or r.have>0 and "log" or "none",fraction=r.fraction,
            sub=r.have.." / "..r.total.." "..r.unit,story=sub.key}
    end
    local quest=chapter.quest
    if not quest then
        return {state=chapter.done and "done" or "none",fraction=chapter.done and 1 or 0,
            sub="Capítulo sem missão ligada"..(chapter.done and " · concluído na conta" or "")}
    end
    local done,log,unknown,best,bestF={},{},{},nil,-1
    for _,c in ipairs(model.chars) do
        local state,f=H.Cell(c,quest)
        if state=="done" then done[#done+1]=c
        elseif state=="log" then
            log[#log+1]=c
            if f>bestF then best,bestF=c,f end
        elseif state=="unknown" then unknown[#unknown+1]=c end
    end
    local title=model.title(quest)
    local head=title and ("“"..title.."” · ") or ""
    if #done>0 then return {state="done",fraction=1,sub=head.."Concluída por "..names(done)} end
    if chapter.done then return {state="done",fraction=1,sub=head.."Concluída na conta"} end
    if #log>0 then
        local pct=math.floor(bestF*100)
        return {state="log",fraction=bestF,sub=head..(bestF>=1 and "Pronta para entregar: " or "No registro de ")..names(log).." · "..pct.."%",
            open={name=best.name,quest=quest}}
    end
    if #unknown>0 then return {state="none",fraction=0,sub=head.."Ninguém começou · "..H.UNREGISTERED..": "..names(unknown)} end
    return {state="none",fraction=0,sub=head.."Ninguém começou"}
end

-- Busca: palavras sem acento (S.Parse), -palavra exclui; na aba Conta também zona: e tipo:.
local function parse(query)
    local words,zone,kind={}
    for token in fold(query):gmatch("%S+") do
        local key,value=token:match("^(%a+):(.+)")
        if key=="zona" or key=="z" then zone=value
        elseif key=="tipo" or key=="t" then kind=value
        elseif not token:match("^%a+:$") then words[#words+1]=token end
    end
    local tree,err=S.Parse(table.concat(words," "))
    return function(hay,area,type)
        if err then return false end
        if zone and not slug(area or ""):find(zone,1,true) then return false end
        if kind and not slug(type or ""):find(kind,1,true) then return false end
        return #words==0 or S.Match(tree,{name=hay})
    end,err
end
H.Parse=parse

-- Lista da aba Histórias: as histórias que passam na busca, contadas por situação, e as da situação escolhida.
function H.StoryRows(model,query,status)
    local match,err=parse(query)
    local rows,counts={}, {0,0,0}
    for _,story in ipairs(model.stories) do
        local parts={story.name,story.description or "",story.category or ""}
        for _,chapter in ipairs(story.chapters) do
            parts[#parts+1]=chapter.name or ""
            local title=chapter.quest and model.title(chapter.quest)
            if title then parts[#parts+1]=title end
        end
        if match(table.concat(parts," "),story.category,"historia") then
            local summary=H.Summary(model,story)
            counts[1]=counts[1]+1
            counts[summary.complete and 3 or 2]=counts[(summary.complete and 3 or 2)]+1
            if status==1 or status==2 and not summary.complete or status==3 and summary.complete then
                rows[#rows+1]={key=story.key,story=story,summary=summary,name=story.name,title=story.name}
            end
        end
    end
    return rows,counts,err
end

-- Tabela da aba Conta: um cabeçalho por história ("N / M concluídas na conta") e uma linha por capítulo com missão.
-- Metaconquistas ficam fora (os capítulos delas são histórias).
function H.AccountRows(model,query,status)
    local match,err=parse(query)
    local rows,counts,total={}, {0,0,0},0
    for _,story in ipairs(model.stories) do
        if not story.meta then
            local lines,done,all={},0,0
            for _,chapter in ipairs(story.chapters) do
                if chapter.quest then
                    all=all+1
                    local finished=H.QuestDone(model,chapter)
                    if finished then done=done+1 end
                    local inLog=false
                    for _,c in ipairs(model.chars) do if c.log and c.log[chapter.quest] then inLog=true; break end end
                    local title=model.title(chapter.quest)
                    local hay=table.concat({title or "",chapter.name or "",story.name,story.category or ""}," ")
                    if match(hay,story.category,"historia") then
                        counts[1]=counts[1]+1
                        if not finished then counts[2]=counts[2]+1 end
                        if inLog then counts[3]=counts[3]+1 end
                        if status==1 or status==2 and not finished or status==3 and inLog then
                            lines[#lines+1]={kind="quest",quest=chapter.quest,title=title,chapter=chapter.name,story=story,done=finished}
                        end
                    end
                end
            end
            if #lines>0 then
                rows[#rows+1]={kind="section",story=story,have=done,total=all}
                for _,line in ipairs(lines) do rows[#rows+1]=line end
                total=total+#lines
            end
        end
    end
    return rows,counts,total,err
end

-- Entrada do modelo a partir dos dados gravados: histórias da camada de conquistas, personagens da conta e o
-- Registro de cada um (rows: as missões do Registro, com name e objectives, como Q.List as monta).
function H.FromAccount(stories,characters,logs,progress,title)
    local out={stories={},chars={},title=title}
    for _,m in ipairs(stories or {}) do
        local row=progress(m)
        local story={key="a"..m.achievement,id=m.achievement,name=m.name,icon=m.icon,points=m.points,
            description=m.description,reward=m.reward~="" and m.reward or nil,category=m.category,account=m.account,
            meta=m.storyMeta==true,complete=row and row.done==true or m.owned==true,chapters={}}
        -- Todos os critérios são capítulos; o que não aponta missão nem conquista (capítulo da facção) conta só na conta.
        for i=1,#(m.criteria or {}) do
            local chapter=m.chapters and m.chapters[i] or {}
            local v=row and row.values and row.values[i]
            local criterion=m.criteria[i]
            story.chapters[#story.chapters+1]={name=criterion and criterion.name or ("Capítulo "..i),quest=chapter.quest,
                sub=chapter.sub,done=story.complete or v==1 or (v~=nil and criterion~=nil and v-1>=criterion.need)}
        end
        if #story.chapters>0 then out.stories[#out.stories+1]=story end
    end
    for _,c in ipairs(characters or {}) do
        local entry=logs[c.guid] or {}
        out.chars[#out.chars+1]={name=c.name,guid=c.guid,realm=c.realm,class=c.class,registered=c.done~=nil,done=c.done or {},
            log=entry.log or {},logCount=entry.count or 0}
    end
    return out
end

-- Nome da classe para a dica da coluna (0.59.1): o do jogo (LOCALIZED_CLASS_NAMES_MALE, no idioma do cliente) e, sem
-- ele, o nome em português; classe desconhecida aparece como "Classe desconhecida", nunca o código cru.
local CLASS_PT={WARRIOR="Guerreiro",PALADIN="Paladino",HUNTER="Caçador",ROGUE="Ladino",PRIEST="Sacerdote",
    DEATHKNIGHT="Cavaleiro da Morte",SHAMAN="Xamã",MAGE="Mago",WARLOCK="Bruxo",MONK="Monge",DRUID="Druida",
    DEMONHUNTER="Caçador de Demônios",EVOKER="Conjurante"}
function H.ClassName(class)
    local names=rawget(_G,"LOCALIZED_CLASS_NAMES_MALE")
    local name=type(names)=="table" and class and names[class] or class and CLASS_PT[class]
    return type(name)=="string" and name~="" and name or "Classe desconhecida"
end

-- Fração de uma missão do Registro (a mesma da lista do Registro).
function H.LogFraction(v)
    if v.ready or v.complete then return 1 end
    local f=0
    for _,o in ipairs(v.objectives or {}) do f=f+(o.done and 1 or math.min(1,(o.have or 0)/math.max(1,o.total or 1))) end
    return f/math.max(1,#(v.objectives or {}))
end

-- Gravação: missões das histórias concluídas pelo personagem conectado (IsQuestFlaggedCompleted, só as acompanhadas),
-- em fatias de 2 ms, fora de combate. Missão entregue na sessão (QUEST_TURNED_IN) entra sem nova varredura.
local state={}
function H.Record(guid,quests,completed,pause)
    local char=db.Root and not db.ReadOnly() and db.Root().chars[guid]
    if not char then return false end
    local set={}
    for id in pairs(quests) do
        if completed(id)==true then set[id]=true end
        if pause then pause() end
    end
    local value=H.EncodeIDs(set)
    if char.storyDone~=value then char.storyDone=value end
    state.guid,state.done=guid,set
    return true
end
-- Conjunto de missões concluídas de um personagem; nil = sem registro. O texto decodificado fica guardado por personagem.
local memo={}
function H.Done(guid,text)
    if state.guid==guid and state.done then return state.done end
    if text==nil then return nil end
    local known=memo[guid]
    if known and known.text==text then return known.set end
    local set,why=H.DecodeIDs(text)
    if not set then
        addon.DiagnosticAPI.Record("interface","story_decode_failed",{message=why},{stage="qlog"})
        return nil
    end
    memo[guid]={text=text,set=set}
    return set
end

-- Entrada do modelo com os dados gravados da conta (personagens, Registro e missões concluídas de cada um).
function H.Input()
    local Q,A=addon.QuestRegister,addon.Achievements
    local title=function(id) return Q.Title(id) end
    if not db.Root or db.ReadOnly() then return {stories={},chars={},title=title} end
    local chars,logs={},{}
    for _,c in ipairs(db.Characters()) do
        local char=db.Root().chars[c.guid]
        local log,count={},0
        for _,v in ipairs(Q.Decode(char and char.questLog)) do log[v.id]=H.LogFraction(v); count=count+1 end
        logs[c.guid]={log=log,count=count}
        chars[#chars+1]={guid=c.guid,name=c.name,realm=c.realm,class=c.class,done=H.Done(c.guid,char and char.storyDone)}
    end
    return H.FromAccount(A.stories,chars,logs,A.StoryProgress,title)
end

function H.Initialize(inventory)
    db=inventory
    local L,A=rawget(_G,"C_QuestLog"),addon.Achievements
    if db.ReadOnly() or not L or not L.IsQuestFlaggedCompleted or not rawget(_G,"C_Timer") or not A or not A.Subscribe then return end
    local running,dirty,known=false,false,0
    local function notify() if addon.QuestWindow and addon.QuestWindow.Reload then addon.QuestWindow.Reload() end end
    local function scan()
        if running then dirty=true; return end
        local me=addon.AccountInventoryAPI.Me()
        if not me or not db.Root().chars[me.guid] or not A.questLinks then return end
        running=true
        local start
        local job=coroutine.create(function()
            H.Record(me.guid,A.questLinks,function(id) return L.IsQuestFlaggedCompleted(id) end,function()
                if debugprofilestop()-start>=2 then coroutine.yield() end
            end)
        end)
        local function step()
            if InCombatLockdown() then addon.Performance.Timer("QuestStories.After",C_Timer.After,.5,step); return end
            start=debugprofilestop()
            local ok,fault=coroutine.resume(job)
            if ok and coroutine.status(job)~="dead" then addon.Performance.Timer("QuestStories.After2",C_Timer.After,0,step); return end
            running=false
            if not ok then addon.DiagnosticAPI.Record("interface","story_read_failed",{message=tostring(fault)},{stage="qlog"})
            else notify() end
            if dirty then dirty=false; scan() end
        end
        step()
    end
    -- Uma varredura por sessão e quando a lista de missões das histórias muda (patch novo ou conquista nova).
    A.Subscribe(function()
        local count=0
        for _ in pairs(A.questLinks or {}) do count=count+1 end
        if count~=known then known=count; scan() end
    end)
    local frame=CreateFrame("Frame")
    frame:RegisterEvent("QUEST_TURNED_IN")
    frame:SetScript("OnEvent",addon.Performance.Wrap("QuestStories.OnEvent",function(_,_,id)
        local me=addon.AccountInventoryAPI.Me()
        if not me or type(id)~="number" or not (A.questLinks and A.questLinks[id]) or state.guid~=me.guid then return end
        state.done[id]=true
        local char=db.Root().chars[me.guid]
        if char then char.storyDone=H.EncodeIDs(state.done) end
        notify()
    end))
end
