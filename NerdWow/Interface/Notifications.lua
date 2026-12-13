local _,addon=...
-- Notificações abaixo do minimapa (Roadmap 3.14, Dev/Notificações.md). Lua puro: catálogo dos tipos, fila da pilha
-- (junção ×N, limite visível com "+N", espera do combate e resumo), histórico da sessão (até 50, só na memória) e os
-- textos montados a partir das GlobalStrings do cliente. Não conhece frames nem eventos.
-- Privacidade: nada daqui é gravado. Nome de outro jogador e texto de chat aparecem no cartão e no histórico da sessão,
-- que somem no /reload ou ao sair; nunca vão para SavedVariables, diário, autoteste ou relatório do sentinela.
local N={HISTORY=50,MERGE=15,TYPEWRITER=.026,MIN_DURATION=3}
addon.Notifications=N

-- Tipos do mockup (NTF_TY e .ntf-c.t-* de nerdwow.js/nerdwow.css): rótulo, opção que liga o tipo, filtro do histórico,
-- cor, ícone do jogo e se é importante (dobro do tempo e aparece em combate).
N.TYPES={
    talk={label="Conversa",option="ntfTalk",filter="conv",color="8fd8ff",icon="Interface\\Icons\\INV_Misc_Note_06",face=true},
    whisper={label="Sussurro",option="ntfWhisper",filter="conv",color="ff8ae6",icon="Interface\\Icons\\UI_Chat",important=true},
    quest={label="Missão aceita",option="ntfQuest",filter="quest",color="ffd34d",icon="Interface\\Icons\\INV_Scroll_03"},
    done={label="Missão concluída",option="ntfQuest",filter="quest",color="7ef0a6",icon="Interface\\Icons\\Achievement_Quests_Completed_01"},
    explore={label="Local descoberto",option="ntfExplore",filter="world",color="ffb48a",icon="Interface\\Icons\\INV_Misc_Map_01"},
    loot={label="Item",option="ntfLoot",filter="loot",color="3d9bff",icon="Interface\\Icons\\INV_Misc_Bag_10"},
    ach={label="Conquista obtida",option="ntfLoot",filter="loot",color="ffcf40",icon="Interface\\Icons\\Achievement_Quests_Completed_01"},
    invite={label="Convite",option="ntfGroup",filter="world",color="7fb2ff",icon="Interface\\Icons\\INV_Misc_GroupNeedMore",important=true},
    order={label="Pedido de criação",option="ntfProf",filter="prof",color="c79bff",icon="Interface\\Icons\\INV_Misc_Note_06",important=true},
    level={label="Nível",option="ntfLevel",filter="world",color="ff9b4e",icon="Interface\\Icons\\Achievement_Level_80"},
    rep={label="Reputação",option="ntfLevel",filter="world",color="5cc8ff",icon="Interface\\Icons\\Achievement_Reputation_01"},
    system={label="Sistema",filter="world",color="c9c2dc",icon="Interface\\Icons\\INV_Misc_Bell_01"},
}
N.ORDER={"talk","whisper","quest","done","explore","loot","ach","invite","order","level","rep","system"}
N.FILTERS={{"all","Tudo"},{"conv","Conversas"},{"quest","Missões"},{"loot","Itens"},{"prof","Profissões"},{"world","Mundo"}}
-- Tipos que vêm de fontes reais do jogo (o sentinela observa o primeiro de cada um por versão).
N.REAL={"talk","whisper","quest","done","explore","loot","ach","invite","order","level","rep"}

-- Valores secretos (12.x): issecretvalue diz se o valor pode ser lido. Secreto ou de outro tipo vira nil: quem chama
-- mostra o que é legível ou um texto genérico, sem erro e sem inventar dado.
-- O núcleo não lê globais: a integração entrega issecretvalue por N.SetSecret.
local secretCheck
function N.SetSecret(fn) secretCheck=type(fn)=="function" and fn or nil end
local function secret(value) return secretCheck~=nil and secretCheck(value)==true end
N.IsSecret=secret
function N.Readable(value)
    if secret(value) then return nil end
    if type(value)=="string" and value~="" then return value end
    if type(value)=="number" and value==value then return value end
    return nil
end
-- Texto sem códigos de cor, ícones e links (para o histórico e para comparar).
function N.Plain(text)
    if type(text)~="string" then return "" end
    return (text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""):gsub("|T.-|t",""):gsub("|H.-|h(.-)|h","%1"))
end

-- GlobalStrings: a do cliente quando existe; senão, o texto do ptBR do jogo (só para o cliente simulado e para não
-- deixar o cartão vazio). G(name) lê a global.
N.FALLBACK={
    ERR_QUEST_ACCEPTED_S="Missão aceita: %s",
    ERR_QUEST_COMPLETE_S="%s concluída.",
    ERR_ZONE_EXPLORED="Descoberto: %s",
    ERR_ZONE_EXPLORED_XP="Descoberto: %s: %d de experiência ganhos",
    LOOT_ITEM_SELF="Você recebe o saque: %s.",
    LOOT_ITEM_SELF_MULTIPLE="Você recebe o saque: %sx%d.",
    LOOT_ITEM_PUSHED_SELF="Você recebe o item: %s.",
    LOOT_ITEM_PUSHED_SELF_MULTIPLE="Você recebe o item: %sx%d.",
    LOOT_ITEM_CREATED_SELF="Você cria: %s.",
    LOOT_ITEM_CREATED_SELF_MULTIPLE="Você cria: %sx%d.",
    ACHIEVEMENT_BROADCAST_SELF="Você obteve a conquista %s!",
    LEVEL_UP="Parabéns, você alcançou o nível %d!",
    LEVEL="Nível",
    FACTION_STANDING_CHANGED="Agora você é %s com %s.",
    RENOWN_LEVEL_LABEL="Renome %d",
    PERSONAL_CRAFTING_ORDERS_AVAIL_FMT="%d pedidos pessoais disponíveis: %s",
    CHAT_WHISPER_GET="%s sussurra:",
    INVITATION="%s convidou você para um grupo.",
    ACHIEVEMENT_POINTS="Pontos",
}
function N.String(G,name)
    local value=G and G(name)
    if type(value)=="string" and value~="" and not secret(value) then return value end
    return N.FALLBACK[name]
end
-- Formato de GlobalString (%s, %d, %1$s) em padrão Lua com as capturas na ordem do texto.
function N.Pattern(format)
    if type(format)~="string" or format=="" then return nil end
    local out={"^"}
    local i=1
    while i<=#format do
        local c=format:sub(i,i)
        if c=="%" then
            local spec=format:match("^%%(%d*%$?[%a%%])",i)
            local kind=spec and spec:sub(-1)
            if kind=="s" then out[#out+1]="(.-)" ; i=i+1+#spec
            elseif kind=="d" then out[#out+1]="(%-?%d+)" ; i=i+1+#spec
            elseif kind=="%" then out[#out+1]="%%" ; i=i+2
            else out[#out+1]="%%" ; i=i+1 end
        elseif c:match("[%^%$%(%)%.%[%]%*%+%-%?]") then out[#out+1]="%"..c; i=i+1
        else out[#out+1]=c; i=i+1 end
    end
    out[#out+1]="$"
    return table.concat(out)
end
function N.Match(format,text)
    local pattern=N.Pattern(format)
    if not pattern or type(text)~="string" then return nil end
    return text:match(pattern)
end
function N.Format(G,name,...)
    local format=N.String(G,name)
    if not format then return nil end
    local ok,value=pcall(string.format,format,...)
    return ok and value or nil
end

-- Tempo relativo do cartão (<time> do mockup) e grupos do histórico.
function N.Ago(seconds)
    local m=math.floor(math.max(0,seconds or 0)/60)
    if m<1 then return "agora" elseif m<60 then return "há "..m.." min" end
    return "há "..math.floor(m/60).." h"
end
function N.Group(seconds)
    local m=math.floor(math.max(0,seconds or 0)/60)
    if m<1 then return "Agora" elseif m<5 then return "Há poucos minutos" elseif m<60 then return "Há "..(math.floor(m/5)*5).." min" end
    return "Há "..math.floor(m/60).." h"
end
-- Tempo na tela: max(3, opção) s, o dobro nas importantes; a fala letra a letra soma o tempo de digitar.
function N.Duration(notice,seconds,typewriter)
    local base=math.max(N.MIN_DURATION,tonumber(seconds) or 6.5)*(notice.important and 2 or 1)
    if typewriter and type(notice.say)=="string" then
        local letters=0
        for _ in notice.say:gmatch("[%z\1-\127\194-\244][\128-\191]*") do letters=letters+1 end
        base=base+letters*N.TYPEWRITER/(letters>90 and 2 or 1)
    end
    return base
end

-- Fila da pilha e histórico da sessão -----------------------------------------------------------------------------
-- notice = { type, title, desc, say, icon, quality, key, count, important, actions = {{label, kind, primary}}, quiet,
--   link, who, achievement, quest }. options do Push: { now, enabled = fn(type) (opção do tipo), master, combat,
--   combatMode (só importantes em combate), quiet (modo discreto), max (limite visível) }.
-- Devolve o resultado ("show", "merge", "quiet", "wait", "off", "filtered" ou "history") e o cartão.
function N.New()
    local q={cards={},history={},wait={},over=0,unseen=0,seq=0}
    local function copy(t) local r={} for k,v in pairs(t) do r[k]=v end return r end
    function q.Push(notice,options)
        options=options or {}
        local now=options.now or 0
        local spec=N.TYPES[notice.type]
        if not spec then return "invalid" end
        q.seq=q.seq+1
        local n=copy(notice)
        n.id=q.seq; n.at=now; n.count=math.max(1,math.floor(tonumber(n.count) or 1))
        if n.important==nil then n.important=spec.important==true end
        -- Histórico: o mesmo evento em até 15 s soma no registro anterior.
        local last
        if n.key then for _,h in ipairs(q.history) do if h.key==n.key and now-h.at<N.MERGE then last=h; break end end end
        if last then last.count=last.count+n.count; last.at=now
        else
            table.insert(q.history,1,n)
            while #q.history>N.HISTORY do table.remove(q.history) end
        end
        if n.quiet then return "history" end
        if options.master==false then return "off" end
        if spec.option and options.enabled and options.enabled(n.type)==false then return "filtered" end
        if options.combat and options.combatMode and not n.important then q.wait[#q.wait+1]=n; return "wait" end
        -- Junção: o mesmo evento soma no cartão que ainda está na tela.
        if n.key then
            for _,card in ipairs(q.cards) do
                if card.key==n.key then
                    card.count=card.count+n.count; card.at=now; card.restart=true
                    if n.say then card.say=n.say end
                    if n.desc then card.desc=n.desc end
                    return "merge",card
                end
            end
        end
        if options.quiet then q.unseen=q.unseen+1; return "quiet" end
        local card=copy(n)
        table.insert(q.cards,1,card)
        local max=math.max(1,math.floor(tonumber(options.max) or 4))
        while #q.cards>max do table.remove(q.cards); q.over=q.over+1 end
        return "show",card
    end
    -- Tira um cartão: why = "time" (o tempo acabou), "close", "swipe", "act", "over" (não coube) ou "cancel".
    function q.Drop(card,why)
        for index,c in ipairs(q.cards) do
            if c==card or c.id==card then
                table.remove(q.cards,index)
                if why=="time" and c.important then q.unseen=q.unseen+1 end
                if why=="over" then q.over=q.over+1 end
                return c
            end
        end
    end
    function q.Find(id) for _,c in ipairs(q.cards) do if c.id==id then return c end end end
    function q.FindKey(key) for _,c in ipairs(q.cards) do if c.key==key then return c end end end
    -- Sino: novas importantes que expiraram sem leitura, as do modo discreto e as que passaram do limite.
    function q.Badge() return q.unseen+q.over end
    function q.Seen() q.unseen=0; q.over=0 end
    function q.Clear() q.history={} end
    -- Fim do combate: um cartão de sistema resume o que esperou ("Durante o combate: N notificações").
    function q.CombatEnded()
        if #q.wait==0 then return nil end
        local list=q.wait; q.wait={}
        local titles={}
        for index=1,math.min(3,#list) do titles[#titles+1]=N.Plain(list[index].title) end
        return {type="system",title="Durante o combate: "..#list.." "..(#list>1 and "notificações" or "notificação"),
            desc=table.concat(titles," · ")..(#list>3 and "…" or ""),icon=N.TYPES.system.icon,actions={{label="Ver histórico",kind="history",primary=true}}}
    end
    -- Histórico filtrado, com os grupos de tempo: { {group = "Agora"}, notice, ... }.
    function q.View(filter,now)
        local result,current={},nil
        local shown=0
        for _,n in ipairs(q.history) do
            if not n.quiet and (filter==nil or filter=="all" or N.TYPES[n.type].filter==filter) then
                shown=shown+1
                if shown>N.HISTORY then break end
                local g=N.Group((now or 0)-n.at)
                if g~=current then current=g; result[#result+1]={group=g} end
                result[#result+1]=n
            end
        end
        return result
    end
    return q
end

-- Textos dos cartões a partir dos dados do evento ------------------------------------------------------------------
-- Todos recebem G (leitor de GlobalStrings) e valores já legíveis (N.Readable); o que falta vira texto genérico.
local B={}
N.Build=B
-- 0.24.3: a linha de baixo não repete o título (o rótulo do tipo já diz "Missão aceita" ou "Missão concluída"). Aceita:
-- o primeiro objetivo legível (como o mockup, "· objetivo 0/N"); concluída: a recompensa em dinheiro, quando há.
function B.Quest(G,questID,title,accepted,objective)
    local name=title or "Missão"
    local desc
    if accepted then desc=type(objective)=="string" and objective~="" and N.Plain(objective) or nil end
    return {type=accepted and "quest" or "done",title=name,desc=desc,quest=questID,
        actions={{label="Ver missão",kind="quest",primary=true}}}
end
function B.QuestReward(n,coins)
    if type(coins)=="string" and coins~="" then n.desc="Recompensa: "..coins end
    return n
end
function B.Explore(G,message)
    local area
    for _,key in ipairs({"ERR_ZONE_EXPLORED_XP","ERR_ZONE_EXPLORED"}) do
        area=area or N.Match(N.String(G,key),message)
    end
    return {type="explore",title=area or "Local descoberto",desc=message or N.Format(G,"ERR_ZONE_EXPLORED",area or "?"),key=area and ("e:"..area),
        actions={{label="Ver no mapa",kind="map",primary=true}}}
end
-- Mensagem de saque do próprio personagem (CHAT_MSG_LOOT): link e quantidade, pelos formatos LOOT_ITEM_*SELF*.
function B.LootParts(G,message)
    if type(message)~="string" then return nil end
    for _,key in ipairs({"LOOT_ITEM_SELF_MULTIPLE","LOOT_ITEM_PUSHED_SELF_MULTIPLE","LOOT_ITEM_CREATED_SELF_MULTIPLE"}) do
        local link,count=N.Match(N.String(G,key),message)
        if link then return link,tonumber(count) or 1 end
    end
    for _,key in ipairs({"LOOT_ITEM_SELF","LOOT_ITEM_PUSHED_SELF","LOOT_ITEM_CREATED_SELF"}) do
        local link=N.Match(N.String(G,key),message)
        if link then return link,1 end
    end
end
-- 0.24.3: título = nome limpo (a cor da qualidade vem de quality, lida da API ou da cor do link |cnIQ<n>:); a
-- quantidade fica só na marca ×N, que soma com a junção. A linha de baixo é LOOT_ITEM_SELF com o nome limpo, sem
-- colchetes, códigos de link nem a quantidade da última mensagem (que ficaria incoerente com a soma).
function B.Loot(G,message,link,count,name,quality,icon)
    local itemName=name or (type(link)=="string" and link:match("|h%[(.-)%]|h")) or "Item"
    itemName=N.Plain(itemName)
    local itemID=type(link)=="string" and tonumber(link:match("item:(%d+)")) or nil
    if quality==nil and type(link)=="string" then quality=tonumber(link:match("|cnIQ(%d+):")) end
    return {type="loot",title=itemName,desc=N.Format(G,"LOOT_ITEM_SELF",itemName),link=link,count=count or 1,quality=quality,icon=icon,
        key=itemID and ("l:"..itemID) or nil}
end
function B.Achievement(G,id,name,points,icon)
    local title=name or "Conquista"
    local desc=N.Format(G,"ACHIEVEMENT_BROADCAST_SELF",title)
    if points and points>0 then desc=(desc or title).." · "..points.." pontos" end
    return {type="ach",title=title,desc=desc,icon=icon,achievement=id,actions={{label="Ver conquista",kind="achievement",primary=true}}}
end
function B.Level(G,level)
    return {type="level",title=(N.String(G,"LEVEL") or "Nível").." "..tostring(level or "?"),desc=level and N.Plain(N.Format(G,"LEVEL_UP",level) or "") or nil}
end
function B.Standing(G,message)
    local standing,faction=N.Match(N.String(G,"FACTION_STANDING_CHANGED"),message)
    return {type="rep",title=standing or "Reputação",desc=message,key=faction and ("r:"..faction) or nil}
end
function B.Renown(G,faction,level,icon)
    local title=level and N.Format(G,"RENOWN_LEVEL_LABEL",level) or "Renome"
    return {type="rep",title=title,desc=faction and ("Agora você é "..title.." por: "..faction..".") or nil,icon=icon,key=faction and ("r:"..faction) or nil}
end
-- Sussurro: nome e texto só quando legíveis. Secreto: cartão genérico, sem resposta rápida.
function B.Whisper(G,who,text)
    local readable=who~=nil
    return {type="whisper",title=readable and N.Format(G,"CHAT_WHISPER_GET",who) or "Novo sussurro",say=text,
        desc=not text and "Abra o chat para ler." or nil,who=who,key=readable and ("w:"..who) or nil,reply=readable,
        actions=readable and {{label="Responder",kind="reply",primary=true},{label="Abrir conversa",kind="chat"}} or nil}
end
-- Linha do histórico (0.24.3): o sussurro mostra remetente e trecho da mensagem; os demais, o título. O histórico só
-- existe na memória da sessão (q.history); nada disso vai para o SavedVariables.
function N.HistoryLine(n)
    if n.type=="whisper" and n.who and type(n.say)=="string" and n.say~="" then return N.Plain(n.who)..": "..N.Plain(n.say) end
    return N.Plain(n.title or "")
end
function B.Invite(G,who,mode)
    local desc=who and N.Format(G,"INVITATION",who) or "Você recebeu um convite para um grupo."
    local actions
    if mode=="popup" then actions={{label="Aceitar",kind="accept",primary=true},{label="Rejeitar",kind="decline"}}
    else desc=desc.." Responda na janela da Blizzard." end
    return {type="invite",title=who or "Convite para grupo",desc=desc,who=who,key="invite",actions=actions}
end
function B.Order(G,count,profession)
    return {type="order",title="Novo pedido de criação",desc=N.Format(G,"PERSONAL_CRAFTING_ORDERS_AVAIL_FMT",count or 1,profession or "?"),
        key=profession and ("o:"..profession) or "o",actions={{label="Abrir pedidos",kind="orders",primary=true}}}
end
function B.OrderDone(G,item,quantity)
    return {type="order",important=false,title="Pedido concluído",desc=item and ((quantity and quantity>1 and (quantity.."× ") or "")..item) or nil,
        actions={{label="Abrir pedidos",kind="orders",primary=true}}}
end
function B.Talk(G,name,text)
    return {type="talk",title=name or "Conversa",say=text,key=name and ("t:"..name) or nil}
end
