local _,addon=...
-- Motor de filtros dos itens da conta (Roadmap 3.8, Dev/Motor-de-filtros.md). Lua puro, sem API do jogo: o dado do item
-- (nome, qualidade, nível, classe, expansão...) chega pronto de Integration/AccountInventory.lua.
--
-- Gramática (sem diferença de acento nem de caixa):
--   busca   := ou
--   ou      := e { ("ou" | "|") e }
--   e       := nao { nao }                      -- espaço é E
--   nao     := "-" nao | atomo                  -- -palavra, -q:raro, -(...)
--   atomo   := "(" ou ")" | termo
--   termo   := @personagem | chave:valor | nvl/req com > >= < <= = : e faixa a-b | "frase" | palavra
-- Chaves e apelidos: q/qualidade, tipo/t, lugar/l, exp/expansao/e, prof/p, nvl/ilvl, req, cat/categoria, vinc/vinculo.
-- Avaliação por posse (item × lugar): o item aparece com as posses em que a busca é verdadeira. Item sem dados ainda
-- (fora do cache): os termos de item dão "desconhecido" (lógica de três valores) e o item entra quando os dados chegam.
local S={}
addon.ItemSearch=S

function S.Fold(value)
    if addon.MerchantPresentation and addon.MerchantPresentation.Fold then return addon.MerchantPresentation.Fold(value) end
    return type(value)=="string" and value:lower() or ""
end
local fold=function(v) return S.Fold(v) end

-- Vocabulário ------------------------------------------------------------------------------------------------------
-- Qualidades (Enum.ItemQuality).
S.QUALITIES={{id=0,key="pobre",name="Pobre"},{id=1,key="comum",name="Comum"},{id=2,key="incomum",name="Incomum"},
    {id=3,key="raro",name="Raro"},{id=4,key="epico",name="Épico"},{id=5,key="lendario",name="Lendário"},
    {id=6,key="artefato",name="Artefato"},{id=7,key="heranca",name="Herança"},{id=8,key="ficha",name="Ficha do WoW"}}
-- Expansões (expansionID de C_Item.GetItemInfo; LE_EXPANSION_*). "nenhuma" = sem expansão (o jogo não informou).
S.EXPANSIONS={{id=0,key="classic",name="Clássico",short="Clássico"},{id=1,key="tbc",name="The Burning Crusade",short="TBC"},
    {id=2,key="wotlk",name="Wrath of the Lich King",short="WotLK"},{id=3,key="cata",name="Cataclysm",short="Cata"},
    {id=4,key="mop",name="Mists of Pandaria",short="MoP"},{id=5,key="wod",name="Warlords of Draenor",short="WoD"},
    {id=6,key="legion",name="Legion",short="Legion"},{id=7,key="bfa",name="Battle for Azeroth",short="BfA"},
    {id=8,key="sl",name="Shadowlands",short="SL"},{id=9,key="df",name="Dragonflight",short="DF"},
    {id=10,key="tww",name="The War Within",short="TWW"},{id=11,key="mid",name="Midnight",short="Midnight"}}
S.NO_EXPANSION="Sem expansão"
-- Lugares (Inventory/Account.lua).
S.PLACES={{key="bolsas",name="Bolsas",places={bags=true}},{key="reagentes",name="Bolsa de reagentes",places={bags=true},tab=2},
    {key="banco",name="Banco",places={bank=true}},{key="bando",name="Bando de Guerra",places={warband=true},alias={"bdg","warband","bando de guerra"}},
    {key="guilda",name="Banco da guilda",places={guild=true}},{key="equipado",name="Equipado",places={equip=true}}}
-- Vínculo no momento da foto, mais o tipo de vínculo do item (bindType de C_Item.GetItemInfo, Enum.ItemBind).
S.BINDS={{key="alma",name="Vinculado ao personagem",alias={"bop","personagem"}},{key="bando",name="Vinculado ao Bando de Guerra",alias={"wb","conta"}},
    {key="bandoequipar",name="Bando de Guerra até equipar",alias={"wue"}},{key="equipar",name="Vincula ao equipar",alias={"boe"}},
    {key="uso",name="Vincula ao usar",alias={"bou"}},{key="missao",name="Item de missão"},{key="livre",name="Sem vínculo",alias={"nenhum"}}}
-- Tipos do mockup (BG_CAT) e alguns a mais.
S.TYPES={{key="equipamento",name="Equipamento"},{key="reagente",name="Reagente"},{key="receita",name="Receita"},
    {key="montaria",name="Montaria"},{key="mascote",name="Mascote"},{key="consumivel",name="Consumível"},{key="gema",name="Gema"},
    {key="bolsa",name="Bolsa"},{key="missao",name="Missão"},{key="lixo",name="Lixo"},{key="diversos",name="Diversos"}}
-- Profissões (nomes do cliente pt-BR) com apelidos.
S.PROFESSIONS={{key="alquimia",name="Alquimia"},{key="ferraria",name="Ferraria"},{key="encantamento",name="Encantamento"},
    {key="engenharia",name="Engenharia"},{key="herborismo",name="Herborismo"},{key="escrivania",name="Escrivania",alias={"inscricao"}},
    {key="joalheria",name="Joalheria"},{key="couraria",name="Couraria",alias={"coureiro"}},{key="mineracao",name="Mineração"},
    {key="esfolamento",name="Esfolamento"},{key="alfaiataria",name="Alfaiataria",alias={"tecelagem","costura"}},
    {key="culinaria",name="Culinária",alias={"cozinha"}},{key="pesca",name="Pesca"},{key="arqueologia",name="Arqueologia"},
    {key="primeirossocorros",name="Primeiros Socorros"}}
-- Profissão pelo item: classe 7 (materiais, Enum.ItemTradeGoodsSubclass), 9 (receitas, Enum.ItemRecipeSubclass),
-- 19 (ferramentas, Enum.ItemProfessionSubclass), 3 (gemas) e 16 (glifos).
local TRADE={[1]={"engenharia"},[4]={"joalheria"},[5]={"alfaiataria"},[6]={"couraria","esfolamento"},
    [7]={"ferraria","engenharia","joalheria","mineracao"},[8]={"culinaria","pesca"},[9]={"alquimia","escrivania","herborismo"},
    [10]={"alquimia","ferraria","encantamento","engenharia","joalheria","couraria","alfaiataria","escrivania"},
    [12]={"encantamento"},[16]={"escrivania"}}
local RECIPE={[1]="couraria",[2]="alfaiataria",[3]="engenharia",[4]="ferraria",[5]="culinaria",[6]="alquimia",[7]="primeirossocorros",
    [8]="encantamento",[9]="pesca",[10]="joalheria",[11]="escrivania"}
local TOOL={[0]="ferraria",[1]="couraria",[2]="alquimia",[3]="herborismo",[4]="culinaria",[5]="mineracao",[6]="alfaiataria",
    [7]="engenharia",[8]="encantamento",[9]="pesca",[10]="esfolamento",[11]="joalheria",[12]="escrivania",[13]="arqueologia"}
function S.Professions(classID,subclassID)
    local set={}
    if classID==7 then for _,key in ipairs(TRADE[subclassID] or {}) do set[key]=true end
    elseif classID==9 and RECIPE[subclassID] then set[RECIPE[subclassID]]=true
    elseif classID==19 and TOOL[subclassID] then set[TOOL[subclassID]]=true
    elseif classID==3 then set.joalheria=true
    elseif classID==16 then set.escrivania=true end
    return set
end
-- Tipo do mockup pelo item.
function S.Type(item)
    if type(item)~="table" or item.pending then return nil end
    local c,s=item.classID,item.subclassID
    if item.quality==0 then return "lixo" end
    if c==2 or c==4 then return "equipamento" end
    if c==15 and s==5 then return "montaria" end
    if c==17 or c==15 and s==2 then return "mascote" end
    if c==9 then return "receita" end
    if c==7 or item.reagent then return "reagente" end
    if c==0 then return "consumivel" end
    if c==3 then return "gema" end
    if c==1 then return "bolsa" end
    if c==12 then return "missao" end
    return "diversos"
end
-- Vínculo de uma posse.
function S.Bind(item,holder)
    if holder and holder.untilEquip then return "bandoequipar" end
    local t=item and item.bindType
    if holder and holder.bound then
        if t==7 or t==8 or t==9 then return "bando" end
        return "alma"
    end
    if t==9 then return "bandoequipar" end
    if t==7 or t==8 then return "bando" end
    if t==2 then return "equipar" end
    if t==3 then return "uso" end
    if t==4 then return "missao" end
    if t==1 then return "alma" end
    if t==nil then return nil end
    return "livre"
end
function S.Expansion(id)
    for _,e in ipairs(S.EXPANSIONS) do if e.id==id then return e end end
end

-- Escolha de valor: chave exata, apelido, começo da chave ou do nome dobrado. Devolve a entrada ou nil e as opções.
local function pick(list,value)
    value=fold(value)
    if value=="" then return nil end
    for _,e in ipairs(list) do if e.key==value then return e end end
    for _,e in ipairs(list) do for _,a in ipairs(e.alias or {}) do if fold(a)==value then return e end end end
    for _,e in ipairs(list) do if e.key:sub(1,#value)==value or fold(e.name):sub(1,#value)==value then return e end end
    for _,e in ipairs(list) do for _,a in ipairs(e.alias or {}) do if fold(a):sub(1,#value)==value then return e end end end
end
local function keys(list,limit)
    local out={}
    for i,e in ipairs(list) do if i>(limit or 6) then out[#out+1]="…"; break end; out[#out+1]=e.key end
    return table.concat(out,", ")
end

-- Chaves ------------------------------------------------------------------------------------------------------------
local KEYS={q="q",qualidade="q",tipo="tipo",t="tipo",lugar="lugar",l="lugar",exp="exp",expansao="exp",e="exp",
    prof="prof",p="prof",profissao="prof",nvl="nvl",ilvl="nvl",req="req",cat="cat",categoria="cat",vinc="vinc",vinculo="vinc",
    aparencia="aparencia",ap="aparencia",transmog="aparencia"}
S.KEYS={"q","tipo","lugar","exp","prof","nvl","req","cat","vinc","aparencia"}
-- 0.29.0: aparência pela coleção real do jogo (Integration/AccountInventory.lua lê C_TransmogCollection). item.appearance:
-- "faltando" (a conta ainda não tem esta aparência), "tenho" (já tem, por este item ou outro), "nenhuma" (não vira aparência)
-- ou nil (o jogo ainda não informou: desconhecido, como item sem dados).
S.APPEARANCE={{key="faltando",name="Aparência a coletar",alias={"falta","nao","naocoletada","nova"}},
    {key="tenho",name="Aparência já coletada",alias={"coletada","conhecida","sim"}}}
S.KEY_HELP={aparencia="aparência: faltando ou tenho (coleção da conta)",q="qualidade",tipo="tipo do item",lugar="bolsas, banco, bando, guilda ou equipado",exp="expansão",prof="profissão",
    nvl="nível do item (nvl>600, nvl:600-639)",req="nível exigido (req<70)",cat="categoria ou subcategoria do jogo",vinc="vínculo"}

local function failure(code,message,at) return {code=code,message=message,at=at} end

-- Tokens: ( ) | palavras, "frases". Devolve a lista ou nil e o erro.
local function tokenize(textValue)
    local list,i,n=({}),1,#textValue
    while i<=n do
        local c=textValue:sub(i,i)
        if c:match("%s") then i=i+1
        elseif c=="(" or c==")" or c=="|" then list[#list+1]={t=c,at=i}; i=i+1
        elseif c=="\"" then
            local close=textValue:find("\"",i+1,true)
            if not close then return nil,failure("quote","Aspas sem fechar: feche a frase com \".",i) end
            list[#list+1]={t="word",v=textValue:sub(i+1,close-1),at=i,phrase=true}; i=close+1
        elseif c=="-" and i<n and textValue:sub(i+1,i+1)=="\"" then
            list[#list+1]={t="-",at=i}; i=i+1
        else
            local j=i
            while j<=n do
                local d=textValue:sub(j,j)
                if d:match("%s") or d=="(" or d==")" or d=="|" or d=="\"" then break end
                j=j+1
            end
            local word=textValue:sub(i,j-1)
            -- "-" sozinho antes de "(" ou no começo de palavra vira negação.
            while word:sub(1,1)=="-" do
                list[#list+1]={t="-",at=i}
                word=word:sub(2); i=i+1
            end
            if word~="" then
                if fold(word)=="ou" then list[#list+1]={t="|",at=i,word=true} else list[#list+1]={t="word",v=word,at=i} end
            end
            i=j
        end
    end
    return list
end

-- Termo a partir de uma palavra.
local CMP={[">="]=true,["<="]=true,[">"]=true,["<"]=true,["="]=true,[":"]=true}
local function numberTerm(kind,raw,op,value,at,label)
    local a,b=value:match("^(%d+)%s*%-%s*(%d+)$")
    if a then
        if op~=":" and op~="=" then return nil,failure("range","Faixa de "..label.." usa \":\": "..kind..":"..a.."-"..b..".",at) end
        a,b=tonumber(a),tonumber(b)
        if a>b then a,b=b,a end
        return {kind=kind,op="range",min=a,max=b,raw=raw}
    end
    local v=tonumber(value)
    if not v or value:find("[^%d%.]") then return nil,failure("number",label:sub(1,1):upper()..label:sub(2).." precisa de número: "..raw.." (ex.: "..kind..">600 ou "..kind..":600-639).",at) end
    return {kind=kind,op=op==":" and "=" or op,value=v,raw=raw}
end
local function term(token,vocab)
    local raw=token.v
    if token.phrase then return {kind="word",value=fold(raw),raw="\""..raw.."\""} end
    local folded=fold(raw)
    if folded:sub(1,1)=="@" then
        local who=folded:sub(2)
        if who=="" then return nil,failure("who","Escreva o nome depois de @ (ex.: @"..((vocab.chars and vocab.chars[1] and vocab.chars[1].name) or "personagem")..").",token.at) end
        local found={}
        for _,c in ipairs(vocab.chars or {}) do if fold(c.name):sub(1,#who)==who then found[#found+1]=c.key end end
        if #found==0 then return nil,failure("who","Nenhum personagem da conta começa com \""..raw:sub(2).."\".",token.at) end
        local set={}; for _,k in ipairs(found) do set[k]=true end
        return {kind="who",set=set,raw=raw}
    end
    -- nvl e req com comparação: nvl>600, nvl>=600, nvl:600-639.
    local key,op,value=folded:match("^(%a+)([<>]=?)(.*)$")
    if not key then key,op,value=folded:match("^(%a+)(=)(.*)$") end
    if not key then key,value=folded:match("^(%a+):(.*)$"); op=key and ":" end
    local canonical=key and KEYS[key]
    if not canonical then
        if key and op==":" then
            -- chave desconhecida: palavra comum (como o mockup), mas avisa se parece chave.
            return {kind="word",value=folded,raw=raw}
        end
        return {kind="word",value=folded,raw=raw}
    end
    if (canonical=="nvl" or canonical=="req") and CMP[op] then
        if value=="" then return nil,failure("value","Falta o número depois de "..raw..".",token.at) end
        return numberTerm(canonical,raw,op,value,token.at,canonical=="nvl" and "nível do item" or "nível exigido")
    end
    if op~=":" then return nil,failure("op",raw.." só aceita \":\" (ex.: "..canonical..":valor).",token.at) end
    if value=="" then return nil,failure("value","Falta o valor depois de "..raw.." ("..S.KEY_HELP[canonical]..").",token.at) end
    if canonical=="cat" then return {kind="cat",value=value,raw=raw} end
    if canonical=="exp" and (value=="nenhuma" or value=="sem" or value=="semexpansao") then return {kind="exp",none=true,raw=raw} end
    local lists={q=S.QUALITIES,tipo=S.TYPES,lugar=S.PLACES,exp=S.EXPANSIONS,prof=S.PROFESSIONS,vinc=S.BINDS,aparencia=S.APPEARANCE}
    local entry=pick(lists[canonical],value)
    if not entry then
        local names={q="Qualidade",tipo="Tipo",lugar="Lugar",exp="Expansão",prof="Profissão",vinc="Vínculo",aparencia="Aparência"}
        return nil,failure("unknown_value",names[canonical].." desconhecido(a): \""..value.."\". Use: "..keys(lists[canonical],8)..".",token.at)
    end
    return {kind=canonical,entry=entry,raw=raw}
end

-- Analisador descendente. vocab = { chars = { { key = GUID, name } } }. Devolve a árvore (nil para busca vazia) ou
-- nil, erro { code, message, at }.
function S.Parse(textValue,vocab)
    vocab=vocab or {}
    if type(textValue)~="string" then return nil end
    local tokens,err=tokenize(textValue)
    if not tokens then return nil,err end
    if #tokens==0 then return {kind="all"} end
    local pos=1
    local parseOr
    local function peek() return tokens[pos] end
    local function parseAtom()
        local tok=peek()
        if not tok then return nil,failure("end","A busca termina sem um termo.",#textValue) end
        if tok.t=="(" then
            pos=pos+1
            if peek() and peek().t==")" then return nil,failure("empty_group","Parênteses vazios: escreva algo entre ( e ).",tok.at) end
            local node,e=parseOr()
            if not node then return nil,e end
            if not peek() or peek().t~=")" then return nil,failure("paren","Falta fechar o parêntese aberto aqui.",tok.at) end
            pos=pos+1
            return node
        end
        if tok.t==")" then return nil,failure("paren_extra","Parêntese fechado sem ter sido aberto.",tok.at) end
        if tok.t=="|" then return nil,failure("or","\"ou\" precisa de um termo antes e outro depois.",tok.at) end
        if tok.t=="-" then
            pos=pos+1
            if not peek() or peek().t=="|" or peek().t==")" then return nil,failure("not","\"-\" precisa de um termo logo depois (ex.: -tecido).",tok.at) end
            local node,e=parseAtom()
            if not node then return nil,e end
            return {kind="not",node=node}
        end
        pos=pos+1
        return term(tok,vocab)
    end
    local function parseAnd()
        local list={}
        while peek() and peek().t~="|" and peek().t~=")" do
            local node,e=parseAtom()
            if not node then return nil,e end
            list[#list+1]=node
        end
        if #list==0 then
            local tok=peek()
            return nil,failure("or","\"ou\" precisa de um termo antes e outro depois.",tok and tok.at or #textValue)
        end
        return #list==1 and list[1] or {kind="and",list=list}
    end
    parseOr=function()
        local first,e=parseAnd()
        if not first then return nil,e end
        local list={first}
        while peek() and peek().t=="|" do
            local at=peek().at
            pos=pos+1
            if not peek() or peek().t==")" then return nil,failure("or","\"ou\" precisa de um termo depois.",at) end
            local node,e2=parseAnd()
            if not node then return nil,e2 end
            list[#list+1]=node
        end
        return #list==1 and first or {kind="or",list=list}
    end
    local tree,e=parseOr()
    if not tree then return nil,e end
    if peek() then return nil,failure("paren_extra","Parêntese fechado sem ter sido aberto.",peek().at) end
    return tree
end

-- Avaliação --------------------------------------------------------------------------------------------------------
-- item = { name, quality, ilvl, reqLevel, classID, subclassID, className, subclassName, expansion, bindType, reagent,
--   pending (sem dados ainda) }. holder = { ownerName, kind, place, tab, bound, untilEquip }.
-- Devolve true, false ou nil (desconhecido: o item ainda não tem dados).
local function compare(op,a,b)
    if op==">" then return a>b elseif op==">=" then return a>=b elseif op=="<" then return a<b elseif op=="<=" then return a<=b end
    return a==b
end
local function haystack(item,holder)
    local parts={item.name or ""}
    if item.className then parts[#parts+1]=item.className end
    if item.subclassName then parts[#parts+1]=item.subclassName end
    local e=S.Expansion(item.expansion); if e then parts[#parts+1]=e.name end
    for key in pairs(S.Professions(item.classID,item.subclassID)) do parts[#parts+1]=key end
    if holder and holder.ownerName then parts[#parts+1]=holder.ownerName end
    return fold(table.concat(parts," "))
end
local function eval(node,item,holder,cache)
    local k=node.kind
    if k=="all" then return true end
    if k=="and" then
        local unknown=false
        for _,child in ipairs(node.list) do
            local v=eval(child,item,holder,cache)
            if v==false then return false end
            if v==nil then unknown=true end
        end
        if unknown then return nil end
        return true
    end
    if k=="or" then
        local unknown=false
        for _,child in ipairs(node.list) do
            local v=eval(child,item,holder,cache)
            if v==true then return true end
            if v==nil then unknown=true end
        end
        if unknown then return nil end
        return false
    end
    if k=="not" then local v=eval(node.node,item,holder,cache); if v==nil then return nil end; return not v end
    -- Termos de posse (não dependem dos dados do item).
    if k=="who" then return holder~=nil and holder.kind=="char" and node.set[holder.owner]==true end
    if k=="lugar" then
        if not holder or not node.entry.places[holder.place] then return false end
        if node.entry.tab and holder.tab~=node.entry.tab then return false end
        return true
    end
    -- Termos de item.
    if item.pending then
        if k=="word" and holder and holder.ownerName and fold(holder.ownerName):find(node.value,1,true) then return true end
        return nil
    end
    if k=="word" then
        cache.hay=cache.hay or haystack(item,holder)
        return cache.hay:find(node.value,1,true)~=nil
    end
    if k=="q" then return item.quality==node.entry.id end
    if k=="tipo" then return S.Type(item)==node.entry.key end
    if k=="exp" then
        local e=S.Expansion(item.expansion)
        if node.none then return e==nil end
        return e~=nil and e.id==node.entry.id
    end
    if k=="prof" then return S.Professions(item.classID,item.subclassID)[node.entry.key]==true end
    if k=="vinc" then local b=S.Bind(item,holder); if b==nil then return nil end; return b==node.entry.key end
    if k=="aparencia" then
        -- Só arma e armadura viram aparência; o resto é "nenhuma" sem perguntar ao jogo.
        if item.classID~=2 and item.classID~=4 then return false end
        local a=item.appearance
        if a==nil then return nil end
        return a==node.entry.key
    end
    if k=="cat" then
        local v=node.value
        local c,s=fold(item.className or ""),fold(item.subclassName or "")
        local a,b=v:match("^(.-)/(.+)$")
        if a then return c:sub(1,#a)==a and s:sub(1,#b)==b end
        return c:sub(1,#v)==v or s:sub(1,#v)==v or c:find(" "..v,1,true)~=nil or s:find(" "..v,1,true)~=nil
    end
    if k=="nvl" or k=="req" then
        local value=k=="nvl" and item.ilvl or item.reqLevel
        if type(value)~="number" then return false end
        if node.op=="range" then return value>=node.min and value<=node.max end
        return compare(node.op,value,node.value)
    end
    return false
end
function S.Match(tree,item,holder)
    if not tree then return true end
    return eval(tree,item or {pending=true},holder,{})
end

-- Agrupa as posses por item: o mesmo itemID; equipamento com nível diferente é outro grupo (variantes). holdings: lista
-- de posses (AccountInventory h.Each); info(itemString) devolve o item (ou { pending = true }); ownerName(holder) o nome
-- que aparece. O item de cada grupo guarda o link da primeira variante vista (para a dica).
function S.Group(holdings,info,ownerName)
    local groups,by={},{}
    local Acc=addon.AccountInventory
    for _,h in ipairs(holdings or {}) do
        local item=info(h.item) or {pending=true}
        local id=item.itemID or (Acc and Acc.ItemID(h.item)) or h.item
        local equip=not item.pending and (item.classID==2 or item.classID==4) and type(item.ilvl)=="number"
        local key=tostring(id)..(equip and ("@"..item.ilvl) or "")
        local g=by[key]
        if not g then
            g={key=key,item=item,holders={},link=Acc and Acc.Link(h.item) or h.item}
            if item.link==nil then item.link=g.link end
            by[key]=g; groups[#groups+1]=g
        end
        h.ownerName=ownerName and ownerName(h) or h.owner
        g.holders[#g.holders+1]=h
    end
    return groups
end

-- Busca completa. groups ={ { key, item = dados do item, holders = { holder, ... } } }. Devolve rows (só os grupos com
-- alguma posse verdadeira, com as posses que combinam e o total delas) e pending (grupos ainda sem dados que podem
-- combinar).
function S.Run(tree,groups)
    local rows,pending={},0
    for _,g in ipairs(groups or {}) do
        local matched,total,unknown={},0,false
        for _,holder in ipairs(g.holders) do
            local v=S.Match(tree,g.item,holder)
            if v==true then matched[#matched+1]=holder; total=total+(holder.count or 0)
            elseif v==nil then unknown=true end
        end
        if #matched>0 then rows[#rows+1]={key=g.key,item=g.item,holders=matched,total=total,all=g.holders}
        elseif unknown then pending=pending+1 end
    end
    return rows,pending
end

-- Ordenação: name, total, ilvl, exp, place.
local PLACE_ORDER={equip=1,bags=2,bank=3,warband=4,guild=5}
S.SORTS={{key="name",name="Nome"},{key="total",name="Total na conta"},{key="ilvl",name="Nível do item"},
    {key="exp",name="Expansão"},{key="place",name="Lugar"}}
function S.Sort(rows,by)
    local function name(r) return fold(r.item.name or "") end
    local function firstPlace(r) local best=9; for _,h in ipairs(r.holders) do best=math.min(best,PLACE_ORDER[h.place] or 9) end; return best end
    table.sort(rows,function(a,b)
        if by=="total" and a.total~=b.total then return a.total>b.total end
        if by=="ilvl" and (a.item.ilvl or 0)~=(b.item.ilvl or 0) then return (a.item.ilvl or 0)>(b.item.ilvl or 0) end
        if by=="exp" and (a.item.expansion or -1)~=(b.item.expansion or -1) then return (a.item.expansion or -1)>(b.item.expansion or -1) end
        if by=="place" and firstPlace(a)~=firstPlace(b) then return firstPlace(a)<firstPlace(b) end
        local na,nb=name(a),name(b)
        if na~=nb then return na<nb end
        return tostring(a.key)<tostring(b.key)
    end)
    return rows
end

-- Sugestões ao digitar (a última palavra): { { token, description } }, até 7, como o mockup.
function S.Suggest(textValue,vocab)
    vocab=vocab or {}
    local last=(textValue or ""):match("(%S*)$") or ""
    local negate=last:sub(1,1)=="-" and "-" or ""
    local f=fold(last:sub(#negate+1))
    local out={}
    local function add(token,description) if #out<7 then out[#out+1]={token=negate..token,description=description} end end
    local function from(prefix,list,value)
        for _,e in ipairs(list) do
            local ok=value=="" or e.key:sub(1,#value)==value or fold(e.name):sub(1,#value)==value
            if not ok then for _,a in ipairs(e.alias or {}) do if fold(a):sub(1,#value)==value then ok=true end end end
            if ok then add(prefix..e.key,e.name) end
        end
    end
    if f:sub(1,1)=="@" then
        for _,c in ipairs(vocab.chars or {}) do
            if fold(c.name):sub(1,#f-1)==f:sub(2) then add("@"..c.name,c.description or "personagem") end
        end
        return out
    end
    local key,value=f:match("^(%a+):(.*)$")
    local canonical=key and KEYS[key]
    if canonical then
        local lists={q=S.QUALITIES,tipo=S.TYPES,lugar=S.PLACES,exp=S.EXPANSIONS,prof=S.PROFESSIONS,vinc=S.BINDS,aparencia=S.APPEARANCE}
        if lists[canonical] then from(key..":",lists[canonical],value)
            if canonical=="exp" and ("nenhuma"):sub(1,#value)==value then add(key..":nenhuma",S.NO_EXPANSION) end
        elseif canonical=="cat" then for _,c in ipairs(vocab.categories or {}) do if fold(c):sub(1,#value)==value then add("cat:"..fold(c):gsub("%s+",""),c) end end
        else add(key..">600","maior que 600"); add(key..":600-639","de 600 a 639") end
        return out
    end
    if f=="" then return out end
    if ("@"):sub(1,#f)==f then add("@","filtrar por personagem") end
    for _,k in ipairs(S.KEYS) do if k:sub(1,#f)==f and k~=f then add(k..":",S.KEY_HELP[k]) end end
    if ("ou"):sub(1,#f)==f and #f>=1 and (textValue or ""):match("%S%s+%S*$") then add("ou","um ou outro") end
    return out
end
-- Troca a última palavra pela sugestão.
function S.Apply(textValue,token)
    local base=(textValue or ""):gsub("%S*$","")
    local tail=(token:match("[:@<>=]$") or token:match("%-$")) and "" or " "
    return base..token..tail
end

-- Filtros salvos (campo invFilters do perfil): { { name, query } } <-> texto só com letras, dígitos e "_", que o código
-- de layout leva (Configuration/Profiles.lua). Cada byte fora de [A-Za-z0-9] vira "_" + dois dígitos hexa.
S.SAVED_MAX,S.SAVED_NAME,S.SAVED_QUERY=20,32,200
local function escape(value) return (value:gsub("[^%w]",function(c) return string.format("_%02X",c:byte()) end)) end
local function unescape(value) return (value:gsub("_(%x%x)",function(h) return string.char(tonumber(h,16)) end)) end
function S.EncodeSaved(list)
    local parts={}
    for _,f in ipairs(type(list)=="table" and list or {}) do
        if #parts>=S.SAVED_MAX then break end
        local name,query=type(f.name)=="string" and f.name:match("^%s*(.-)%s*$"),type(f.query)=="string" and f.query:match("^%s*(.-)%s*$")
        if name and name~="" and #name<=S.SAVED_NAME and query and #query<=S.SAVED_QUERY and not name:find("[%c=]") and not query:find("%c") then
            parts[#parts+1]=name.."="..query
        end
    end
    return escape(table.concat(parts,"\n"))
end
function S.DecodeSaved(textValue)
    local list={}
    if type(textValue)~="string" or textValue=="" or textValue:find("[^%w_]") then return list end
    for line in (unescape(textValue).."\n"):gmatch("([^\n]*)\n") do
        local name,query=line:match("^([^=]+)=(.*)$")
        if name and #list<S.SAVED_MAX then list[#list+1]={name=name,query=query} end
    end
    return list
end
function S.ValidSaved(textValue)
    if type(textValue)~="string" then return false end
    if textValue=="" then return true end
    return not textValue:find("[^%w_]") and S.EncodeSaved(S.DecodeSaved(textValue))==textValue
end

-- Painel de filtros: termos simples do nível de cima (E). Devolve { [chave] = { valor = true } } e a lista dos termos.
local FACET={aparencia=function(n) return n.entry.key end,q=function(n) return n.entry.key end,tipo=function(n) return n.entry.key end,lugar=function(n) return n.entry.key end,
    exp=function(n) return n.none and "nenhuma" or n.entry.key end,prof=function(n) return n.entry.key end,vinc=function(n) return n.entry.key end,
    who=function(n) local k=next(n.set); return k end}
function S.Facets(tree)
    local facets={}
    local function add(node,negated)
        local f=FACET[node.kind]
        if not f then return end
        local key=(negated and "-" or "")..node.kind
        facets[key]=facets[key] or {}
        facets[key][f(node)]=true
    end
    local function walk(node,top)
        if not node then return end
        if node.kind=="and" and top then for _,child in ipairs(node.list) do walk(child,false) end; return end
        if node.kind=="or" then
            -- (q:raro ou q:epico) conta como faceta de qualidade com dois valores.
            local kind
            for _,child in ipairs(node.list) do if not FACET[child.kind] or kind and kind~=child.kind then return end; kind=child.kind end
            for _,child in ipairs(node.list) do add(child,false) end
            return
        end
        if node.kind=="not" and FACET[node.node.kind] then add(node.node,true); return end
        add(node,false)
    end
    walk(tree,true)
    return facets
end
-- Liga ou desliga um termo do painel no texto (o texto continua sendo a verdade; o painel só o escreve).
function S.Toggle(textValue,token)
    textValue=textValue or ""
    local folded=fold(token)
    local words,found={},false
    for word in textValue:gmatch("%S+") do
        if fold(word)==folded then found=true else words[#words+1]=word end
    end
    if not found then words[#words+1]=token end
    return table.concat(words," ")
end
-- Tira do texto os termos simples de uma chave (para trocar o valor de uma faceta de escolha única).
function S.Drop(textValue,kind)
    local words={}
    for word in (textValue or ""):gmatch("%S+") do
        local f=fold(word):gsub("^%-","")
        local key=f:match("^(%a+)[:<>=]")
        local canonical=key and KEYS[key]
        local isWho=f:sub(1,1)=="@"
        if not (canonical==kind or kind=="who" and isWho) then words[#words+1]=word end
    end
    return table.concat(words," ")
end
