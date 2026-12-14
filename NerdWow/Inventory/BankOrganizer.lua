local _,addon=...
-- Organizar os bancos (Roadmap 3.8, etapa 2; Dev/Organização-dos-bancos.md). Lua puro, sem API do jogo: grupos, regras por
-- aba, ordem, conversão do espaço para a posição na tela, plano e passos. Quem lê o banco ao vivo e executa os passos é
-- Integration/BankOrganizer.lua; a busca de cada grupo é a do motor de filtros (Inventory/ItemSearch.lua).
--
-- Regra do usuário (14/12/2026): cada aba de banco (personagem, Bando de Guerra, guilda) recebe um grupo (uma profissão ou
-- um tipo de item). Os itens do grupo seguem a hierarquia de expansão e nível e preenchem da primeira coluna (de cima para
-- baixo) até a última. A direção é por aba: "asc" (padrão) da expansão mais antiga para a mais nova e, dentro dela, do
-- nível menor para o maior; "desc" inverte as duas coisas. "Sem expansão" fica no fim nas duas direções.
--
-- Posição na tela (código da Blizzard 12.1.7.71423 conferido):
--   * Banco do personagem e Bando de Guerra: BankPanelMixin:GenerateColumnMajorItemSlotsForSelectedTab (Blizzard_UIPanels_
--     Game/Mainline/BankFrameTemplates.lua) põe o espaço 1 no alto à esquerda e abre coluna nova a cada 7 espaços
--     (numRows = 7): espaço s fica na coluna ceil(s/7), linha (s-1)%7+1. A numeração já é por coluna.
--   * Com C_Bank.ShouldUsePlayerBagsInBank() verdadeiro, o mesmo painel usa GenerateAndPlaceOnePageOfItemButtons em linhas
--     de 8 (numColumns = 8): espaço s fica na linha ceil(s/8), coluna (s-1)%8+1. Aqui a ordem por coluna é convertida.
--   * Banco da guilda: GuildBankFrameMixin (Blizzard_GuildBankUI.lua) põe o espaço i na coluna ceil((i-.5)/14), botão
--     i%14 (14 por coluna, 7 colunas, 98 espaços): também por coluna, com 14 linhas.
local O={}
addon.BankOrganizer=O
local function S() return addon.ItemSearch end
local function fold(value) return S() and S().Fold(value) or (type(value)=="string" and value:lower() or "") end

O.KINDS={{key="bank",name="Banco do personagem",short="Banco"},{key="warband",name="Bando de Guerra",short="Bando de Guerra"},
    {key="guild",name="Banco da guilda",short="Guilda"}}
O.KIND_NAME={bank="Banco do personagem",warband="Bando de Guerra",guild="Banco da guilda"}
O.ROWS={bank=7,warband=7,guild=14}
O.ROW_MAJOR_COLUMNS=8
O.DIRS={{key="asc",name="Antiga » nova",tip="Da expansão mais antiga para a mais nova; dentro dela, do nível menor para o maior."},
    {key="desc",name="Nova » antiga",tip="Da expansão mais nova para a mais antiga; dentro dela, do nível maior para o menor."}}
O.MAX_GROUPS,O.MAX_TABS,O.MAX_NAME,O.MAX_QUERY,O.MAX_ICON=40,60,32,200,64
O.MAX_STEPS=4000

-- Posição na tela ------------------------------------------------------------------------------------------------------
-- Devolve coluna e linha do espaço. rowMajor: número de colunas quando a grade é por linhas (ShouldUsePlayerBagsInBank).
function O.Position(kind,slot,rowMajor)
    if type(slot)~="number" or slot<1 then return nil end
    if rowMajor then return (slot-1)%rowMajor+1,math.floor((slot-1)/rowMajor)+1 end
    local rows=O.ROWS[kind] or 7
    return math.floor((slot-1)/rows)+1,(slot-1)%rows+1
end
-- Espaços na ordem da tela por coluna: a primeira coluna de cima para baixo, depois a seguinte.
function O.FillOrder(kind,numSlots,rowMajor)
    local list={}
    if type(numSlots)~="number" or numSlots<1 then return list end
    if not rowMajor then for s=1,numSlots do list[#list+1]=s end; return list end
    local rows=math.ceil(numSlots/rowMajor)
    for column=1,rowMajor do
        for row=1,rows do
            local s=(row-1)*rowMajor+column
            if s<=numSlots then list[#list+1]=s end
        end
    end
    return list
end

-- Grupos ---------------------------------------------------------------------------------------------------------------
-- Prontos: profissões e os tipos mais comuns. A ordem é a prioridade (item em mais de um grupo vai para o primeiro).
-- Ícones pelo nome do arquivo do jogo (Interface\Icons), os mesmos de Identidade/icones-wow.
O.DEFAULT_GROUPS={
    {id="comida",name="Comida e bebida",icon="INV_Drink_07",query="cat:comida"},
    {id="pocoes",name="Poções e frascos",icon="INV_Potion_63",query="cat:pocao ou cat:elixir ou cat:frasco"},
    {id="alq",name="Alquimia",icon="Trade_Alchemy",query="prof:alquimia"},
    {id="esc",name="Escrivania",icon="INV_Inscription_Tradeskill01",query="prof:escrivania"},
    {id="her",name="Herborismo",icon="Trade_Herbalism",query="prof:herborismo"},
    {id="fer",name="Ferraria",icon="Trade_BlackSmithing",query="prof:ferraria"},
    {id="min",name="Mineração",icon="Trade_Mining",query="prof:mineracao"},
    {id="eng",name="Engenharia",icon="Trade_Engineering",query="prof:engenharia"},
    {id="joa",name="Joalheria",icon="INV_Misc_Gem_01",query="prof:joalheria"},
    {id="enc",name="Encantamento",icon="Trade_Engraving",query="prof:encantamento"},
    {id="alf",name="Alfaiataria",icon="Trade_Tailoring",query="prof:alfaiataria"},
    {id="cou",name="Couraria",icon="Trade_LeatherWorking",query="prof:couraria"},
    {id="esf",name="Esfolamento",icon="INV_Misc_Pelt_Wolf_01",query="prof:esfolamento"},
    {id="cul",name="Culinária",icon="INV_Misc_Food_15",query="prof:culinaria"},
    {id="pes",name="Pesca",icon="Trade_Fishing",query="prof:pesca"},
    {id="arq",name="Arqueologia",icon="Trade_Archaeology",query="prof:arqueologia"},
    {id="transmog",name="Transmog",icon="INV_Chest_Cloth_31",query="tipo:equipamento -vinc:alma"},
    {id="equip",name="Equipamentos",icon="INV_Chest_Plate06",query="tipo:equipamento"},
    {id="consum",name="Consumíveis",icon="INV_Scroll_03",query="tipo:consumivel"},
}

-- Texto do perfil: só [A-Za-z0-9_] (o código de layout leva), como os filtros salvos. Campos separados por tabulação,
-- registros por quebra de linha; cada byte fora de [A-Za-z0-9] vira "_" + dois dígitos hexa.
local function escape(value) return (value:gsub("[^%w]",function(c) return string.format("_%02X",c:byte()) end)) end
local function unescape(value) return (value:gsub("_(%x%x)",function(h) return string.char(tonumber(h,16)) end)) end
local function records(textValue)
    local list={}
    if type(textValue)~="string" or textValue=="" or textValue:find("[^%w_]") then return list end
    for line in (unescape(textValue).."\n"):gmatch("([^\n]*)\n") do
        if line~="" then
            local fields={}
            for field in (line.."\t"):gmatch("([^\t]*)\t") do fields[#fields+1]=field end
            list[#list+1]=fields
        end
    end
    return list
end
local function clean(value,limit)
    if type(value)~="string" then return nil end
    value=value:match("^%s*(.-)%s*$")
    if value=="" or #value>limit or value:find("%c") then return nil end
    return value
end
local function validID(value) return type(value)=="string" and value:match("^[%w_]+$")~=nil and #value<=24 end

-- Grupo = { id, name, icon, query }. Devolve a lista limpa (ids repetidos, nomes vazios e campos longos saem).
function O.CleanGroups(list)
    local out,seen={},{}
    for _,g in ipairs(type(list)=="table" and list or {}) do
        if #out>=O.MAX_GROUPS then break end
        local id,name,query=type(g)=="table" and g.id,type(g)=="table" and clean(g.name,O.MAX_NAME),type(g)=="table" and clean(g.query,O.MAX_QUERY)
        local icon=type(g)=="table" and clean(g.icon or "",O.MAX_ICON) or nil
        if validID(id) and not seen[id] and name and query then
            seen[id]=true
            out[#out+1]={id=id,name=name,icon=icon and icon:match("^[%w_\\]+$") and icon or nil,query=query}
        end
    end
    return out
end
function O.EncodeGroups(list)
    local lines={}
    for _,g in ipairs(O.CleanGroups(list)) do lines[#lines+1]=table.concat({g.id,g.name,g.icon or "",g.query},"\t") end
    return escape(table.concat(lines,"\n"))
end
function O.DecodeGroups(textValue)
    local list={}
    for _,f in ipairs(records(textValue)) do list[#list+1]={id=f[1],name=f[2],icon=f[3]~="" and f[3] or nil,query=f[4]} end
    return O.CleanGroups(list)
end
-- Texto do perfil: "" = os grupos prontos; O.NO_GROUPS = lista vazia (o jogador apagou todos).
O.NO_GROUPS="none"
function O.GroupsText(list)
    local text=O.EncodeGroups(list)
    if text=="" then return O.NO_GROUPS end
    if text==O.DEFAULT_GROUPS_TEXT then return "" end
    return text
end
function O.GroupsFromText(textValue)
    if textValue==nil or textValue=="" then return O.DecodeGroups(O.DEFAULT_GROUPS_TEXT) end
    if textValue==O.NO_GROUPS then return {} end
    return O.DecodeGroups(textValue)
end
function O.ValidGroups(textValue)
    if type(textValue)~="string" then return false end
    if textValue=="" or textValue==O.NO_GROUPS then return true end
    return not textValue:find("[^%w_]") and O.EncodeGroups(O.DecodeGroups(textValue))==textValue
end
O.DEFAULT_GROUPS_TEXT=nil -- preenchido abaixo, depois de EncodeGroups
-- Novo id livre ("g1", "g2"...).
function O.NewGroupID(list)
    local used={}
    for _,g in ipairs(list or {}) do used[g.id]=true end
    local n=1
    while used["g"..n] do n=n+1 end
    return "g"..n
end

-- Abas ------------------------------------------------------------------------------------------------------------------
-- Identidade estável por banco e aba, não pela posição na lista:
--   banco do personagem "bank:<GUID>:<BagIndex>" (BagIndex 6 a 14 é o id da aba comprada, C_Bank.FetchPurchasedBankTabIDs),
--   Bando de Guerra "warband:<BagIndex>" (15 a 23), guilda "guild:<Guilda-Reino>:<aba>" (as abas da guilda não mudam de
--   lugar; a chave da guilda é a da base da conta).
function O.TabKey(kind,owner,tab)
    if kind=="warband" then return "warband:"..tostring(tab) end
    return kind..":"..tostring(owner)..":"..tostring(tab)
end
function O.ParseTabKey(key)
    if type(key)~="string" then return nil end
    local tab=key:match("^warband:(%d+)$")
    if tab then return "warband","warband",tonumber(tab) end
    local kind,owner,n=key:match("^(%a+):(.+):(%d+)$")
    if (kind=="bank" or kind=="guild") and owner then return kind,owner,tonumber(n) end
end
-- Regra de uma aba = { key, group = id do grupo ou nil, dir = "asc" | "desc" }.
function O.CleanTabs(list)
    local out,seen={},{}
    for _,r in ipairs(type(list)=="table" and list or {}) do
        if #out>=O.MAX_TABS then break end
        local key=type(r)=="table" and r.key
        if type(key)=="string" and #key<=96 and not key:find("[%c\t]") and O.ParseTabKey(key) and not seen[key] then
            local group=validID(r.group) and r.group or nil
            local dir=r.dir=="desc" and "desc" or "asc"
            if group or dir=="desc" then seen[key]=true; out[#out+1]={key=key,group=group,dir=dir} end
        end
    end
    return out
end
function O.EncodeTabs(list)
    local lines={}
    for _,r in ipairs(O.CleanTabs(list)) do lines[#lines+1]=table.concat({r.key,r.group or "",r.dir},"\t") end
    return escape(table.concat(lines,"\n"))
end
function O.DecodeTabs(textValue)
    local list={}
    for _,f in ipairs(records(textValue)) do list[#list+1]={key=f[1],group=f[2]~="" and f[2] or nil,dir=f[3]} end
    return O.CleanTabs(list)
end
function O.ValidTabs(textValue)
    if type(textValue)~="string" then return false end
    if textValue=="" then return true end
    return not textValue:find("[^%w_]") and O.EncodeTabs(O.DecodeTabs(textValue))==textValue
end
function O.TabRule(list,key)
    for _,r in ipairs(list or {}) do if r.key==key then return r end end
    return {key=key,group=nil,dir="asc"}
end
-- Troca a regra de uma aba e devolve a lista nova (aba sem grupo e na direção padrão sai da lista).
function O.SetTabRule(list,key,group,dir)
    local out={}
    local done=false
    for _,r in ipairs(list or {}) do
        if r.key==key then done=true; out[#out+1]={key=key,group=group,dir=dir or r.dir}
        else out[#out+1]=r end
    end
    if not done then out[#out+1]={key=key,group=group,dir=dir or "asc"} end
    return O.CleanTabs(out)
end

-- Classificação ---------------------------------------------------------------------------------------------------------
-- Compila os grupos com o motor de filtros. Grupo com busca inválida fica sem árvore e com o erro (nunca combina).
function O.Compile(groups,vocab)
    local out={}
    for index,g in ipairs(groups or {}) do
        local tree,err=S().Parse(g.query or "",vocab)
        out[#out+1]={id=g.id,name=g.name,icon=g.icon,query=g.query,tree=tree,err=err,priority=index}
    end
    return out
end
-- Primeiro grupo (pela prioridade) em que o item combina. Devolve o grupo, ou nil e "pending" quando o item ainda não tem
-- dados e algum grupo pode combinar.
function O.Classify(compiled,item,holder)
    local unknown=false
    for _,g in ipairs(compiled or {}) do
        if g.tree then
            local v=S().Match(g.tree,item,holder)
            if v==true then return g end
            if v==nil then unknown=true end
        end
    end
    return nil,unknown and "pending" or nil
end

-- Ordem dentro da aba -------------------------------------------------------------------------------------------------
-- Nível: o do item (com bônus, para arma e armadura; o básico de C_Item.GetItemInfo para o resto) ou, sem ele, o exigido.
function O.Level(item)
    if type(item)~="table" then return 0 end
    if type(item.ilvl)=="number" and item.ilvl>0 then return item.ilvl end
    if type(item.baseLevel)=="number" and item.baseLevel>0 then return item.baseLevel end
    if type(item.reqLevel)=="number" and item.reqLevel>0 then return item.reqLevel end
    return 0
end
-- a, b = { item = dados, key = itemString, count }. Expansão, nível, qualidade, nome, ID, itemString e quantidade (pilha
-- cheia antes), para o resultado ser estável. "desc" inverte expansão e nível. Sem expansão: no fim nas duas direções.
function O.Before(a,b,dir)
    local ia,ib=a.item or {},b.item or {}
    local ea,eb=ia.expansion,ib.expansion
    if (ea==nil)~=(eb==nil) then return eb==nil end
    if ea~=eb then if dir=="desc" then return ea>eb end; return ea<eb end
    local la,lb=O.Level(ia),O.Level(ib)
    if la~=lb then if dir=="desc" then return la>lb end; return la<lb end
    local qa,qb=ia.quality or 0,ib.quality or 0
    if qa~=qb then return qa<qb end
    local na,nb=fold(ia.name or ""),fold(ib.name or "")
    if na~=nb then return na<nb end
    local da,db=ia.itemID or 0,ib.itemID or 0
    if da~=db then return da<db end
    if a.key~=b.key then return tostring(a.key)<tostring(b.key) end
    return (a.count or 0)>(b.count or 0)
end

-- Plano ------------------------------------------------------------------------------------------------------------------
-- scope = {
--   kind = "bank" | "warband" | "guild", mode = "organize" | "stow",
--   containers = { { id (BagIndex ou aba da guilda), key (TabKey), label, slots = N, rowMajor = colunas ou nil,
--                    rule = { group, dir }, items = { [espaço] = { item = itemString, count, bound, untilEquip, locked } },
--                    perm = { view, deposit, withdraw = restantes (-1 = sem limite) } (só guilda), bag = true nas bolsas } },
--   groups = O.Compile(...), info = função(itemString) -> dados do item (stack = pilha máxima),
--   allowed = função(item, holder, container) -> o item pode ir para esse banco (vínculo); nil = pode.
-- }
-- Bolsas (só no modo "stow"): contêineres com bag = true, depois das abas; são só origem.
-- Devolve o plano: alvos por aba, espaços fixos (itens que ficam), listas para a tela e os passos simulados.
local function sameStack(a,b) return a and b and a.item==b.item and a.count==b.count end
O.SameStack=sameStack
local function copyState(scope)
    local state={}
    for ci,c in ipairs(scope.containers) do
        state[ci]={}
        for slot,e in pairs(c.items or {}) do state[ci][slot]={item=e.item,count=e.count,bound=e.bound,untilEquip=e.untilEquip} end
    end
    return state
end
O.CopyState=copyState

function O.Plan(scope)
    local plan={kind=scope.kind,mode=scope.mode or "organize",targets={},fixed={},tabs={},ungrouped={},unassigned={},overflow={},
        refused={},pending=0,stacks=0,blocked={},notes={}}
    local containers=scope.containers or {}
    local info=scope.info or function() return {pending=true} end
    -- Abas de cada grupo, na ordem das abas; abas sem permissão de depósito (guilda) não recebem.
    local groupTabs,byID={},{}
    for _,g in ipairs(scope.groups or {}) do byID[g.id]=g end
    for ci,c in ipairs(containers) do
        plan.targets[ci]={}; plan.fixed[ci]={}
        local rule=c.rule or {}
        local g=not c.bag and rule.group and byID[rule.group]
        if g and c.perm and c.perm.deposit==false then
            plan.blocked[#plan.blocked+1]={ci=ci,reason="deposit",text=(c.label or "aba").." · "..g.name..": sem permissão de depósito"}
            g=nil
        end
        if g then groupTabs[g.id]=groupTabs[g.id] or {}; table.insert(groupTabs[g.id],ci) end
    end
    -- Cada pilha: grupo e se pode sair do lugar. Fica onde está: sem grupo, grupo sem aba neste banco, item sem dados,
    -- item que este banco não aceita e pilha em aba da guilda sem retiradas.
    local stacks={}
    for ci,c in ipairs(containers) do
        for slot,e in pairs(c.items or {}) do
            local item=info(e.item) or {pending=true}
            local holder={kind=scope.kind=="warband" and "warband" or scope.kind=="guild" and "guild" or "char",
                place=c.bag and "bags" or scope.kind,tab=c.tab or 1,bound=e.bound,untilEquip=e.untilEquip}
            local g,why=O.Classify(scope.groups,item,holder)
            local s={ci=ci,slot=slot,key=e.item,count=e.count or 1,item=item,group=g,bag=c.bag}
            plan.stacks=plan.stacks+1
            if item.pending then
                plan.pending=plan.pending+1; s.fixed=true
            elseif not g then
                if not c.bag then plan.ungrouped[#plan.ungrouped+1]=s end
                s.fixed=true
            elseif not groupTabs[g.id] then
                if not c.bag then plan.unassigned[#plan.unassigned+1]=s end
                s.fixed=true
            elseif c.perm and c.perm.withdraw==0 then
                s.fixed=true; s.noWithdraw=true
            elseif scope.allowed and scope.allowed(item,holder,c)==false then
                s.fixed=true; plan.refused[#plan.refused+1]=s
            end
            if why=="pending" and not g then s.loading=true end
            stacks[#stacks+1]=s
        end
    end
    -- Ordem estável das pilhas (para o plano não depender da ordem do pairs).
    table.sort(stacks,function(a,b) if a.ci~=b.ci then return a.ci<b.ci end; return a.slot<b.slot end)
    -- Capacidade: espaços livres das abas do grupo (sem os fixos). Grupo que não cabe solta o último item da ordem (todas as
    -- pilhas dele ficam onde estão) e a conta recomeça, até tudo caber.
    local excluded={}
    local function desiredOf(gid)
        local tabs=groupTabs[gid]
        local dir=(containers[tabs[1]].rule or {}).dir or "asc"
        local totals,order={},{}
        for _,s in ipairs(stacks) do
            if not s.fixed and s.group.id==gid and not excluded[s.key] then
                local t=totals[s.key]
                if not t then t={key=s.key,item=s.item,count=0,stacks=0}; totals[s.key]=t; order[#order+1]=t end
                t.count=t.count+s.count; t.stacks=t.stacks+1
            end
        end
        local list={}
        for _,t in ipairs(order) do
            local max=(type(t.item.stack)=="number" and t.item.stack>0) and t.item.stack or nil
            if not max then
                -- Sem a pilha máxima: as pilhas ficam como estão (nada se junta).
                for _,s in ipairs(stacks) do
                    if not s.fixed and s.key==t.key and s.group.id==gid then list[#list+1]={key=t.key,item=t.item,count=s.count} end
                end
            else
                local full=math.floor(t.count/max)
                for _=1,full do list[#list+1]={key=t.key,item=t.item,count=max} end
                if t.count%max>0 then list[#list+1]={key=t.key,item=t.item,count=t.count%max} end
                t.merged=t.stacks-(full+(t.count%max>0 and 1 or 0))
            end
        end
        table.sort(list,function(a,b) return O.Before(a,b,dir) end)
        return list,order,dir
    end
    local function free(ci)
        local n=containers[ci].slots or 0
        for _,s in ipairs(stacks) do if s.ci==ci and s.fixed and s.slot<=(containers[ci].slots or 0) then n=n-1 end end
        return n
    end
    local guard=0
    while true do
        guard=guard+1
        if guard>500 then break end
        local changed=false
        for gid,tabs in pairs(groupTabs) do
            local capacity=0
            for _,ci in ipairs(tabs) do capacity=capacity+free(ci) end
            local list=desiredOf(gid)
            if #list>capacity and #list>0 then
                -- Solta o último item da ordem: todas as pilhas dele ficam fixas.
                local last=list[#list].key
                excluded[last]=true
                for _,s in ipairs(stacks) do
                    if not s.fixed and s.key==last and s.group.id==gid then
                        s.fixed=true; s.overflow=true
                    end
                end
                changed=true
            end
        end
        if not changed then break end
    end
    -- Itens que não couberam: uma linha por item.
    local seenOverflow={}
    for _,s in ipairs(stacks) do
        if s.overflow then
            local k=s.group.id.."|"..s.key
            local o=seenOverflow[k]
            if not o then o={key=s.key,item=s.item,count=0,group=s.group,stacks=0}; seenOverflow[k]=o; plan.overflow[#plan.overflow+1]=o end
            o.count=o.count+s.count; o.stacks=o.stacks+1
        end
        if s.fixed then plan.fixed[s.ci][s.slot]=true end
    end
    -- Alvos: as pilhas do grupo na ordem, nos espaços livres das abas do grupo, por coluna.
    for gid,tabs in pairs(groupTabs) do
        local list,_,dir=desiredOf(gid)
        local index=1
        for _,ci in ipairs(tabs) do
            local c=containers[ci]
            local placed=0
            for _,slot in ipairs(O.FillOrder(scope.kind,c.slots or 0,c.rowMajor)) do
                if not plan.fixed[ci][slot] then
                    local want=list[index]
                    if want then plan.targets[ci][slot]={item=want.key,count=want.count}; index=index+1; placed=placed+1 end
                end
            end
            plan.tabs[#plan.tabs+1]={ci=ci,key=c.key,label=c.label,group=byID[gid],dir=dir,stacks=placed,slots=c.slots or 0}
        end
    end
    table.sort(plan.tabs,function(a,b) return a.ci<b.ci end)
    plan.stackList=stacks
    -- Simulação: os mesmos passos da execução, num estado copiado.
    local state=copyState(scope)
    local steps={}
    local failure
    for _=1,O.MAX_STEPS do
        local step,why=O.NextStep(scope,plan,state)
        if not step then failure=why; break end
        steps[#steps+1]=step
        O.Apply(state,step,scope)
    end
    plan.steps=steps
    plan.failure=failure~="done" and failure or nil
    plan.moves=#steps
    local count={merge=0,move=0,swap=0,split=0,park=0}
    for _,s in ipairs(steps) do count[s.type]=(count[s.type] or 0)+1; if s.split then count.split=count.split+1 end end
    plan.count=count
    -- "Pilhas que se juntam": os passos de juntar (Micoflor 50 + 170 vira 200 + 20: um passo).
    plan.merges=count.merge
    -- Retiradas da guilda: cada passo que tira de uma aba e põe em outra gasta uma retirada daquela aba.
    if scope.kind=="guild" then
        local need={}
        for _,s in ipairs(steps) do
            local a,b=containers[s.from.ci],containers[s.to.ci]
            if not a.bag and s.from.ci~=s.to.ci then need[s.from.ci]=(need[s.from.ci] or 0)+1 end
            if s.type=="swap" and not b.bag and s.from.ci~=s.to.ci then need[s.to.ci]=(need[s.to.ci] or 0)+1 end
        end
        for ci,n in pairs(need) do
            local left=containers[ci].perm and containers[ci].perm.withdraw
            if type(left)=="number" and left>=0 and n>left then
                plan.blocked[#plan.blocked+1]={ci=ci,reason="withdraw",need=n,left=left,
                    text=string.format("%s: %d retiradas necessárias, %d restantes hoje",containers[ci].label or "aba",n,left)}
            end
        end
        plan.withdrawals=need
    end
    plan.done=#steps==0 and not plan.failure
    return plan
end

-- Passo a passo ----------------------------------------------------------------------------------------------------------
-- Um passo leva o estado para mais perto dos alvos. Os mesmos passos valem na simulação (Apply) e na execução (a
-- integração lê o banco de novo antes de cada passo). Tipos:
--   merge  junta parte de uma pilha incompleta em outra do mesmo item (split quando não vai a pilha inteira);
--   move   leva uma pilha para um espaço vazio (split quando o alvo pede menos que a pilha);
--   swap   troca a pilha do alvo com a que deve ir para ele (as duas em abas do banco);
--   park   tira do alvo uma pilha que não é dele para um espaço vazio que não é alvo de ninguém (antes de trazer das bolsas).
-- Devolve o passo, ou nil e "done" (tudo no lugar) ou o motivo da parada ("no_space", "no_source").
local function isTarget(plan,ci,slot) return plan.targets[ci] and plan.targets[ci][slot]~=nil end
local function maxOf(scope,key) local it=scope.info and scope.info(key); return it and type(it.stack)=="number" and it.stack>0 and it.stack or nil end
-- A pilha pode ir de uma aba para outra? Na guilda, aba sem permissão de depósito não recebe de fora.
local function accepts(containers,fromCi,toCi)
    if fromCi==toCi then return true end
    local perm=containers[toCi].perm
    return not (perm and perm.deposit==false)
end
O.Accepts=accepts
local function moving(plan,state,ci,slot)
    local e=state[ci] and state[ci][slot]
    return e and not (plan.fixed[ci] and plan.fixed[ci][slot])
end
function O.NextStep(scope,plan,state)
    local containers=scope.containers
    -- Itens que algum alvo pede (só esses se juntam e se movem).
    local wanted={}
    for ci,targets in pairs(plan.targets) do for _,t in pairs(targets) do wanted[t.item]=true end end
    -- 1) Juntar pilhas incompletas do mesmo item (a menor vai para a maior; empate: a de lugar posterior vai para a anterior).
    local partial={}
    for ci,c in ipairs(containers) do
        for slot=1,c.slots or 0 do
            local e=state[ci][slot]
            if e and wanted[e.item] and moving(plan,state,ci,slot) then
                local max=maxOf(scope,e.item)
                if max and e.count<max then
                    partial[e.item]=partial[e.item] or {}
                    table.insert(partial[e.item],{ci=ci,slot=slot,count=e.count,max=max})
                end
            end
        end
    end
    local keys={}
    for key in pairs(partial) do keys[#keys+1]=key end
    table.sort(keys)
    for _,key in ipairs(keys) do
        local list=partial[key]
        if #list>=2 then
            table.sort(list,function(a,b)
                if a.count~=b.count then return a.count>b.count end
                if a.ci~=b.ci then return a.ci<b.ci end
                return a.slot<b.slot end)
            -- A menor vai para a maior que aceite: na guilda, aba sem depósito só recebe dela mesma.
            -- Se a maior está numa aba que não aceita a menor, tenta o par ao contrário.
            for i=#list,1,-1 do
                local from=list[i]
                for j=1,#list do
                    local to=list[j]
                    if j~=i and accepts(containers,from.ci,to.ci) then
                        local amount=math.min(from.count,to.max-to.count)
                        return {type="merge",from={ci=from.ci,slot=from.slot},to={ci=to.ci,slot=to.slot},item=key,count=amount,split=amount<from.count}
                    end
                end
            end
        end
    end
    -- 2) Alvos na ordem das abas e, dentro da aba, por coluna.
    for ci,c in ipairs(containers) do
        local targets=plan.targets[ci]
        for _,slot in ipairs(O.FillOrder(scope.kind,c.slots or 0,c.rowMajor)) do
            local t=targets[slot]
            if t then
                local cur=state[ci][slot]
                if not sameStack(cur,t) then
                    -- Origem: a mesma pilha (item e quantidade) fora de um alvo já certo. Prefere quem não está em alvo.
                    local best,bestScore
                    for sci,sc in ipairs(containers) do
                        for sslot=1,sc.slots or 0 do
                            local e=state[sci][sslot]
                            if e and e.item==t.item and not (sci==ci and sslot==slot) and moving(plan,state,sci,sslot) then
                                local own=plan.targets[sci] and plan.targets[sci][sslot]
                                local settled=own and sameStack(e,own)
                                if not settled and e.count>=t.count then
                                    local score=(e.count==t.count and 0 or 2)+(own and 1 or 0)
                                    if not bestScore or score<bestScore then best,bestScore={ci=sci,slot=sslot,count=e.count},score end
                                end
                            end
                        end
                    end
                    if not best then return nil,"no_source",{ci=ci,slot=slot,item=t.item,count=t.count} end
                    local split=best.count>t.count
                    if not cur then
                        return {type="move",from={ci=best.ci,slot=best.slot},to={ci=ci,slot=slot},item=t.item,count=t.count,split=split}
                    end
                    -- Alvo ocupado. a) A pilha que está nele tem um alvo próprio vazio: vai para lá (sem passo perdido).
                    local own
                    for pci,pc in ipairs(containers) do
                        if not own and accepts(containers,ci,pci) then
                            for _,pslot in ipairs(O.FillOrder(scope.kind,pc.slots or 0,pc.rowMajor)) do
                                local pt=plan.targets[pci][pslot]
                                if pt and not state[pci][pslot] and pt.item==cur.item and pt.count==cur.count then own={ci=pci,slot=pslot}; break end
                            end
                        end
                    end
                    if own then return {type="move",from={ci=ci,slot=slot},to=own,item=cur.item,count=cur.count,split=false} end
                    -- b) Troca direta: pilha inteira, entre abas do banco (nunca com a bolsa); na guilda só dentro da mesma aba,
                    -- para não gastar retirada à toa.
                    local guild=scope.kind=="guild"
                    if not split and not containers[best.ci].bag and (not guild or best.ci==ci) then
                        return {type="swap",from={ci=best.ci,slot=best.slot},to={ci=ci,slot=slot},item=t.item,count=t.count,
                            back=cur.item,backCount=cur.count}
                    end
                    -- c) Estacionar: espaço vazio que não é alvo de ninguém, primeiro na mesma aba.
                    local park
                    local order={ci}
                    for pci in ipairs(containers) do if pci~=ci then order[#order+1]=pci end end
                    for _,pci in ipairs(order) do
                        local pc=containers[pci]
                        if not pc.bag and not park and accepts(containers,ci,pci) then
                            for pslot=1,pc.slots or 0 do
                                if not state[pci][pslot] and not isTarget(plan,pci,pslot) then park={ci=pci,slot=pslot}; break end
                            end
                        end
                    end
                    if not park then return nil,"no_space",{ci=ci,slot=slot} end
                    return {type="park",from={ci=ci,slot=slot},to=park,item=cur.item,count=cur.count}
                end
            end
        end
    end
    return nil,"done"
end
-- Aplica um passo ao estado (simulação e testes). Devolve true.
function O.Apply(state,step,scope)
    local from,to=step.from,step.to
    local a=state[from.ci][from.slot]
    local b=state[to.ci][to.slot]
    if step.type=="merge" then
        b.count=b.count+step.count
        a.count=a.count-step.count
        if a.count<=0 then state[from.ci][from.slot]=nil end
    elseif step.type=="move" or step.type=="park" then
        state[to.ci][to.slot]={item=a.item,count=step.count,bound=a.bound,untilEquip=a.untilEquip}
        a.count=a.count-step.count
        if a.count<=0 then state[from.ci][from.slot]=nil end
    elseif step.type=="swap" then
        state[to.ci][to.slot],state[from.ci][from.slot]=a,b
    end
    return true
end

-- Conferência no fim: espaços cujo conteúdo não é o do alvo. Devolve a lista { ci, slot, want, have }.
function O.Verify(plan,state)
    local wrong={}
    for ci,targets in pairs(plan.targets) do
        for slot,t in pairs(targets) do
            local cur=state[ci] and state[ci][slot]
            if not sameStack(cur,t) then wrong[#wrong+1]={ci=ci,slot=slot,want=t,have=cur} end
        end
    end
    table.sort(wrong,function(a,b) if a.ci~=b.ci then return a.ci<b.ci end; return a.slot<b.slot end)
    return wrong
end

-- Tarefas de outros personagens ------------------------------------------------------------------------------------------
-- holdings: posses da base da conta (AccountInventory h.Each) de personagens que não são o atual; rules: regras das abas
-- do Bando de Guerra e da guilda; labels[key] = nome da aba. Devolve { owner, item (itemString), count, key, group, place }.
-- Item vinculado ao personagem não entra (não pode ir ao Bando de Guerra nem à guilda); vinculado ao Bando de Guerra só vai
-- ao Bando de Guerra.
function O.Tasks(holdings,compiled,rules,info,me,guildKey)
    local dest={}
    for _,r in ipairs(rules or {}) do
        local kind,owner=O.ParseTabKey(r.key)
        if r.group and (kind=="warband" or (kind=="guild" and owner==guildKey)) then
            dest[r.group]=dest[r.group] or {}
            table.insert(dest[r.group],{key=r.key,kind=kind})
        end
    end
    local tasks,by={},{}
    for _,h in ipairs(holdings or {}) do
        if h.kind=="char" and h.owner~=me and (h.place=="bags" or h.place=="bank") then
            local item=info(h.item) or {pending=true}
            if not item.pending then
                local g=O.Classify(compiled,item,h)
                local options=g and dest[g.id]
                if options then
                    local bind=S().Bind(item,h)
                    local pick
                    for _,d in ipairs(options) do
                        if not pick then
                            if d.kind=="warband" and bind~="alma" and bind~="missao" then pick=d end
                            if d.kind=="guild" and bind~="alma" and bind~="bando" and bind~="bandoequipar" and bind~="missao" then pick=d end
                        end
                    end
                    if pick then
                        local id=item.itemID or h.item
                        local k=h.owner.."|"..tostring(id).."|"..pick.key
                        local t=by[k]
                        if not t then t={owner=h.owner,item=h.item,itemID=item.itemID,name=item.name,count=0,key=pick.key,kind=pick.kind,group=g}; by[k]=t; tasks[#tasks+1]=t end
                        t.count=t.count+(h.count or 0)
                    end
                end
            end
        end
    end
    table.sort(tasks,function(a,b)
        if a.owner~=b.owner then return a.owner<b.owner end
        if fold(a.name or "")~=fold(b.name or "") then return fold(a.name or "")<fold(b.name or "") end
        return a.key<b.key end)
    return tasks
end

-- Lista guardada (base da conta) × tarefas de agora (O.Tasks). Uma tarefa guardada que não aparece mais (a base viu o item
-- sair do personagem) é riscada com a hora; a que continua tem a quantidade atualizada; as novas entram. Riscadas há mais
-- de O.TASK_KEEP segundos saem. Devolve a lista nova e quantas foram riscadas agora.
O.TASK_KEEP=7*86400
function O.UpdateTasks(saved,fresh,now,labels)
    local out,index,crossed={},{},0
    local function id(task) return tostring(task.owner).."|"..tostring(task.item).."|"..tostring(task.key) end
    for _,task in ipairs(fresh or {}) do index[id(task)]=task end
    local kept={}
    for _,task in ipairs(saved or {}) do
        local k=id(task)
        local now_=index[k]
        if task.done then
            if not now_ and (now or 0)-task.done<=O.TASK_KEEP then out[#out+1]=task end
            if now_ then kept[k]=true; out[#out+1]={owner=task.owner,item=task.item,count=now_.count,key=task.key,label=labels and labels[task.key] or task.label,created=now or task.created} end
        elseif now_ then
            kept[k]=true
            out[#out+1]={owner=task.owner,item=task.item,count=now_.count,key=task.key,label=labels and labels[task.key] or task.label,created=task.created}
        else
            crossed=crossed+1
            out[#out+1]={owner=task.owner,item=task.item,count=task.count,key=task.key,label=task.label,created=task.created,done=now}
        end
    end
    for _,task in ipairs(fresh or {}) do
        local k=id(task)
        if not kept[k] then
            kept[k]=true
            out[#out+1]={owner=task.owner,item=task.item,count=task.count,key=task.key,label=labels and labels[task.key] or nil,created=now}
        end
    end
    return out,crossed
end

O.DEFAULT_GROUPS_TEXT=O.EncodeGroups(O.DEFAULT_GROUPS)
