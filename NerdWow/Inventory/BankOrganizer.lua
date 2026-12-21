local _,addon=...
-- Organizar os bancos (Roadmap 3.8 e 3.25; Dev/Organização-dos-bancos.md). Lua puro, sem API do jogo: categorias, tabela de
-- coleta, regras por aba, ordem, conversão do espaço para a posição na tela, plano e passos. Quem lê o banco ao vivo,
-- aprende a tabela de coleta e executa os passos é Integration/BankOrganizer.lua; a busca do Transmog e das categorias
-- personalizadas é a do motor de filtros (Inventory/ItemSearch.lua).
--
-- Modelo da 0.31.0 (decisão do usuário de 14/12/2026): cada item tem uma só categoria base; cada aba de banco (personagem,
-- Bando de Guerra, guilda) tem uma lista ordenada de categorias, que é a prioridade e a ordem dentro da aba. Dentro da aba:
-- a categoria e depois a hierarquia de expansão e nível, preenchendo da primeira coluna (de cima para baixo) até a última.
-- A direção é por aba: "asc" (padrão) da expansão mais antiga para a mais nova e, dentro dela, do nível menor para o maior;
-- "desc" inverte as duas coisas. "Sem expansão" fica no fim nas duas direções.
--
-- Posição na tela (código da Blizzard 12.1.7.71423 conferido):
--   * Banco do personagem e Bando de Guerra: BankPanelMixin:GenerateColumnMajorItemSlotsForSelectedTab (Blizzard_UIPanels_
--     Game/Mainline/BankFrameTemplates.lua) põe o espaço 1 no alto à esquerda e abre coluna nova a cada 7 espaços
--     (numRows = 7): espaço s fica na coluna ceil(s/7), linha (s-1)%7+1. A numeração já é por coluna.
--   * Com C_Bank.ShouldUsePlayerBagsInBank() verdadeiro, o mesmo painel usa GenerateAndPlaceOnePageOfItemButtons em linhas
--     de 8 (numColumns = 8): espaço s fica na linha ceil(s/8), coluna (s-1)%8+1. Aqui a ordem por coluna é convertida.
--   * GuildBankFrameColumnTemplate: 7 grupos de duas colunas. Button8 volta ao topo, à direita de Button1.
local O={}
addon.BankOrganizer=O
local function S() return addon.ItemSearch end
local function fold(value) return S() and S().Fold(value) or (type(value)=="string" and value:lower() or "") end

O.KINDS={{key="bank",name="Banco do personagem",short="Banco"},{key="warband",name="Bando de Guerra",short="Bando de Guerra"},
    {key="guild",name="Banco da guilda",short="Guilda"}}
O.KIND_NAME={bank="Banco do personagem",warband="Bando de Guerra",guild="Banco da guilda"}
O.ROWS={bank=7,warband=7,guild=7}
O.ROW_MAJOR_COLUMNS=8
O.DIRS={{key="asc",name="Antiga » nova",tip="Da expansão mais antiga para a mais nova; dentro dela, do nível menor para o maior."},
    {key="desc",name="Nova » antiga",tip="Da expansão mais nova para a mais antiga; dentro dela, do nível maior para o menor."}}

-- Posição na tela ------------------------------------------------------------------------------------------------------
-- Devolve coluna e linha do espaço. rowMajor: número de colunas quando a grade é por linhas (ShouldUsePlayerBagsInBank).
function O.Position(kind,slot,rowMajor)
    if type(slot)~="number" or slot<1 then return nil end
    if rowMajor then return (slot-1)%rowMajor+1,math.floor((slot-1)/rowMajor)+1 end
    local rows=O.ROWS[kind] or 7
    return math.floor((slot-1)/rows)+1,(slot-1)%rows+1
end
-- Espaços na ordem da tela por coluna: a primeira coluna de cima para baixo, depois a seguinte.
-- 0.30.0: a ordem de cada formato de aba é calculada uma vez (o plano e os passos a pedem a cada espaço). Só leitura.
local fillCache={}
function O.FillOrder(kind,numSlots,rowMajor)
    local key=tostring(kind)..":"..tostring(numSlots)..":"..tostring(rowMajor)
    if fillCache[key] then return fillCache[key] end
    local list=O.FillOrderUncached(kind,numSlots,rowMajor)
    fillCache[key]=list
    return list
end
function O.FillOrderUncached(kind,numSlots,rowMajor)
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

-- Categorias (0.31.0; Roadmap 3.25, decisão do usuário de 14/12/2026) --------------------------------------------------
-- Substitui "um grupo por aba" da 0.28.0 a 0.30.0, em que uma barra combinava com as buscas de Mineração e de Ferraria e
-- cada aba tirava da outra. Agora cada item tem UMA categoria base, por uma regra fixa que não depende da ordem das abas
-- (a primeira que servir, nesta ordem):
--   1) edições do jogador: item posto ("mais") numa categoria, pronta ou personalizada, sai da categoria base dele;
--   2) a tabela de coleta do NerdWow (itemID -> Mineração, Herborismo ou Esfolamento): o jogo junta minério e barra em
--      Comércio > Metal e Pedra (subclasse 7 da classe 7), e só a tabela separa o que vem do veio;
--   3) as categorias prontas na ordem de O.CATEGORIES, pela classe e subclasse do item (as mesmas do motor de filtros), pela
--      profissão das receitas (classe 9) e ferramentas (classe 19) e, no Transmog, pela coleção real (aparencia:faltando).
-- Item tirado ("menos") da categoria que a regra daria fica sem categoria (Diversos). Item sem dados ("pending", ou
-- aparência que o jogo ainda não informou) fica onde está.
-- Categorias personalizadas juntam categorias e itens (ex.: Forjador = Mineração + Tecido de Linho) e podem ter uma busca do
-- motor de filtros (os grupos próprios da 0.28.0 a 0.30.0 viram categorias assim na migração). Fora os itens postos nelas,
-- não mudam a categoria base de ninguém: o item é membro da base e das personalizadas que a incluem.
-- trade = subclasses da classe 7 (Comércio); consumable = subclasses da classe 0 (Enum.ItemConsumableSubclass da 12.1.7:
-- 1 Poção, 2 Elixir, 3 Frasco, 5 Comida e bebida, 13 Tônico); classes = classes inteiras; prof = receitas e ferramentas.
O.CATEGORIES={
    {id="min",name="Mineração",short="Minérios",icon="Trade_Mining",color="d9a35b",desc="Minérios e pedras (tabela de coleta)",gather=true},
    {id="her",name="Herborismo",short="Ervas",icon="Trade_Herbalism",color="6fd08c",desc="Plantas",gather=true,trade={[9]=true},prof="herborismo"},
    {id="esf",name="Esfolamento",short="Couros",icon="INV_Misc_Pelt_Wolf_01",color="d98a5a",desc="Couros, peles e escamas",gather=true,trade={[6]=true},prof="esfolamento"},
    {id="transmog",name="Transmog",short="Transmog",icon="INV_Chest_Cloth_31",color="e58ad8",desc="Aparência que a conta ainda não tem",query="aparencia:faltando"},
    {id="fer",name="Ferraria",short="Ferraria",icon="Trade_BlackSmithing",color="9fb7cf",desc="Barras e reagentes de ferreiro, fabricados ou comprados",trade={[7]=true},prof="ferraria"},
    {id="alf",name="Tecidos",short="Tecidos",icon="Trade_Tailoring",color="b6a2ff",desc="Tecidos de saque e o que é de alfaiataria",trade={[5]=true},prof="alfaiataria"},
    {id="cou",name="Couraria",short="Couraria",icon="Trade_LeatherWorking",color="c08a5a",desc="Receitas e ferramentas de couraria",prof="couraria"},
    {id="enc",name="Encantamento",short="Encantos",icon="Trade_Engraving",color="d27bff",desc="Pós, essências e fragmentos",trade={[12]=true},prof="encantamento"},
    {id="joa",name="Joalheria",short="Gemas",icon="INV_Misc_Gem_01",color="56e0cf",desc="Gemas e pérolas",trade={[4]=true},classes={[3]=true},prof="joalheria"},
    {id="eng",name="Engenharia",short="Engenharia",icon="Trade_Engineering",color="c9b37a",desc="Peças, explosivos e dispositivos",trade={[1]=true,[2]=true,[3]=true,[17]=true},prof="engenharia"},
    {id="esc",name="Escrivania",short="Escrivania",icon="INV_Inscription_Tradeskill01",color="8fc1e8",desc="Tintas, pigmentos e glifos",trade={[16]=true},classes={[16]=true},prof="escrivania"},
    {id="comida",name="Comida e bebida",short="Comida",icon="INV_Drink_07",color="f2c94c",desc="Pratos, bebidas, carnes e peixes",consumable={[5]=true},trade={[8]=true}},
    {id="alq",name="Alquimia",short="Poções",icon="Trade_Alchemy",color="ff7a8f",desc="Poções, frascos, elixires e tônicos",consumable={[1]=true,[2]=true,[3]=true,[13]=true},prof="alquimia"},
    {id="cul",name="Culinária",short="Culinária",icon="INV_Misc_Food_15",color="e8b04a",desc="Receitas e utensílios de culinária",prof="culinaria"},
    {id="pes",name="Pesca",short="Pesca",icon="Trade_Fishing",color="6ab0d8",desc="Varas e receitas de pesca",prof="pesca"},
    {id="arq",name="Arqueologia",short="Arqueologia",icon="Trade_Archaeology",color="b89a6a",desc="Ferramentas de arqueologia",prof="arqueologia"},
    {id="equip",name="Equipamentos",short="Equipamentos",icon="INV_Chest_Plate06",color="5aa2ff",desc="Armas e armaduras",classes={[2]=true,[4]=true}},
    {id="consum",name="Consumíveis",short="Consumíveis",icon="INV_Scroll_03",color="a8c37a",desc="Os demais consumíveis",classes={[0]=true}},
}
O.MAX_CUSTOM,O.MAX_IDS,O.MAX_ACCEPT,O.MAX_NAME,O.MAX_QUERY,O.MAX_ICON=40,200,12,32,200,64
O.MAX_TABS=60
O.MAX_STEPS=4000
-- Ordem dos bancos compartilhados por categoria: padrão guilda e depois Bando de Guerra; "bando" inverte.
O.ORDER_WARBAND="bando"
local READY={}
for i,c in ipairs(O.CATEGORIES) do READY[c.id]=i end
function O.IsReady(id) return READY[id]~=nil end

-- Tabela de coleta ----------------------------------------------------------------------------------------------------------
-- Semente (itemIDs conhecidos, a conferir no jogo) mais o que o jogador saqueia de veios, plantas e esfolamento
-- (Integration/BankOrganizer.lua grava só o itemID, em orgGather, da conta). Na dúvida entre a tabela e as edições do
-- jogador, valem as edições.
O.GATHER_SEED={
    min={2770,2771,2772,2775,2776,3858,7911,10620,11370,23424,23425,23426,23427,36909,36910,36912,52183,52185,53038,72092,72093,
        72094,72103,109118,109119,123918,123919,151564,152512,152513,152579,168185,171828,171829,171830,171831,171832,171833,
        187700,188658,189143,190311,190312,190313,190314,190394,190395,190396,210930,210931,210932,210933,210934,210935,210936,
        210937,210938,2835,2836,2838,7912,12365,12363},
    her={765,785,2447,2449,2450,2452,2453,3355,3356,3357,3358,3369,3818,3819,3820,3821,4625,8831,8836,8838,8839,8845,8846,
        13463,13464,13465,13466,13467,13468,22785,22786,22787,22789,22790,22791,22792,22793,36901,36903,36904,36905,36906,36907,
        39970,52983,52984,52985,52986,52987,52988,72234,72235,72237,79010,79011,109124,109125,109126,109127,109128,109129,
        124101,124102,124103,124104,124105},
    esf={783,2318,2319,2934,4232,4234,4235,4304,8169,8170,8171,21887,33470,52976,72120,110609,124113,124115,152541,172089},
}
O.GATHER_KINDS={"min","her","esf"}
O.GATHER_MAX=1200
-- Subclasse de Comércio que o saque de coleta pode ensinar: Metal e Pedra (veio), Erva (planta) e Couro (esfolamento).
O.GATHER_TRADE={[7]="min",[9]="her",[6]="esf"}
local seedIndex={}
for kind,list in pairs(O.GATHER_SEED) do for _,id in ipairs(list) do seedIndex[id]=kind end end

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
local function validItem(value) return type(value)=="number" and value>=1 and value<2^31 and value==math.floor(value) end
-- Lista de itemIDs: números válidos, sem repetição, até limit.
local function cleanIDs(list,limit)
    local out,seen={},{}
    for _,id in ipairs(type(list)=="table" and list or {}) do
        if #out>=(limit or O.MAX_IDS) then break end
        if validItem(id) and not seen[id] then seen[id]=true; out[#out+1]=id end
    end
    return out
end
local function idsText(list) local parts={}; for i,id in ipairs(list) do parts[i]=tostring(id) end; return table.concat(parts,",") end
local function idsFrom(text) local out={}; for n in tostring(text or ""):gmatch("[^,]+") do out[#out+1]=tonumber(n) end; return out end
local function catsFrom(text) local out={}; for id in tostring(text or ""):gmatch("[^,]+") do out[#out+1]=id end; return out end
local function cleanCats(list,limit)
    local out,seen={},{}
    for _,id in ipairs(type(list)=="table" and list or {}) do
        if #out>=(limit or O.MAX_ACCEPT) then break end
        if validID(id) and not seen[id] then seen[id]=true; out[#out+1]=id end
    end
    return out
end
O.CleanIDs=cleanIDs

-- Tabela de coleta aprendida: { min = { itemIDs }, her = {...}, esf = {...} } (sem os da semente).
function O.CleanGather(learned)
    local out,total={},0
    for _,kind in ipairs(O.GATHER_KINDS) do
        out[kind]={}
        local seen={}
        for _,id in ipairs(type(learned)=="table" and type(learned[kind])=="table" and learned[kind] or {}) do
            if total>=O.GATHER_MAX then break end
            if validItem(id) and not seen[id] and not seedIndex[id] then seen[id]=true; out[kind][#out[kind]+1]=id; total=total+1 end
        end
    end
    return out
end
function O.EncodeGather(learned)
    local lines={}
    local g=O.CleanGather(learned)
    for _,kind in ipairs(O.GATHER_KINDS) do if #g[kind]>0 then lines[#lines+1]=kind.."\t"..idsText(g[kind]) end end
    return escape(table.concat(lines,"\n"))
end
function O.DecodeGather(textValue)
    local learned={}
    for _,f in ipairs(records(textValue)) do if O.GATHER_SEED[f[1]] then learned[f[1]]=idsFrom(f[2]) end end
    return O.CleanGather(learned)
end
function O.ValidGather(textValue)
    if type(textValue)~="string" then return false end
    if textValue=="" then return true end
    return not textValue:find("[^%w_]") and O.EncodeGather(O.DecodeGather(textValue))==textValue
end
-- itemID -> categoria de coleta (semente + aprendidos).
function O.GatherIndex(learned)
    local index={}
    for id,kind in pairs(seedIndex) do index[id]=kind end
    local g=O.CleanGather(learned)
    for _,kind in ipairs(O.GATHER_KINDS) do for _,id in ipairs(g[kind]) do index[id]=index[id] or kind end end
    return index
end
-- 0.33.0: só magia de coleta. Na 0.31.0 qualquer magia do jogador antes do saque valia, e uma barra de baú ("Abrir") entrava
-- como Mineração. Os IDs das magias de coleta não estão no código de interface da 12.1.7, e nenhuma função liga a magia
-- lançada à profissão; por isso a regra é pelo nome: a magia é de coleta se o nome dela contém o nome de uma profissão de
-- coleta do personagem (GetProfessionInfo: linhas 186 Mineração, 182 Herborismo, 393 Esfolamento, conferido em
-- Blizzard_ProfessionsBook.lua) ou um nome de coleta conhecido (variantes de expansão incluídas: "Mineração de …"). "Abrir"
-- (baús) nunca vale.
O.GATHER_SKILLLINES={[186]="min",[182]="her",[393]="esf"}
O.GATHER_CAST_NAMES={"mineracao","coleta de ervas","herborismo","esfolamento","mining","herb gathering","herbalism","skinning"}
O.OPEN_CAST_NAMES={"abrir","opening","abrindo"}
function O.IsGatherCast(spellName,professionNames)
    local name=fold(spellName or "")
    if name=="" then return false end
    for _,open in ipairs(O.OPEN_CAST_NAMES) do if name==open or name:sub(1,#open+1)==open.." " then return false end end
    for _,prof in ipairs(professionNames or {}) do
        local p=fold(prof)
        if p~="" and name:find(p,1,true) then return true end
    end
    for _,known in ipairs(O.GATHER_CAST_NAMES) do if name:find(known,1,true) then return true end end
    return false
end
-- Saque de coleta (veio, planta ou esfolamento): o item entra na tabela pela subclasse de Comércio. Devolve a categoria
-- e true quando é novo; muda learned (já limpo por O.CleanGather). Fora de Comércio > Metal e Pedra, Erva e Couro: nada.
function O.LearnGather(learned,itemID,classID,subclassID)
    if not validItem(itemID) or classID~=7 then return nil end
    local kind=O.GATHER_TRADE[subclassID]
    if not kind then return nil end
    if seedIndex[itemID] then return seedIndex[itemID],false end
    for _,k in ipairs(O.GATHER_KINDS) do for _,id in ipairs(learned[k] or {}) do if id==itemID then return k,false end end end
    local total=0
    for _,k in ipairs(O.GATHER_KINDS) do total=total+#(learned[k] or {}) end
    if total>=O.GATHER_MAX then return kind,false end
    learned[kind]=learned[kind] or {}
    learned[kind][#learned[kind]+1]=itemID
    return kind,true
end

-- Modelo das categorias (perfil, orgCats): só as diferenças em relação ao padrão.
--   edits[id pronta] = { plus = { itemIDs }, minus = { itemIDs } };
--   custom = { { id, name, icon, color, include = { ids }, plus, minus, query } };
--   keep = { itemIDs } ("fica comigo": o banco do personagem guarda); order[id] = O.ORDER_WARBAND.
-- Nunca guarda nomes de personagens: só IDs de item, nomes e buscas que o jogador escreveu.
function O.EmptyModel() return {edits={},custom={},keep={},order={}} end
-- Expansões (ids de Inventory/ItemSearch.lua: 0 Clássico a 11 Midnight).
O.EXP_LAST=11
local function cleanExp(value,default)
    value=tonumber(value)
    if not value or value~=math.floor(value) or value<0 or value>O.EXP_LAST then return default end
    return value
end
function O.CleanModel(model)
    local m=type(model)=="table" and model or {}
    local out=O.EmptyModel()
    for _,c in ipairs(O.CATEGORIES) do
        local e=type(m.edits)=="table" and m.edits[c.id]
        if type(e)=="table" then
            local plus,minus=cleanIDs(e.plus),cleanIDs(e.minus)
            if #plus>0 or #minus>0 then out.edits[c.id]={plus=plus,minus=minus} end
        end
    end
    local seen={}
    for _,c in ipairs(type(m.custom)=="table" and m.custom or {}) do
        if #out.custom>=O.MAX_CUSTOM then break end
        local id,name=type(c)=="table" and c.id,type(c)=="table" and clean(c.name,O.MAX_NAME)
        if validID(id) and not READY[id] and not seen[id] and name then
            seen[id]=true
            local icon=clean(c.icon or "",O.MAX_ICON)
            local color=type(c.color)=="string" and c.color:match("^%x%x%x%x%x%x$") and c.color:lower() or nil
            local include={}
            for _,inc in ipairs(cleanCats(c.include,#O.CATEGORIES)) do if READY[inc] then include[#include+1]=inc end end
            -- 0.34.0: faixa de expansões (De ... até); "todas" não é gravada.
            local from,to=cleanExp(c.expFrom,0),cleanExp(c.expTo,O.EXP_LAST)
            if from>to then from,to=to,from end
            if from==0 and to==O.EXP_LAST then from,to=nil,nil end
            out.custom[#out.custom+1]={id=id,name=name,icon=icon and icon:match("^[%w_\\]+$") and icon or nil,color=color,include=include,
                plus=cleanIDs(c.plus),minus=cleanIDs(c.minus),query=clean(c.query or "",O.MAX_QUERY),expFrom=from,expTo=to}
        end
    end
    out.keep=cleanIDs(m.keep)
    for id,v in pairs(type(m.order)=="table" and m.order or {}) do
        if v==O.ORDER_WARBAND and (READY[id] or seen[id]) then out.order[id]=v end
    end
    return out
end
function O.EncodeModel(model)
    local m=O.CleanModel(model)
    local lines={"v\t1"}
    for _,c in ipairs(O.CATEGORIES) do
        local e=m.edits[c.id]
        if e then lines[#lines+1]=table.concat({"e",c.id,idsText(e.plus),idsText(e.minus)},"\t") end
    end
    for _,c in ipairs(m.custom) do
        local fields={"c",c.id,c.name,c.icon or "",c.color or "",table.concat(c.include,","),idsText(c.plus),idsText(c.minus),c.query or ""}
        -- 0.34.0: faixa de expansões só quando difere de "todas" (o registro de 9 campos continua o mesmo).
        if c.expFrom then fields[10]=tostring(c.expFrom); fields[11]=tostring(c.expTo) end
        lines[#lines+1]=table.concat(fields,"\t")
    end
    if #m.keep>0 then lines[#lines+1]="k\t"..idsText(m.keep) end
    local ids={}
    for id in pairs(m.order) do ids[#ids+1]=id end
    table.sort(ids)
    for _,id in ipairs(ids) do lines[#lines+1]="o\t"..id.."\t"..m.order[id] end
    return escape(table.concat(lines,"\n"))
end
function O.DecodeModel(textValue)
    local m=O.EmptyModel()
    for _,f in ipairs(records(textValue)) do
        if f[1]=="e" then m.edits[f[2]]={plus=idsFrom(f[3]),minus=idsFrom(f[4])}
        elseif f[1]=="c" then
            m.custom[#m.custom+1]={id=f[2],name=f[3],icon=f[4]~="" and f[4] or nil,color=f[5]~="" and f[5] or nil,include=catsFrom(f[6]),
                plus=idsFrom(f[7]),minus=idsFrom(f[8]),query=f[9]~="" and f[9] or nil,expFrom=tonumber(f[10]),expTo=tonumber(f[11])}
        elseif f[1]=="k" then m.keep=idsFrom(f[2])
        elseif f[1]=="o" then m.order[f[2]]=f[3] end
    end
    return O.CleanModel(m)
end
function O.ValidModel(textValue)
    if type(textValue)~="string" then return false end
    if textValue=="" then return true end
    return not textValue:find("[^%w_]") and O.EncodeModel(O.DecodeModel(textValue))==textValue
end
-- Novo id de categoria personalizada ("c1", "c2"...).
function O.NewCategoryID(model)
    local used={}
    for _,c in ipairs(model and model.custom or {}) do used[c.id]=true end
    local n=1
    while used["c"..n] or READY["c"..n] do n=n+1 end
    return "c"..n
end

-- Edições do modelo (0.33.0, tela Categorias). Todas devolvem o modelo limpo; quem chama grava (API.SetModel).
local function without(list,id) local out={}; for _,v in ipairs(list or {}) do if v~=id then out[#out+1]=v end end; return out end
local function has(list,id) for _,v in ipairs(list or {}) do if v==id then return true end end; return false end
local function customIn(m,id) for _,c in ipairs(m.custom) do if c.id==id then return c end end end
local function editOf(m,id) local e=m.edits[id]; if not e then e={plus={},minus={}}; m.edits[id]=e end; return e end
-- Põe o item na categoria: ele sai da base dele (some do "mais" das outras) e deixa de estar tirado desta. base = a categoria
-- base de agora (para não gravar "mais" de quem já é da categoria).
function O.ModelPut(model,catID,itemID,base)
    local m=O.CleanModel(model)
    for id,e in pairs(m.edits) do e.plus=without(e.plus,itemID); if id==catID then e.minus=without(e.minus,itemID) end end
    for _,c in ipairs(m.custom) do c.plus=without(c.plus,itemID) end
    local c=customIn(m,catID)
    if c then c.minus=without(c.minus,itemID); c.plus[#c.plus+1]=itemID
    elseif READY[catID] then
        local e=editOf(m,catID)
        if base~=catID then e.plus[#e.plus+1]=itemID end
        -- Tirado da base de antes (ela não o aceita mais).
        if base and READY[base] and base~=catID then local b=editOf(m,base); if not has(b.minus,itemID) then b.minus[#b.minus+1]=itemID end end
    end
    return O.CleanModel(m)
end
-- Tira o item da categoria: posto por você, volta a não estar; senão fica nos "Tirados por você".
function O.ModelTake(model,catID,itemID)
    local m=O.CleanModel(model)
    local c=customIn(m,catID)
    local box=c or (READY[catID] and editOf(m,catID))
    if not box then return m end
    if has(box.plus,itemID) then box.plus=without(box.plus,itemID)
    elseif not has(box.minus,itemID) then box.minus[#box.minus+1]=itemID end
    return O.CleanModel(m)
end
-- Devolve o item tirado (↺).
function O.ModelBack(model,catID,itemID)
    local m=O.CleanModel(model)
    local c=customIn(m,catID)
    if c then c.minus=without(c.minus,itemID) elseif m.edits[catID] then m.edits[catID].minus=without(m.edits[catID].minus,itemID) end
    return O.CleanModel(m)
end
function O.ModelKeep(model,itemID,on)
    local m=O.CleanModel(model)
    m.keep=without(m.keep,itemID)
    if on then m.keep[#m.keep+1]=itemID end
    return O.CleanModel(m)
end
function O.ModelOrder(model,catID,warbandFirst)
    local m=O.CleanModel(model)
    m.order[catID]=warbandFirst and O.ORDER_WARBAND or nil
    return O.CleanModel(m)
end
function O.ModelInclude(model,customID,readyID)
    local m=O.CleanModel(model)
    local c=customIn(m,customID)
    if c and READY[readyID] then if has(c.include,readyID) then c.include=without(c.include,readyID) else c.include[#c.include+1]=readyID end end
    return O.CleanModel(m)
end
-- Nova personalizada: "Minha categoria N"; devolve o modelo e o id.
function O.ModelNew(model)
    local m=O.CleanModel(model)
    if #m.custom>=O.MAX_CUSTOM then return m,nil end
    local id=O.NewCategoryID(m)
    m.custom[#m.custom+1]={id=id,name="Minha categoria "..(#m.custom+1),icon="INV_Misc_Note_06",color="ff9ad5",include={},plus={},minus={}}
    return O.CleanModel(m),id
end
-- fields = { name, icon, color, query, expFrom, expTo } (ausente mantém; query "" tira a busca; expFrom/expTo false = todas).
function O.ModelSet(model,customID,fields)
    local m=O.CleanModel(model)
    local c=customIn(m,customID)
    if c then
        if fields.name~=nil then c.name=fields.name end
        if fields.icon~=nil then c.icon=fields.icon end
        if fields.color~=nil then c.color=fields.color end
        if fields.query~=nil then c.query=fields.query~="" and fields.query or nil end
        if fields.expFrom~=nil then c.expFrom=fields.expFrom or nil; if c.expFrom and not c.expTo then c.expTo=O.EXP_LAST end end
        if fields.expTo~=nil then c.expTo=fields.expTo or nil; if c.expTo and not c.expFrom then c.expFrom=0 end end
        if not c.expFrom or not c.expTo then c.expFrom,c.expTo=nil,nil end
    end
    return O.CleanModel(m)
end
function O.ModelDelete(model,customID)
    local m=O.CleanModel(model)
    local out={}
    for _,c in ipairs(m.custom) do if c.id~=customID then out[#out+1]=c end end
    m.custom=out; m.order[customID]=nil
    return O.CleanModel(m)
end

-- Ordem manual (0.34.0, Tela 9: arrastar na grade da categoria) -----------------------------------------------------------
-- order[catID] = { itemIDs na ordem que o jogador escolheu } (perfil, orgOrder). Vale em todas as abas que usam a categoria;
-- a personalizada usa a dela e, sem ela, a da categoria base do item. Itens fora da lista vêm depois, na ordem automática.
O.MAX_ORDER_CATS,O.MAX_ORDER_IDS=60,3000
function O.CleanOrder(order)
    local out,n={},0
    local ids={}
    for id in pairs(type(order)=="table" and order or {}) do ids[#ids+1]=id end
    table.sort(ids,function(a,b) return tostring(a)<tostring(b) end)
    for _,id in ipairs(ids) do
        if n>=O.MAX_ORDER_CATS then break end
        -- Zero é vazio. As listas antigas já são desenhos densos.
        local list,seen={},{}
        for i,item in ipairs(type(order[id])=="table" and order[id] or {}) do
            if i>O.MAX_ORDER_IDS then break end
            if validItem(item) and not seen[item] then list[i]=item; seen[item]=true else list[i]=0 end
        end
        while list[#list]==0 do list[#list]=nil end
        if validID(id) and #list>0 then out[id]=list; n=n+1 end
    end
    return out
end
function O.EncodeOrder(order)
    local o=O.CleanOrder(order)
    local ids,lines={},{}
    for id in pairs(o) do ids[#ids+1]=id end
    table.sort(ids)
    for _,id in ipairs(ids) do lines[#lines+1]=id.."\t"..idsText(o[id]) end
    return escape(table.concat(lines,"\n"))
end
function O.DecodeOrder(textValue)
    local order={}
    for _,f in ipairs(records(textValue)) do order[f[1]]=idsFrom(f[2]) end
    return O.CleanOrder(order)
end
function O.ValidOrder(textValue)
    if type(textValue)~="string" then return false end
    if textValue=="" then return true end
    return not textValue:find("[^%w_]") and O.EncodeOrder(O.DecodeOrder(textValue))==textValue
end
-- Move o item para a posição to (1 = primeira) da lista atual (list = a ordem que a tela mostra) e grava a lista inteira.
-- Devolve a ordem nova.
function O.Reorder(order,catID,list,itemID,to)
    local out=O.CleanOrder(order)
    local cur,from={},nil
    for i,id in ipairs(list or {}) do cur[i]=id; if id==itemID then from=i end end
    if not from then return out,false end
    if not validItem(itemID) or not validItem(to) or to>O.MAX_ORDER_IDS or #cur>O.MAX_ORDER_IDS or to==from then return out,false end
    for i=#cur+1,to do cur[i]=0 end
    cur[from],cur[to]=cur[to],itemID
    out[catID]=cur
    return O.CleanOrder(out),true
end
function O.ResetOrder(order,catID)
    local out=O.CleanOrder(order)
    out[catID]=nil
    return out
end

-- Uma página do desenho é uma aba real, nunca consequência do comprimento da lista.
O.PAGE_SLOTS=98
function O.DrawingPages(tabs,rules,catID,warbandFirst)
    local pages={}
    for _,tab in ipairs(tabs or {}) do
        local rule=O.TabRule(rules,tab.key)
        if not rule.misc then
            for _,id in ipairs(rule.accept) do
                if id==catID then pages[#pages+1]=tab; break end
            end
        end
    end
    local rank={bank=3,warband=warbandFirst and 1 or 2,guild=warbandFirst and 2 or 1}
    table.sort(pages,function(a,b)
        if rank[a.kind]~=rank[b.kind] then return rank[a.kind]<rank[b.kind] end
        return a.tab<b.tab
    end)
    return pages
end

-- 0.58.0: rascunho da categoria sem aba (Dev/Decisões-confirmadas.md, "Desenho de categoria sem aba", 21/12/2026). Toda
-- categoria mostra a grade 14 × 7: sem nenhuma aba real que a aceite, o desenho tem uma única página de rascunho, que não é
-- aba nenhuma (chave O.DRAFT_KEY, que O.ParseTabKey recusa: nunca vira destino de página gravado nem aba do plano). As
-- posições do rascunho são as posições 1 a 98 da ordem da categoria (orgOrder), as mesmas da primeira página real: ao
-- ligar a primeira aba, o rascunho vira a página dela com os itens nas mesmas casas. Além do rascunho, nenhuma página
-- existe sem aba real, e o NerdWow nunca cria aba no banco.
O.DRAFT_KEY="draft"
O.DRAFT_TITLE="Ainda sem aba no banco"
function O.DraftPage() return {key=O.DRAFT_KEY,kind="draft",tab=0,label=O.DRAFT_TITLE,draft=true} end
-- Páginas do desenho de uma categoria: as abas reais (O.DrawingPages) ou, sem nenhuma, só o rascunho. Devolve as páginas e
-- se é o rascunho.
function O.PagesOrDraft(real)
    if real and #real>0 then return real,false end
    return {O.DraftPage()},true
end

-- Conserva os vãos que cabem e todos os IDs, inclusive os que ainda não têm lugar.
-- Um item novo ocupa o primeiro vazio da página preferida ou da primeira página disponível.
function O.DrawPages(pages,manual,items,targets)
    local limit=#pages*O.PAGE_SLOTS
    local ids,layout,overflow,seen,positions,byKey,counts={},{},{},{},{},{},{}
    for i,page in ipairs(pages) do byKey[page.key]=i; counts[i]=0 end
    for i,id in ipairs(manual or {}) do if id~=0 then positions[id]=i end end
    local function place(id,entry,preferred,first,last)
        local function put(i)
            ids[i],layout[i]=id,entry
            counts[math.ceil(i/O.PAGE_SLOTS)]=counts[math.ceil(i/O.PAGE_SLOTS)]+1
            seen[id]=true
        end
        if preferred and preferred>=first and preferred<=last and not ids[preferred] then put(preferred); return true end
        for i=first,last do if not ids[i] then put(i); return true end end
        return false
    end
    local pending={}
    -- A ordem manual antiga é preservada dentro das páginas existentes.
    for _,entry in ipairs(items or {}) do
        local id=entry.item.itemID
        if validItem(id) and not seen[id] then
            local explicit=targets and byKey[targets[id]]
            local pos=positions[id]
            local page=explicit or (pos and pos<=limit and math.ceil(pos/O.PAGE_SLOTS))
            if not page and not pos then
                for i,tab in ipairs(pages) do if entry.holderTabs and entry.holderTabs[tab.key] then page=i; break end end
            end
            if page and place(id,entry,pos,(page-1)*O.PAGE_SLOTS+1,page*O.PAGE_SLOTS) then
                -- posição reservada
            else pending[#pending+1]={id=id,entry=entry,explicit=explicit,old=pos} end
        end
    end
    for _,p in ipairs(pending) do
        -- Posições de páginas antigas inexistentes vão primeiro para a última página válida.
        local first=p.old and p.old>limit and math.max(1,limit-O.PAGE_SLOTS+1) or 1
        if not seen[p.id] and not (not p.explicit and place(p.id,p.entry,nil,first,limit)) then
            overflow[#overflow+1]=p.entry; seen[p.id]=true
        end
    end
    local extent=0
    for i in pairs(ids) do extent=math.max(extent,i) end
    -- A lista persistida inclui os excedentes e IDs antigos ausentes do inventário.
    for i=1,extent do ids[i]=ids[i] or 0 end
    local saved={}
    for i,id in ipairs(ids) do saved[i]=id end
    for _,entry in ipairs(overflow) do saved[#saved+1]=entry.item.itemID end
    local missing={}
    for _,id in ipairs(manual or {}) do
        if id~=0 and not seen[id] then saved[#saved+1]=id; missing[#missing+1]=id; seen[id]=true end
    end
    return {ids=ids,layout=layout,overflow=overflow,missing=missing,counts=counts,capacity=limit,saved=saved}
end

-- Organizador da guilda por guilda (0.34.0; decisão do usuário de 15/12/2026) ---------------------------------------------
-- "nao" (Não mexer, padrão de guilda nova): nada de leitura guiada, movimento ou troca de nome na guilda; a leitura passiva
-- da 0.32.0 continua e o que iria para a guilda vai para o Bando de Guerra. "depositar" (Só depositar): nunca tira nem
-- move o que está na guilda; completa pilhas compatíveis e usa vazios nas abas que aceitam. "tudo" (Organizar
-- tudo): o comportamento da 0.32.0. Perfil (orgGuildModes): "v 1" (marca de migração feita) e "g chave modo" só para o que
-- difere de "nao". Guilda com regras de aba gravadas antes da 0.34.0 migra para "tudo" (O.MigrateGuildModes).
O.GUILD_MODES={{key="nao",name="Não mexer",tip="O organizador não lê, não move e não renomeia nada neste banco da guilda. O que iria para a guilda vai para o Bando de Guerra."},
    {key="depositar",name="Só depositar",tip="Completa pilhas e usa espaços livres nas abas que aceitam. Nada que já está na guilda sai do lugar."},
    {key="tudo",name="Organizar tudo",tip="Organiza as abas da guilda como as do banco: ordem, juntar pilhas e Diversos."}}
O.GUILD_MODE_DEFAULT="nao"
local GUILD_MODE={nao=true,depositar=true,tudo=true}
O.MAX_GUILD_MODES=40
local function validGuildKey(key) return type(key)=="string" and key~="" and #key<=96 and not key:find("[%c\t]") end
function O.CleanGuildModes(map)
    local out,keys={},{}
    for k,v in pairs(type(map)=="table" and map or {}) do if validGuildKey(k) and GUILD_MODE[v] and v~="nao" then keys[#keys+1]=k end end
    table.sort(keys)
    for i,k in ipairs(keys) do if i>O.MAX_GUILD_MODES then break end; out[k]=map[k] end
    return out
end
function O.EncodeGuildModes(map)
    local m=O.CleanGuildModes(map)
    local keys,lines={},{"v\t1"}
    for k in pairs(m) do keys[#keys+1]=k end
    table.sort(keys)
    for _,k in ipairs(keys) do lines[#lines+1]="g\t"..k.."\t"..m[k] end
    return escape(table.concat(lines,"\n"))
end
-- Devolve o mapa e se o texto já é da 0.34.0 (vazio = ainda não migrado).
function O.DecodeGuildModes(textValue)
    local map,marked={},false
    for _,f in ipairs(records(textValue)) do
        if f[1]=="v" then marked=true elseif f[1]=="g" then map[f[2]]=f[3] end
    end
    return O.CleanGuildModes(map),marked
end
function O.ValidGuildModes(textValue)
    if type(textValue)~="string" then return false end
    if textValue=="" then return true end
    return not textValue:find("[^%w_]") and O.EncodeGuildModes((O.DecodeGuildModes(textValue)))==textValue
end
function O.GuildMode(map,guildKey)
    local v=guildKey and type(map)=="table" and map[guildKey]
    return GUILD_MODE[v] and v or O.GUILD_MODE_DEFAULT
end
function O.GuildModeName(mode) for _,m in ipairs(O.GUILD_MODES) do if m.key==mode then return m.name end end; return O.GUILD_MODES[1].name end
function O.SetGuildMode(map,guildKey,mode)
    local out=O.CleanGuildModes(map)
    if validGuildKey(guildKey) then out[guildKey]=GUILD_MODE[mode] and mode~="nao" and mode or nil end
    return O.CleanGuildModes(out)
end
-- Migração: cada guilda com regra de aba gravada (categorias, Diversos, direção ou nome) fica em "Organizar tudo".
function O.MigrateGuildModes(rules,map)
    local out=O.CleanGuildModes(map)
    for _,r in ipairs(rules or {}) do
        local kind,owner=O.ParseTabKey(r.key)
        if kind=="guild" and owner and not out[owner] then out[owner]="tudo" end
    end
    return O.CleanGuildModes(out)
end

-- Perícia dos materiais de profissão (0.34.0) -----------------------------------------------------------------------------
-- A Blizzard achatou os níveis: nos materiais o nível empata e quem decide a ordem é a perícia exigida (Cobre 1, Estanho 65…).
-- O código de interface da 12.1.7 não tem a perícia mínima da receita (TradeSkillRecipeInfo só traz a dificuldade relativa;
-- requiredSkillRank é por espaço de reagente) e a coleta não passa pela janela de profissões: a tabela é a semente abaixo
-- (valores do usuário, Clássico) mais item.skill quando os dados do item o trouxerem. Item sem perícia vem depois.
O.SKILL_SEED={
    -- Minérios
    [2770]=1,[2771]=65,[2775]=75,[2772]=125,[2776]=155,[3858]=175,[7911]=205,[10620]=245,
    -- Barras (Aço: 165, por receita de ferraria)
    [2840]=1,[3576]=65,[2841]=65,[2842]=75,[3575]=125,[3859]=165,[3577]=155,[3860]=175,[6037]=205,[12359]=245,
    -- Pedras
    [2835]=1,[2836]=65,[2838]=125,[7912]=175,[12365]=245,
    -- Ervas
    [2447]=1,[765]=1,[2449]=15,[785]=50,[2450]=70,[3820]=85,[2453]=100,[3355]=115,[3369]=120,[3356]=125,[3357]=150,[3818]=160,
    [3821]=170,[3358]=185,[3819]=195,[4625]=205,[8831]=210,[8836]=220,[8838]=230,[8839]=235,[8845]=245,[8846]=250,
    [13464]=260,[13463]=270,[13465]=280,[13466]=285,[13467]=290,[13468]=300,
    -- Couros
    [2934]=1,[2318]=1,[783]=1,[2319]=100,[4232]=100,[4234]=150,[4235]=150,[4304]=200,[8169]=200,[8170]=250,[8171]=250,
}
function O.Skill(item)
    if type(item)~="table" then return nil end
    if type(item.skill)=="number" and item.skill>0 then return item.skill end
    return item.itemID and O.SKILL_SEED[item.itemID] or nil
end

-- Grupos da 0.28.0 a 0.30.0 (orgGroups): só lidos, para a migração --------------------------------------------------------
-- Grupo = { id, name, icon, query }. Os prontos daquela versão viram as categorias prontas de mesmo id (os grupos
-- "Poções e frascos" e "Alquimia" viram a Alquimia); os criados pelo jogador viram categorias personalizadas com a busca.
O.LEGACY_GROUP_IDS={comida=true,pocoes=true,alq=true,esc=true,her=true,fer=true,min=true,eng=true,joa=true,enc=true,alf=true,
    cou=true,esf=true,cul=true,pes=true,arq=true,transmog=true,equip=true,consum=true}
O.LEGACY_MAP={pocoes="alq"}
function O.CleanGroups(list)
    local out,seen={},{}
    for _,g in ipairs(type(list)=="table" and list or {}) do
        if #out>=O.MAX_CUSTOM then break end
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
O.NO_GROUPS="none"
function O.ValidGroups(textValue)
    if type(textValue)~="string" then return false end
    if textValue=="" or textValue==O.NO_GROUPS then return true end
    return not textValue:find("[^%w_]") and O.EncodeGroups(O.DecodeGroups(textValue))==textValue
end
-- Modelo a partir do perfil: orgCats gravado (0.31.0) ou, sem ele, a migração dos grupos próprios de orgGroups.
function O.ModelFromSettings(catsText,groupsText)
    if type(catsText)=="string" and catsText~="" then return O.DecodeModel(catsText),false end
    local m=O.EmptyModel()
    local migrated=false
    if type(groupsText)=="string" and groupsText~="" and groupsText~=O.NO_GROUPS then
        for _,g in ipairs(O.DecodeGroups(groupsText)) do
            if not O.LEGACY_GROUP_IDS[g.id] and not READY[g.id] then
                m.custom[#m.custom+1]={id=g.id,name=g.name,icon=g.icon,include={},plus={},minus={},query=g.query}
                migrated=true
            end
        end
    end
    return O.CleanModel(m),migrated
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
function O.DecodePageTargets(value)
    local out={}
    for _,f in ipairs(records(value)) do
        local id=tonumber(f[2])
        if validID(f[1]) and validItem(id) and O.ParseTabKey(f[3]) then
            out[f[1]]=out[f[1]] or {}; out[f[1]][id]=f[3]
        end
    end
    return out
end
function O.PreferredPage(cat,item,base,members)
    if not item.itemID or not cat.pageTargets then return end
    local direct=cat.pageTargets[base or ""]
    if direct and direct[item.itemID] then return direct[item.itemID] end
    for _,category in ipairs(cat.list or {}) do
        local targets=cat.pageTargets[category.id]
        if members[category.id] and targets and targets[item.itemID] then return targets[item.itemID] end
    end
end
function O.EncodePageTargets(targets)
    local lines={}
    for cat,list in pairs(targets or {}) do
        if validID(cat) then
            for id,key in pairs(list) do
                if validItem(id) and O.ParseTabKey(key) then lines[#lines+1]=cat.."\t"..id.."\t"..key end
            end
        end
    end
    table.sort(lines)
    return escape(table.concat(lines,"\n"))
end
-- Regra de uma aba (0.31.0) = { key, accept = { ids na ordem: a prioridade e a ordem dentro da aba }, misc = Diversos (só
-- sobras), dir = "asc" | "desc" }. Regras da 0.28.0 a 0.30.0 ({ group, dir }) migram aqui: grupo -> lista de uma
-- categoria (O.LEGACY_MAP); O.MISC -> Diversos.
O.MISC="diversos"
O.MISC_NAME="Diversos"
local function validKey(key) return type(key)=="string" and #key<=96 and not key:find("[%c\t]") and O.ParseTabKey(key)~=nil end
-- 0.33.0: nome e ícone da aba no jogo. name = "rec" (recomendado, das categorias; padrão, não gravado), "pers" (pName e pIcon
-- escolhidos) ou "game" (deixar o do jogo); orig = o nome e o ícone que a aba tinha antes da primeira troca pelo NerdWow.
-- Ícone: nome do arquivo de Interface\Icons ou fileID (número em texto).
O.TAB_NAME_MAX=16
O.NAME_MODES={rec=true,pers=true,game=true}
local function cleanIcon(value)
    if type(value)=="number" then value=tostring(math.floor(value)) end
    value=clean(value or "",O.MAX_ICON)
    return value and value:match("^[%w_\\]+$") and value or nil
end
local function cleanTabName(value)
    if type(value)~="string" then return nil end
    value=value:gsub("\"",""):match("^%s*(.-)%s*$")
    if value=="" or value:find("[%c\t]") then return nil end
    -- Corta em caracteres (UTF-8), não em bytes.
    local out,n={},0
    for ch in value:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n=n+1; if n>O.TAB_NAME_MAX then break end; out[#out+1]=ch end
    return table.concat(out)
end
O.CleanTabName=cleanTabName
-- Letras (caracteres UTF-8) de um texto.
function O.Letters(value) local n=0; for _ in tostring(value or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do n=n+1 end; return n end
function O.CleanTabs(list)
    local out,seen={},{}
    for _,r in ipairs(type(list)=="table" and list or {}) do
        if #out>=O.MAX_TABS then break end
        local key=type(r)=="table" and r.key
        if validKey(key) and not seen[key] then
            local accept,misc={},r.misc==true
            if r.accept then accept=cleanCats(r.accept)
            elseif r.group==O.MISC then misc=true
            elseif validID(r.group) then accept={O.LEGACY_MAP[r.group] or r.group} end
            if misc then accept={} end
            local dir=r.dir=="desc" and "desc" or "asc"
            local name=O.NAME_MODES[r.name] and r.name or "rec"
            local pName,pIcon=cleanTabName(r.pName),cleanIcon(r.pIcon)
            if name~="pers" then pName,pIcon=nil,nil end
            local origName,origIcon=cleanTabName(r.origName),cleanIcon(r.origIcon)
            if not origName then origIcon=nil end
            if #accept>0 or misc or dir=="desc" or name~="rec" or origName then
                seen[key]=true
                out[#out+1]={key=key,accept=accept,misc=misc,dir=dir,name=name,pName=pName,pIcon=pIcon,origName=origName,origIcon=origIcon}
            end
        end
    end
    return out
end
function O.EncodeTabs(list)
    local lines={}
    for _,r in ipairs(O.CleanTabs(list)) do
        local fields={r.key,table.concat(r.accept,","),r.dir,r.misc and "1" or "0"}
        -- 0.33.0: nome e ícone só quando diferem do padrão (o registro de 4 campos continua o mesmo).
        if r.name~="rec" or r.origName then
            for _,v in ipairs({r.name,r.pName or "",r.pIcon or "",r.origName or "",r.origIcon or ""}) do fields[#fields+1]=v end
        end
        lines[#lines+1]=table.concat(fields,"\t")
    end
    return escape(table.concat(lines,"\n"))
end
-- Registro de 3 campos = formato da 0.28.0 a 0.30.0 (chave, grupo, direção); de 4 = o atual.
function O.DecodeTabs(textValue)
    local list={}
    for _,f in ipairs(records(textValue)) do
        if #f==3 then list[#list+1]={key=f[1],group=f[2]~="" and f[2] or nil,dir=f[3]}
        else list[#list+1]={key=f[1],accept=catsFrom(f[2]),dir=f[3],misc=f[4]=="1",name=f[5],pName=f[6]~="" and f[6] or nil,
            pIcon=f[7]~="" and f[7] or nil,origName=f[8]~="" and f[8] or nil,origIcon=f[9]~="" and f[9] or nil} end
    end
    return O.CleanTabs(list)
end
-- Válido: o formato atual exato ou o antigo exato (o perfil gravado pela 0.28.0 a 0.30.0 continua válido e migra ao ser lido).
function O.ValidTabs(textValue)
    if type(textValue)~="string" then return false end
    if textValue=="" then return true end
    if textValue:find("[^%w_]") then return false end
    if O.EncodeTabs(O.DecodeTabs(textValue))==textValue then return true end
    local lines,seen={},{}
    for _,f in ipairs(records(textValue)) do
        if #f~=3 or not validKey(f[1]) or seen[f[1]] or not (f[2]=="" or validID(f[2])) or (f[3]~="asc" and f[3]~="desc") then return false end
        seen[f[1]]=true
        lines[#lines+1]=table.concat(f,"\t")
    end
    return #lines>0 and escape(table.concat(lines,"\n"))==textValue
end
function O.TabRule(list,key)
    for _,r in ipairs(list or {}) do if r.key==key then return r end end
    return {key=key,accept={},misc=false,dir="asc",name="rec"}
end
-- Troca a regra de uma aba e devolve a lista nova (aba sem categorias, sem Diversos e na direção padrão sai da lista).
-- rule = { accept, misc, dir } (campos ausentes mantêm o atual).
function O.SetTabRule(list,key,rule)
    local out,done={},false
    local function merged(old)
        local r={key=key,accept=old.accept or {},misc=old.misc==true,dir=old.dir or "asc",name=old.name or "rec",pName=old.pName,pIcon=old.pIcon,
            origName=old.origName,origIcon=old.origIcon}
        if rule.accept then r.accept=rule.accept end
        if rule.misc~=nil then r.misc=rule.misc==true end
        if rule.dir then r.dir=rule.dir end
        if rule.name then r.name=rule.name end
        if rule.pName~=nil then r.pName=rule.pName~=false and rule.pName or nil end
        if rule.pIcon~=nil then r.pIcon=rule.pIcon~=false and rule.pIcon or nil end
        if rule.origName~=nil then r.origName=rule.origName~=false and rule.origName or nil end
        if rule.origIcon~=nil then r.origIcon=rule.origIcon~=false and rule.origIcon or nil end
        if r.misc then r.accept={} end
        return r
    end
    for _,r in ipairs(list or {}) do
        if r.key==key then done=true; out[#out+1]=merged(r) else out[#out+1]=r end
    end
    if not done then out[#out+1]=merged({}) end
    return O.CleanTabs(out)
end

-- Nome e ícone recomendados (0.33.0, Tela 9: recName do mockup) --------------------------------------------------------
-- Das categorias na ordem da aba: os dois primeiros nomes ("Mineração e Ferraria") e "+N"; acima do limite, os nomes curtos;
-- ainda acima, o curto da primeira e "+N". Ícone da primeira categoria. Diversos: "Diversos" com o ponto de interrogação. Sem
-- categoria: o que a aba já tem no jogo.
O.MISC_ICON="INV_Misc_QuestionMark"
function O.IsQuestionIcon(icon)
    return tostring(icon)=="134400" or (type(icon)=="string" and icon:lower():find("questionmark",1,true)~=nil)
end
function O.TabDisplayIcon(rule,cat)
    if rule.pIcon and not O.IsQuestionIcon(rule.pIcon) then return rule.pIcon end
    for _,id in ipairs(rule.accept or {}) do
        local category=cat.byID[id]
        if category and category.icon and not O.IsQuestionIcon(category.icon) then return category.icon end
    end
    return "INV_Misc_Bag_10"
end
function O.RecommendedLook(rule,cat,game)
    game=game or {}
    if rule.misc then return {name=O.MISC_NAME,icon=O.MISC_ICON} end
    local cs={}
    for _,id in ipairs(rule.accept or {}) do local c=cat and cat.byID[id]; if c then cs[#cs+1]=c end end
    if #cs==0 then return {name=game.name,icon=game.icon} end
    local function short(c) return c.short or c.name end
    local two={cs[1],cs[2]}
    local extra=#cs>2 and (" +"..(#cs-2)) or ""
    local function join(fn) local n={}; for _,c in ipairs(two) do n[#n+1]=fn(c) end; return table.concat(n," e ")..extra end
    local tries={join(function(c) return c.name end),join(short),short(cs[1])..(#cs>1 and (" +"..(#cs-1)) or "")}
    local name
    for _,n in ipairs(tries) do if O.Letters(n)<=O.TAB_NAME_MAX then name=n; break end end
    return {name=name or cleanTabName(short(cs[1])),icon=cs[1].icon}
end
-- O nome e o ícone que o NerdWow quer para a aba (e mostra nas janelas dele): recomendado, personalizado ou o do jogo.
function O.WantedLook(rule,cat,game)
    game=game or {}
    if rule.name=="pers" then return {name=rule.pName or game.name,icon=rule.pIcon or game.icon} end
    if rule.name=="game" then return {name=game.name,icon=game.icon} end
    local r=O.RecommendedLook(rule,cat,game)
    return {name=r.name or game.name,icon=r.icon or game.icon}
end

-- Classificação ---------------------------------------------------------------------------------------------------------
-- Catálogo para o plano: as prontas (com a busca do Transmog compilada), as personalizadas, os donos das edições e a
-- tabela de coleta. vocab = vocabulário do motor de filtros; learned = tabela de coleta aprendida.
-- 0.34.0: manual = O.CleanOrder (ordem manual por categoria): cat.manual[catID][itemID] = posição.
function O.Catalog(model,vocab,learned,manual)
    model=O.CleanModel(model or O.EmptyModel())
    vocab=vocab or {chars={}}
    local cat={list={},ready={},custom={},byID={},owner={},minus={},keep={},order={},gather=O.GatherIndex(learned),model=model,manual={}}
    for id,list in pairs(O.CleanOrder(manual)) do
        local index={}
        for i,itemID in ipairs(list) do if itemID~=0 then index[itemID]=i end end
        cat.manual[id]=index
    end
    for i,c in ipairs(O.CATEGORIES) do
        local e={}
        for k,v in pairs(c) do e[k]=v end
        e.ready=true; e.index=i
        if c.query then e.tree,e.err=S().Parse(c.query,vocab) end
        cat.list[#cat.list+1]=e; cat.ready[#cat.ready+1]=e; cat.byID[e.id]=e
    end
    for _,c in ipairs(model.custom) do
        local e={id=c.id,name=c.name,short=c.name,icon=c.icon or "INV_Misc_Bag_10",color=c.color,custom=true,include=c.include,
            plus=c.plus,minusList=c.minus,query=c.query,index=#cat.list+1,includeSet={},minusSet={},expFrom=c.expFrom,expTo=c.expTo}
        for _,id in ipairs(c.include) do e.includeSet[id]=true end
        for _,id in ipairs(c.minus) do e.minusSet[id]=true end
        if c.query then e.tree,e.err=S().Parse(c.query,vocab) end
        cat.list[#cat.list+1]=e; cat.custom[#cat.custom+1]=e; cat.byID[e.id]=e
    end
    for _,c in ipairs(O.CATEGORIES) do
        local ed=model.edits[c.id]
        if ed then
            for _,id in ipairs(ed.plus) do cat.owner[id]=cat.owner[id] or c.id end
            cat.minus[c.id]={}
            for _,id in ipairs(ed.minus) do cat.minus[c.id][id]=true end
        end
    end
    for _,c in ipairs(model.custom) do for _,id in ipairs(c.plus) do cat.owner[id]=cat.owner[id] or c.id end end
    for _,id in ipairs(model.keep) do cat.keep[id]=true end
    for id,v in pairs(model.order) do cat.order[id]=v end
    return cat
end
local function readyMatch(c,item,holder)
    if c.query then
        if not c.tree then return false end
        return S().Match(c.tree,item,holder)
    end
    local cl,sc=item.classID,item.subclassID
    if c.classes and c.classes[cl] then return true end
    if cl==7 and c.trade and c.trade[sc] then return true end
    if cl==0 and c.consumable and c.consumable[sc] then return true end
    if c.prof and (cl==9 or cl==19) and S().Professions(cl,sc)[c.prof] then return true end
    return false
end
-- Categoria base do item (id) ou nil; nil e "pending" quando faltam dados para decidir.
function O.CategoryOf(cat,item,holder)
    if type(item)~="table" or item.pending then return nil,"pending" end
    local id=item.itemID
    if id and cat.owner[id] then return cat.owner[id] end
    local g=id and cat.gather[id]
    if g then
        if cat.minus[g] and cat.minus[g][id] then return nil end
        return g
    end
    for _,c in ipairs(cat.ready) do
        if not c.gather or c.trade or c.prof then
            local v=readyMatch(c,item,holder)
            if v==nil then return nil,"pending" end
            if v then
                if cat.minus[c.id] and id and cat.minus[c.id][id] then return nil end
                return c.id
            end
        end
    end
    return nil
end
-- Categorias de que o item é membro: a base e as personalizadas que a incluem, que têm o item posto ou cuja busca combina.
-- 0.34.0: personalizada com faixa de expansões (expFrom a expTo) só recebe, das incluídas e da busca, os itens da faixa; o
-- item posto nela entra sempre; item sem expansão fica fora de uma faixa.
function O.InRange(c,item)
    if not c.expFrom then return true end
    local e=type(item)=="table" and item.expansion
    return type(e)=="number" and e>=c.expFrom and e<=c.expTo
end
function O.Members(cat,base,item,holder)
    local set={}
    if base then set[base]=true end
    local id=type(item)=="table" and item.itemID
    for _,c in ipairs(cat.custom) do
        if not (id and c.minusSet[id]) then
            if base==c.id then set[c.id]=true
            elseif ((base and c.includeSet[base]) or (c.tree and type(item)=="table" and not item.pending and S().Match(c.tree,item,holder)==true)) and O.InRange(c,item) then set[c.id]=true end
        end
    end
    return set
end
-- 0.57.0 (Dev/Organização-dos-bancos.md, "Categoria sem aba"): de onde vem um item que está na categoria catID, para a
-- lista da categoria. base = categoria base do item (O.CategoryOf). Devolve o código e, para "include", a categoria
-- incluída de onde ele veio:
--   "put"     posto por você (edição da categoria pronta ou item da personalizada);
--   "include" veio de uma categoria incluída na personalizada;
--   "search"  a busca da personalizada o encontrou;
--   "game"    a regra da categoria do jogo (classe e subclasse, coleta ou coleção).
-- nil: categoria ou item desconhecidos.
function O.ItemOrigin(cat,catID,item,base)
    local c=type(cat)=="table" and cat.byID[catID]
    local id=type(item)=="table" and item.itemID
    if not c or not id then return nil end
    local edits=not c.custom and cat.model and cat.model.edits[catID]
    for _,x in ipairs(c.custom and c.plus or edits and edits.plus or {}) do if x==id then return "put" end end
    if not c.custom then return "game" end
    if base and base~=c.id and c.includeSet[base] then return "include",base end
    if c.tree then return "search" end
    return "put"
end
-- Posição da primeira categoria do item na lista de uma aba (nil = a aba não aceita).
local function bestIndex(index,cats)
    if not index or not cats then return nil end
    local best
    for id in pairs(cats) do local i=index[id]; if i and (not best or i<best) then best=i end end
    return best
end
O.BestIndex=bestIndex

-- Ordem dentro da aba -------------------------------------------------------------------------------------------------
-- Posição manual do item na categoria (a da personalizada; sem ela, a da base do item) ou nil.
function O.ManualIndex(cat,catID,item,base)
    local id=type(item)=="table" and item.itemID
    if not id or not cat or not cat.manual then return nil end
    -- A categoria com ordem própria usa só a dela; sem ela, a da base do item.
    local m=(catID and cat.manual[catID]) or (base and cat.manual[base])
    return m and m[id] or nil
end
local function pageIndices(cat,scope)
    if not scope.pageTabs then return nil end
    local tabs,rules={},{}
    for _,tab in pairs(scope.pageTabs) do tabs[#tabs+1]=tab; rules[#rules+1]=tab.rule end
    local indices={}
    for id in pairs(cat.manual or {}) do
        local byKey={}
        for i,page in ipairs(O.DrawingPages(tabs,rules,id,cat.order[id]==O.ORDER_WARBAND)) do byKey[page.key]=i end
        indices[id]=byKey
    end
    return indices
end
local function pagePosition(cat,indices,catID,item,base,tabKey)
    local position=O.ManualIndex(cat,catID,item,base)
    if not position or not indices or not tabKey then return position end
    local id=cat.manual[catID] and catID or base
    local page=indices[id] and indices[id][tabKey]
    local target=cat.pageTargets and cat.pageTargets[id] and cat.pageTargets[id][item.itemID]
    if page and (target==tabKey or (not target and math.ceil(position/O.PAGE_SLOTS)==page)) then
        return (position-1)%O.PAGE_SLOTS+1
    end
end
-- Membros de uma categoria em ordem (tela Categorias): ordem manual, depois O.Before. list = { { item, key, count } }.
function O.SortMembers(cat,catID,list,bases)
    table.sort(list,function(a,b)
        local ma=O.ManualIndex(cat,catID,a.item,bases and bases[a] or a.base) or math.huge
        local mb=O.ManualIndex(cat,catID,b.item,bases and bases[b] or b.base) or math.huge
        if ma~=mb then return ma<mb end
        return O.Before(a,b,"asc") end)
    return list
end
-- Nível: o do item (com bônus, para arma e armadura; o básico de C_Item.GetItemInfo para o resto) ou, sem ele, o exigido.
function O.Level(item)
    if type(item)~="table" then return 0 end
    if type(item.ilvl)=="number" and item.ilvl>0 then return item.ilvl end
    if type(item.baseLevel)=="number" and item.baseLevel>0 then return item.baseLevel end
    if type(item.reqLevel)=="number" and item.reqLevel>0 then return item.reqLevel end
    return 0
end
-- a, b = { item = dados, key = itemString, count }. Expansão, perícia (0.34.0: materiais de profissão; sem perícia depois),
-- nível, qualidade, nome, ID, itemString e quantidade (pilha cheia antes), para o resultado ser estável. "desc" inverte
-- expansão, perícia e nível. Sem expansão: no fim nas duas direções.
function O.Before(a,b,dir)
    local ia,ib=a.item or {},b.item or {}
    local ea,eb=ia.expansion,ib.expansion
    if (ea==nil)~=(eb==nil) then return eb==nil end
    if ea~=eb then if dir=="desc" then return ea>eb end; return ea<eb end
    local ka,kb=O.Skill(ia),O.Skill(ib)
    if (ka==nil)~=(kb==nil) then return kb==nil end
    if ka~=kb then if dir=="desc" then return ka>kb end; return ka<kb end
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
--   kind = "bank" | "warband" | "guild" (o banco principal), mode = "organize" | "stow",
--   containers = { { id (BagIndex ou aba da guilda), key (TabKey), label, slots = N, rowMajor = colunas ou nil,
--                    bank = "bank" | "warband" | "guild" (o banco da aba; nil = kind), bag = true nas bolsas,
--                    rule = { accept, misc, dir }, items = { [espaço] = { item, count, bound, untilEquip, locked } },
--                    perm = { view, deposit, withdraw = restantes (-1 = sem limite) } (só guilda) } },
--   catalog = O.Catalog(...), info = função(itemString) -> dados do item (stack = pilha máxima),
--   allowed = função(item, holder, origem, destino) -> o item pode ir para o contêiner de destino; nil = pode,
--   guildCats = { [id] = aba } categorias com aba na guilda do personagem (só nas visitas ao banco, com o organizador da
--               guilda ligado; aba = número da primeira aba da guilda que aceita, ou true),
--   guildMode = "tudo" | "depositar" (só na visita à guilda; 0.34.0),
-- }
-- 0.34.0: items[espaço].carry = true marca, nas bolsas, a pilha separada "a caminho da guilda" (só essas saem das bolsas na
-- visita à guilda; nenhuma outra pilha das bolsas é usada).
-- Com o banco do personagem e o Bando de Guerra abertos na mesma visita, as abas dos dois entram no mesmo escopo. As bolsas
-- entram sempre como último destino; no modo "stow" também como origem.
--
-- Regras (decisão do usuário de 14/12/2026, Roadmap 3.25):
--   1) item numa aba que aceita uma categoria dele não sai dela: só muda de posição dentro da aba;
--   2) a mesma categoria em duas abas: a segunda recebe só o que não coube na primeira (ordem dos bancos, depois das abas);
--   3) Diversos recebe só sobras (itens que nenhuma aba aceita, ou que não couberam) e nunca tira item de outra aba;
--   4) bancos compartilhados primeiro: para cada categoria, guilda e Bando de Guerra antes do banco do personagem (padrão
--      guilda, depois Bando de Guerra; O.ORDER_WARBAND inverte por categoria). O banco do personagem fica só com o vinculado
--      ao personagem (o jogo diz, pelo allowed), o que não coube nos compartilhados e o que o jogador marcou "fica comigo".
--      Nas visitas ao banco, o que tem a guilda como destino fica onde está, com o motivo "vai para a guilda";
--   5) o resto da cadeia da 0.29.0: Diversos do mesmo banco, a de outro banco aberto, as bolsas e, sem destino, fica com o
--      motivo. Aba sem regra não é organizada: o que está nela só sai para uma aba que aceita.
O.REASON={full="a aba de %s está cheia",fullShared="não coube no Bando de Guerra",refused="o Bando de Guerra não aceita (vinculado ao personagem)",
    bound="vinculado ao personagem",keep="fica comigo",guild="espera a guilda (longo prazo)",carryStay="sem espaço na guilda: fica nas bolsas",
    nocat="sem categoria",notab="nenhuma aba aceita %s",
    norule="aba sem regra",nomisc="sem aba de Diversos",miscfull="Diversos cheia",bagsfull="sem espaço nas bolsas",
    pending="sem dados do item ainda",withdraw="sem retiradas na aba da guilda",deposit="aba sem permissão de depósito"}
local function sameStack(a,b)
    if not (a and b and a.item==b.item and a.count==b.count) then return false end
    return (b.bound==nil or (a.bound==true)==(b.bound==true))
        and (b.untilEquip==nil or (a.untilEquip==true)==(b.untilEquip==true))
end
O.SameStack=sameStack
local function copyState(scope)
    local state={}
    local yield=scope.yield or function() end
    for ci,c in ipairs(scope.containers) do
        yield()
        state[ci]={}
        for slot,e in pairs(c.items or {}) do
            state[ci][slot]={item=e.item,count=e.count,bound=e.bound==true,untilEquip=e.untilEquip,carryCount=e.carryCount or e.carry and e.count}
        end
    end
    return state
end
O.CopyState=copyState
local function stackKey(item,bound,untilEquip)
    return tostring(item).."#"..(bound and "1" or "0")..(untilEquip and "u" or "")
end
O.StackKey=stackKey
local function keyOfStack(e)
    if not e.stackKey then e.stackKey=stackKey(e.item,e.bound,e.untilEquip) end
    return e.stackKey
end
local function stackLimit(item)
    return item and type(item.stack)=="number" and item.stack>0 and item.stack or nil
end
O.StackLimit=stackLimit
local NO_GUILD={alma=true,bando=true,bandoequipar=true,missao=true}

-- Abas elegíveis para as pilhas marcadas, antes de ler os espaços da guilda.
function O.DepositTabs(scope,yield)
    local tabs={}
    for _,from in ipairs(scope.containers) do
        if from.bag then
            for slot,e in pairs(from.items) do
                yield()
                if e.carry then
                    local item=scope.info(e.item) or {pending=true}
                    local holder={kind="char",place="bags",tab=from.tab,bound=e.bound,slot=slot}
                    local base,why=O.CategoryOf(scope.catalog,item,holder)
                    if why~="pending" and not item.pending then
                        local members=O.Members(scope.catalog,base,item,holder)
                        for _,to in ipairs(scope.containers) do
                            if to.guild and to.perm.deposit and not to.rule.misc and scope.allowed(item,holder,from,to) then
                                for _,id in ipairs(to.rule.accept or {}) do
                                    if members[id] then tabs[to.id]=true; break end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return tabs
end

-- Plano aditivo: os espaços existentes nunca viram origens. Os alvos descrevem
-- só espaços alterados; esvaziar uma origem também entra na conferência.
local function placement(scope,mode)
    local plan={kind=scope.kind,mode=mode,guildMode=scope.guildMode,targets={},fixed={},cleared={},steps={},tabs={},blocked={},notes={},
        stays={},stranded={},evicted={},stackList={},counts={kept=0,leftovers=0,guild=0,carry=0,carryStay=0,held=0},
        catalog=scope.catalog,count={merge=0,move=0,split=0},carry={},rest={}}
    local state=copyState(scope)
    local yield=scope.yield or function() end
    local order={}
    for ci,c in ipairs(scope.containers) do
        plan.targets[ci]={}; plan.fixed[ci]={}; plan.cleared[ci]={}
        for slot in pairs(c.items or {}) do yield(); plan.fixed[ci][slot]=true end
        order[ci]=O.FillOrder(scope.kind,c.slots or 0,c.rowMajor)
    end
    local function place(s,amount,destinations,canUse,manual)
        local source=state[s.ci][s.slot]
        if not source then return 0 end
        local limit=stackLimit(s.item)
        local key=stackKey(source.item,source.bound,source.untilEquip)
        local left=amount
        local function transfer(ci,slot,existing,n)
            local step={type=existing and "merge" or "move",from={ci=s.ci,slot=s.slot},to={ci=ci,slot=slot},
                item=source.item,name=s.item.name,count=n,split=n<source.count,carry=mode=="carry",marked=s.carry==true,guildTab=s.guildTab}
            plan.steps[#plan.steps+1]=step
            plan.count[step.type]=plan.count[step.type]+1
            if step.split then plan.count.split=plan.count.split+1 end
            O.Apply(state,step,scope)
            local remaining=state[s.ci][s.slot]
            plan.targets[s.ci][s.slot]=remaining and {item=remaining.item,count=remaining.count,bound=remaining.bound,untilEquip=remaining.untilEquip}
            plan.cleared[s.ci][s.slot]=not remaining or nil
            plan.fixed[s.ci][s.slot]=nil
            local dest=state[ci][slot]
            plan.targets[ci][slot]={item=dest.item,count=dest.count,bound=dest.bound,untilEquip=dest.untilEquip}
            left=left-n
        end
        if limit then
            for _,ci in ipairs(destinations) do
                for _,slot in ipairs(order[ci]) do
                    yield()
                    local e=state[ci][slot]
                    if left>0 and e and e.count<limit and stackKey(e.item,e.bound,e.untilEquip)==key and canUse(ci,slot) then
                        transfer(ci,slot,true,math.min(left,limit-e.count))
                    end
                end
            end
        end
        for _,ci in ipairs(destinations) do
            local slots=order[ci]
            local start=manual and manual(ci) or 1
            for offset=0,#slots-1 do
                if left==0 then break end
                yield()
                local slot=slots[((start-1+offset)%#slots)+1]
                if not state[ci][slot] and canUse(ci,slot) then transfer(ci,slot,false,math.min(left,limit or left)) end
            end
        end
        if left==0 and amount>0 then plan.steps[#plan.steps].tripComplete=true end
        return amount-left
    end
    local function finish()
        plan.moves=#plan.steps
        plan.merges=plan.count.merge
        plan.done=plan.moves==0
        plan.freeAfter=0
        for ci,c in ipairs(scope.containers) do
            if (mode=="carry" and c.bag) or (mode~="carry" and c.guild) then
                for slot=1,c.slots or 0 do
                    yield()
                    if not state[ci][slot] then plan.freeAfter=plan.freeAfter+1 end
                end
            end
        end
        return plan
    end
    return plan,place,finish
end

local function depositPlan(scope)
    local plan,place,finish=placement(scope,scope.mode)
    local cat=scope.catalog or O.Catalog()
    local indices=pageIndices(cat,scope)
    plan.catalog=cat
    local yield=scope.yield or function() end
    local sources={}
    for ci,c in ipairs(scope.containers) do
        if c.bag then
            for slot,e in pairs(c.items or {}) do
                yield()
                if e.carry or scope.mode=="stow" then
                    local item=scope.info and scope.info(e.item) or {pending=true}
                    local holder={kind="char",place="bags",tab=c.tab,bound=e.bound,untilEquip=e.untilEquip,slot=slot}
                    local base,why=O.CategoryOf(cat,item,holder)
                    local members=why~="pending" and not item.pending and O.Members(cat,base,item,holder) or {}
                    local count=scope.mode~="stow" and e.carry and (e.carryCount or e.count) or e.count
                    local s={ci=ci,slot=slot,key=e.item,item=item,count=count,
                        carry=e.carry,base=base,targets={},ranks={},categories={}}
                    for to,d in ipairs(scope.containers) do
                        local rule=d.rule or {}
                        if (d.guild or d.bank=="guild") and (not d.perm or d.perm.deposit~=false) and not rule.misc
                            and (not scope.allowed or scope.allowed(item,holder,c,d)) then
                            for rank,id in ipairs(rule.accept or {}) do
                                if members[id] then
                                    s.targets[#s.targets+1]=to; s.ranks[to]=rank; s.categories[to]=id
                                    break
                                end
                            end
                        end
                    end
                    local preference=O.PreferredPage(cat,item,base,members)
                    if preference then
                        for index,to in ipairs(s.targets) do
                            if scope.containers[to].key==preference then table.remove(s.targets,index); table.insert(s.targets,1,to); break end
                        end
                    end
                    sources[#sources+1]=s
                end
            end
        elseif c.guild or c.bank=="guild" then
            local occupied=0
            for _ in pairs(c.items or {}) do yield(); occupied=occupied+1 end
            plan.counts.held=plan.counts.held+occupied
            plan.tabs[#plan.tabs+1]={ci=ci,key=c.key,label=c.label,bank="guild",slots=c.slots,stacks=occupied,accept={}}
        end
    end
    table.sort(sources,function(a,b)
        local ac,bc=a.targets[1] or math.huge,b.targets[1] or math.huge
        if ac~=bc then return ac<bc end
        local ar,br=a.ranks[ac] or 0,b.ranks[bc] or 0
        if ar~=br then return ar<br end
        local ap=O.ManualIndex(cat,a.categories[ac],a.item,a.base) or math.huge
        local bp=O.ManualIndex(cat,b.categories[bc],b.item,b.base) or math.huge
        if ap~=bp then return ap<bp end
        local dir=(scope.containers[ac] and scope.containers[ac].rule or {}).dir
        if O.Before(a,b,dir) then return true end
        if O.Before(b,a,dir) then return false end
        if a.ci~=b.ci then return a.ci<b.ci end
        return a.slot<b.slot
    end)
    for _,s in ipairs(sources) do
        yield()
        local first=#plan.steps+1
        local moved=place(s,s.count,s.targets,function() return true end,function(ci)
            local pinned=pagePosition(cat,indices,s.categories[ci],s.item,s.base,scope.containers[ci].key)
            if pinned then return pinned end
            local last=0
            for _,index in pairs(cat.manual[s.categories[ci]] or cat.manual[s.base] or {}) do last=math.max(last,index) end
            local slots=scope.containers[ci].slots or 0
            return last<slots and last+1 or 1
        end)
        local byTab={}
        for i=first,#plan.steps do
            local step=plan.steps[i]
            local ci=step.to.ci
            if not byTab[ci] then
                local entry={ci=s.ci,slot=s.slot,key=s.key,item=s.item,dest=ci,count=0}
                byTab[ci]=entry
                plan.stackList[#plan.stackList+1]=entry
            end
            byTab[ci].count=byTab[ci].count+step.count
        end
        if s.carry then
            local name=moved==s.count and "carry" or "carryStay"
            plan.counts[name]=plan.counts[name]+1
            if moved<s.count then plan.stays[#plan.stays+1]={stack=s,reason=O.REASON.carryStay} end
        end
    end
    return finish()
end

local function sortInSlices(list,before,yield)
    if not yield or #list<=64 then table.sort(list,before); return end
    local buffer={}
    local width=1
    while width<#list do
        for start=1,#list,2*width do
            local middle=math.min(start+width-1,#list)
            local last=math.min(start+2*width-1,#list)
            local left,right=start,middle+1
            for i=start,last do
                if i%16==0 then yield() end
                if left<=middle and (right>last or not before(list[right],list[left])) then
                    buffer[i]=list[left]; left=left+1
                else
                    buffer[i]=list[right]; right=right+1
                end
            end
        end
        for i=1,#list do if i%32==0 then yield() end; list[i]=buffer[i] end
        width=width*2
    end
end

function O.Plan(scope)
    if scope.mode=="deposit" or scope.guildMode=="depositar" then return depositPlan(scope) end
    local plan={kind=scope.kind,mode=scope.mode or "organize",targets={},fixed={},tabs={},evicted={},stranded={},stays={},toGuild={},
        pending=0,stacks=0,blocked={},notes={},counts={kept=0,leftovers=0,guild=0,moved=0,carry=0,carryStay=0,held=0},guildMode=scope.guildMode}
    local containers=scope.containers or {}
    local info=scope.info or function() return {pending=true} end
    -- 0.30.0: ponto de pausa para preparar o plano em vários quadros (a integração roda O.Plan numa corrotina com orçamento
    -- por quadro); sem ele, roda direto.
    local yield=scope.yield or function() end
    local cat=scope.catalog or O.Catalog()
    local indices=pageIndices(cat,scope)
    plan.catalog=cat
    local function bankOf(ci) local c=containers[ci]; return c.bag and "bags" or c.bank or scope.kind end
    -- Abas com categorias (o índice de cada categoria na lista), de Diversos e bolsas.
    local ruled,miscTabs,bags,isMisc,acceptIndex,acceptList={},{},{},{},{},{}
    for ci,c in ipairs(containers) do
        plan.targets[ci]={}; plan.fixed[ci]={}
        local rule=c.rule or {}
        if c.bag then bags[#bags+1]=ci
        else
            local list,index={},{}
            for _,id in ipairs(rule.accept or {}) do if cat.byID[id] and not index[id] then list[#list+1]=id; index[id]=#list end end
            if rule.misc or #list>0 then
                if c.perm and c.perm.deposit==false then
                    plan.blocked[#plan.blocked+1]={ci=ci,reason="deposit",text=(c.label or "aba")..": sem permissão de depósito"}
                elseif rule.misc then isMisc[ci]=true; miscTabs[#miscTabs+1]=ci
                else acceptIndex[ci]=index; acceptList[ci]=list; ruled[#ruled+1]=ci end
            end
        end
    end
    local function allow(s,ci)
        if not scope.allowed then return true end
        return scope.allowed(s.item,s.holder,containers[s.ci],containers[ci])~=false
    end
    -- Ordem dos bancos para o item: compartilhados primeiro (guilda e Bando de Guerra pela categoria), o do personagem por
    -- último; "fica comigo" põe o banco do personagem na frente.
    local function rank(bank,s)
        if bank=="bank" then return s.keep and 0 or 3 end
        local warbandFirst=s.base~=nil and cat.order[s.base]==O.ORDER_WARBAND
        if bank=="guild" then return warbandFirst and 2 or 1 end
        return warbandFirst and 1 or 2
    end
    local function catName(id) local c=id and cat.byID[id]; return c and c.name or "?" end
    -- Cada pilha: categoria base, categorias de que é membro e as abas que a aceitam, na ordem dos bancos.
    local stacks={}
    for ci,c in ipairs(containers) do
        yield()
        for slot,e in pairs(c.items or {}) do
            -- 0.31.0: pausa por pilha (a primeira leitura dos dados de um item pode custar; o ponto de pausa só cede quando a
            -- fatia passa do orçamento).
            yield()
            local item=info(e.item) or {pending=true}
            local bank=bankOf(ci)
            local holder={kind=bank=="warband" and "warband" or bank=="guild" and "guild" or "char",
                place=c.bag and "bags" or bank,tab=c.tab or 1,bound=e.bound,untilEquip=e.untilEquip,slot=slot}
            local base,why=O.CategoryOf(cat,item,holder)
            if why=="pending" then item={pending=true,itemID=item.itemID,name=item.name} end
            local count=e.count or 1
            if c.bag and e.carry and scope.kind=="guild" and scope.mode~="stow" then count=e.carryCount or count end
            local s={ci=ci,slot=slot,key=e.item,count=count,item=item,base=base,bag=c.bag,bound=e.bound==true,holder=holder,reasons={}}
            -- 0.34.0: levada nas bolsas para a guilda (só na visita à guilda) e, em "Só depositar", o que já está na guilda.
            s.carry=c.bag and e.carry==true and scope.kind=="guild" or nil
            s.held=(scope.mode=="deposit" or scope.guildMode=="depositar") and not c.bag and bank=="guild" or nil
            s.skey=stackKey(s.key,s.bound,holder.untilEquip)
            s.cats=item.pending and {} or O.Members(cat,base,item,holder)
            s.keep=item.itemID~=nil and cat.keep[item.itemID]==true
            plan.stacks=plan.stacks+1
            if item.pending then plan.pending=plan.pending+1 end
            stacks[#stacks+1]=s
        end
    end
    sortInSlices(stacks,function(a,b) if a.ci~=b.ci then return a.ci<b.ci end; return a.slot<b.slot end,yield)
    -- O que não muda de uma passada para outra.
    for _,s in ipairs(stacks) do
        yield()
        s.here=bestIndex(acceptIndex[s.ci],s.cats)
        s.foreign=acceptIndex[s.ci]~=nil and not s.here
        s.cands={}
        if not s.item.pending then
            for _,ci in ipairs(ruled) do
                if bestIndex(acceptIndex[ci],s.cats) then
                    if allow(s,ci) then s.cands[#s.cands+1]=ci
                    elseif bankOf(ci)=="warband" then s.refusedShared=true end
                end
            end
            table.sort(s.cands,function(a,b)
                local ra,rb=rank(bankOf(a),s),rank(bankOf(b),s)
                if ra~=rb then return ra<rb end
                return a<b end)
            local preference=O.PreferredPage(cat,s.item,s.base,s.cats)
            local pageTab=preference and scope.pageTabs and scope.pageTabs[preference]
            if pageTab then
                local accepts=false
                for _,id in ipairs(pageTab.rule and pageTab.rule.accept or {}) do if s.cats[id] then accepts=true; break end end
                if not accepts then pageTab=nil end
            end
            if preference then
                for index,ci in ipairs(s.cands) do
                    if containers[ci].key==preference then s.pageDest=ci; table.remove(s.cands,index); table.insert(s.cands,1,ci); break end
                end
            end
            if scope.guildCats and not s.keep and not NO_GUILD[S().Bind(s.item,s.holder) or ""] then
                local has=false
                for id in pairs(s.cats) do
                    local tab=scope.guildCats[id]
                    if tab then has=true; if type(tab)=="number" and (not s.guildTab or tab<s.guildTab) then s.guildTab=tab end end
                end
                local best=s.cands[1]
                s.guildFirst=has and (not best or rank("guild",s)<rank(bankOf(best),s))
                if s.pageDest then s.guildFirst=false
                elseif pageTab and pageTab.kind=="guild" and has then
                    s.guildFirst=true; s.guildTab=pageTab.tab
                end
            end
            if pageTab and not s.pageDest and not pageTab.live and not (s.guildFirst and pageTab.kind=="guild") then
                s.pageOtherVisit=pageTab
            end
            -- Banco do personagem: os compartilhados que vêm antes dele.
            s.shared={}
            for _,ci in ipairs(s.cands) do
                if rank(bankOf(ci),s)<rank("bank",s) then s.shared[#s.shared+1]=ci end
                if bankOf(ci)~="bank" then s.sharedAny=true end
            end
        end
    end
    -- Desejadas de uma lista de pilhas: juntas por item e vínculo (cheias + o resto), na ordem da aba.
    local maxOf=stackLimit
    local function desired(list,dir,keyOf,tabKey)
        local totals,order={},{}
        for _,s in ipairs(list) do
            local t=totals[s.skey]
            if not t then t={key=s.key,skey=s.skey,bound=s.bound,item=s.item,count=0,stacks={},sample=s}; totals[s.skey]=t; order[#order+1]=t end
            t.count=t.count+s.count; t.stacks[#t.stacks+1]=s
        end
        local out={}
        for _,t in ipairs(order) do
            yield()
            local max=maxOf(t.item)
            local rank_,cid=keyOf(t.sample)
            -- 0.34.0: ordem manual da categoria (a da aba; sem ela, a da base do item).
            local man=pagePosition(cat,indices,cid,t.item,t.sample.base,tabKey) or math.huge
            if not max then
                for _,s in ipairs(t.stacks) do out[#out+1]={key=t.key,skey=t.skey,bound=t.bound,item=t.item,count=s.count,sample=s,rank=rank_,man=man} end
            else
                for _=1,math.floor(t.count/max) do out[#out+1]={key=t.key,skey=t.skey,bound=t.bound,item=t.item,count=max,sample=t.sample,rank=rank_,man=man} end
                if t.count%max>0 then out[#out+1]={key=t.key,skey=t.skey,bound=t.bound,item=t.item,count=t.count%max,sample=t.sample,rank=rank_,man=man} end
            end
        end
        sortInSlices(out,function(a,b)
            if a.rank~=b.rank then return a.rank<b.rank end
            if a.man~=b.man then return a.man<b.man end
            return O.Before(a,b,dir) end,yield)
        return out
    end
    -- Carga de cada aba em espaços desejados (pilhas do mesmo item se juntam).
    local load,fixedCount
    local function slotsFor(n,max) if not max then return n end; return math.ceil(n/max) end
    local function need(ci,s)
        local max=maxOf(s.item)
        if not max then return 1 end
        local t=load[ci].tot[s.skey]
        local cur=t or 0
        return slotsFor(cur+s.count,max)-slotsFor(cur,max)
    end
    local function capacity(ci) return (containers[ci].slots or 0)-(fixedCount[ci] or 0) end
    local function fits(ci,s) return load[ci].used+need(ci,s)<=capacity(ci) end
    local function put(ci,s)
        load[ci].used=load[ci].used+need(ci,s)
        load[ci].tot[s.skey]=(load[ci].tot[s.skey] or 0)+s.count
        s.dest=ci
    end
    local function take(ci,s)
        local max=maxOf(s.item)
        local cur=load[ci].tot[s.skey] or 0
        load[ci].used=load[ci].used-(max and (slotsFor(cur,max)-slotsFor(cur-s.count,max)) or 1)
        load[ci].tot[s.skey]=cur-s.count
        s.dest=nil
    end
    local function stay(s,reason) s.stayReason=reason end
    local bagTargets
    -- Passadas: quem fica "sem destino" passa a ocupar o espaço onde está, e a conta recomeça até nenhuma pilha nova ficar
    -- sem destino.
    for _=1,40 do
        yield()
        local strandedBefore=0
        for _,s in ipairs(stacks) do if s.stranded then strandedBefore=strandedBefore+1 end end
        -- Situação de cada pilha nesta passada.
        local hard,soft,evict={},{},{}
        for _,s in ipairs(stacks) do
            yield()
            s.dest,s.home,s.soft,s.toGuild,s.stayReason,s.toBags,s.inMisc,s.miscTry=nil,nil,nil,nil,nil,nil,nil,nil
            if not s.stranded then s.fixed=nil; s.reasons={} end
            local c=containers[s.ci]
            local bank=bankOf(s.ci)
            if s.stranded then -- fica, com os motivos já dados
            elseif s.item.pending then
                s.fixed=true
                if s.foreign then s.reasons={O.REASON.pending}; s.stranded=true end
            elseif s.carry then
                -- 0.34.0: levada nas bolsas para a guilda: vai para a aba que aceita, já em ordem; sem espaço, fica nas bolsas.
                if #s.cands>0 then hard[#hard+1]=s else s.fixed=true; stay(s,O.REASON.carryStay) end
            elseif c.bag and plan.mode~="stow" then s.fixed=true
            elseif c.perm and c.perm.withdraw==0 and (not s.here or (s.pageDest and s.pageDest~=s.ci)) and not isMisc[s.ci] then
                s.fixed=true; s.noWithdraw=true
                if s.foreign then s.reasons={O.REASON.withdraw}; s.stranded=true end
            elseif s.held then s.fixed=true
            elseif s.pageOtherVisit then
                s.fixed=true; stay(s,"Aba escolhida: "..(s.pageOtherVisit.gameName or s.pageOtherVisit.label).." · outra visita; transporte necessário.")
            elseif s.guildFirst then
                -- 0.34.0: espera a guilda no mesmo espaço (não é reordenada nem vai para o Bando de Guerra): de propósito.
                s.fixed=true; s.toGuild=true; stay(s,O.REASON.guild)
            elseif s.pageDest and s.here then
                -- Uma transferência expressa entre páginas pode sair de uma aba que aceita o item.
                -- Se o destino encher, a pilha permanece na aba válida atual.
                s.home=s.ci
                if s.pageDest~=s.ci then s.soft=true; s.softCands={s.pageDest}; soft[#soft+1]=s end
            elseif s.here then
                -- Numa aba que aceita uma categoria dele: não sai dela, salvo para o compartilhado (banco do personagem).
                s.home=s.ci
                if bank=="bank" then
                    if #s.shared>0 then s.soft=true; s.softCands=s.shared; soft[#soft+1]=s
                    elseif s.keep and s.sharedAny then stay(s,O.REASON.keep)
                    elseif s.refusedShared then stay(s,O.REASON.bound) end
                end
            elseif isMisc[s.ci] then
                -- Em Diversos: sai para uma aba que aceita, se couber; senão fica (sobra).
                s.home=s.ci; s.inMisc=true
                if #s.cands>0 then s.soft=true; s.softCands=s.cands; soft[#soft+1]=s
                elseif s.base then stay(s,string.format(O.REASON.notab,catName(s.base))) end
            elseif #s.cands>0 then hard[#hard+1]=s
            elseif s.foreign then
                evict[#evict+1]=s
                s.reasons[#s.reasons+1]=s.refusedShared and O.REASON.refused or s.base and string.format(O.REASON.notab,catName(s.base)) or O.REASON.nocat
            else
                s.fixed=true
                if not c.bag then stay(s,s.base and string.format(O.REASON.notab,catName(s.base)) or O.REASON.nocat)
                elseif s.refusedShared then stay(s,O.REASON.refused) end
            end
        end
        fixedCount={}
        for _,s in ipairs(stacks) do
            if s.fixed and s.slot<=(containers[s.ci].slots or 0) then fixedCount[s.ci]=(fixedCount[s.ci] or 0)+1 end
        end
        load={}
        for ci in ipairs(containers) do load[ci]={used=0,tot={}} end
        for _,s in ipairs(stacks) do if s.home and not s.fixed then put(s.home,s) end end
        -- Movimentos: quem está fora do lugar procura as abas que aceitam, na ordem; quem está no banco do personagem ou em
        -- Diversos sai se couber no destino (liberando o lugar para os outros). Repete até ninguém mais mudar.
        for _=1,1000 do
            yield()
            local changed=false
            for _,s in ipairs(hard) do
                yield()
                if not s.dest then
                    for _,ci in ipairs(s.cands) do if fits(ci,s) then put(ci,s); changed=true; break end end
                end
            end
            for _,s in ipairs(soft) do
                yield()
                if s.dest==s.home then
                    for _,ci in ipairs(s.softCands) do
                        if ci~=s.home and fits(ci,s) then take(s.home,s); put(ci,s); changed=true; break end
                    end
                end
            end
            if not changed then break end
        end
        for _,s in ipairs(soft) do
            if s.dest==s.home then
                if s.inMisc then stay(s,string.format(O.REASON.full,catName(s.base)))
                else stay(s,O.REASON.fullShared) end
            end
        end
        for _,s in ipairs(hard) do
            if not s.dest then
                local why=string.format(O.REASON.full,catName(s.base))
                if s.foreign then evict[#evict+1]=s; s.reasons[#s.reasons+1]=why
                else
                    s.fixed=true
                    if s.carry then stay(s,O.REASON.carryStay) elseif not s.bag then stay(s,why) end
                    fixedCount[s.ci]=(fixedCount[s.ci] or 0)+1
                end
            end
        end
        -- Sobras (Diversos): o mesmo banco primeiro, depois a de outro banco aberto; nunca tira item de outra aba. Na ordem de
        -- O.Before (como a 0.29.0): com pouco espaço, sobra para as bolsas o fim da ordem, não o que estava por último na aba.
        sortInSlices(evict,function(a,b)
            if O.Before(a,b,"asc") then return true end
            if O.Before(b,a,"asc") then return false end
            if a.ci~=b.ci then return a.ci<b.ci end
            return a.slot<b.slot end,yield)
        for _,s in ipairs(evict) do
            yield()
            local order={}
            for _,ci in ipairs(miscTabs) do if bankOf(ci)==bankOf(s.ci) then order[#order+1]=ci end end
            for _,ci in ipairs(miscTabs) do if bankOf(ci)~=bankOf(s.ci) then order[#order+1]=ci end end
            local refused=false
            for _,ci in ipairs(order) do
                if not s.dest and fits(ci,s) then
                    if allow(s,ci) then put(ci,s) else refused=true end
                end
            end
            if not s.dest then
                s.reasons[#s.reasons+1]=#miscTabs==0 and O.REASON.nomisc or refused and O.REASON.refused or O.REASON.miscfull
                s.toBags=true
            end
        end
        -- Bolsas: espaços vazios (a de reagentes só para reagentes); sem espaço: fica, com o motivo.
        local bagLeft,bagRoom={},{}
        for _,ci in ipairs(bags) do
            local c=containers[ci]
            for slot=1,c.slots or 0 do
                local e=c.items and c.items[slot]
                if not e then bagLeft[#bagLeft+1]={ci=ci,slot=slot,reagent=c.reagent==true or c.id==5}
                else
                    local key=stackKey(e.item,e.bound,e.untilEquip)
                    bagRoom[key]=bagRoom[key] or {}
                    local partial={ci=ci,slot=slot,item=e.item,count=e.count,bound=e.bound,untilEquip=e.untilEquip}
                    bagRoom[key][#bagRoom[key]+1]=partial
                end
            end
        end
        local toBags={}
        for _,s in ipairs(stacks) do if s.toBags then toBags[#toBags+1]=s end end
        bagTargets={}
        for _,d in ipairs(desired(toBags,"asc",function() return 0 end)) do
            local reagent=d.item.reagent==true or d.item.classID==7
            local left=d.count
            local limit=maxOf(d.item)
            for _,target in ipairs(bagRoom[d.skey] or {}) do
                if limit and target.count<limit and left>0 then
                    local amount=math.min(left,limit-target.count)
                    if not target.changed then bagTargets[#bagTargets+1]=target; target.changed=true end
                    target.count=target.count+amount
                    left=left-amount
                end
            end
            local pick
            for i,b in ipairs(bagLeft) do if not pick and (not b.reagent or reagent) then pick=i end end
            if pick and left>0 then
                local b=table.remove(bagLeft,pick)
                bagTargets[#bagTargets+1]={ci=b.ci,slot=b.slot,item=d.key,count=left,bound=d.bound,untilEquip=d.sample.holder.untilEquip}
                left=0
            end
            if left==0 then
                for _,s in ipairs(toBags) do if s.skey==d.skey then s.toBag=true end end
            else
                for _,s in ipairs(toBags) do if s.skey==d.skey and not s.stranded then s.reasons[#s.reasons+1]=O.REASON.bagsfull; s.stranded=true end end
            end
        end
        for _,s in ipairs(stacks) do if s.stranded then s.fixed=true; s.toBags=nil; s.dest=nil end end
        local strandedNow=0
        for _,s in ipairs(stacks) do if s.stranded then strandedNow=strandedNow+1 end end
        if strandedNow==strandedBefore then break end
    end
    for _,s in ipairs(stacks) do if s.fixed then plan.fixed[s.ci][s.slot]=true end end
    -- Alvos: em cada aba, por coluna, nos espaços que não são de pilha que fica. Ordem: a categoria (na ordem da aba; em
    -- Diversos, a do catálogo), depois expansão, nível, qualidade e nome (O.Before).
    local function fill(ci,list,keyOf)
        local c=containers[ci]
        local slots=O.FillOrder(scope.kind,c.slots or 0,c.rowMajor)
        local rows=c.rowMajor and math.ceil(#slots/c.rowMajor) or O.ROWS[scope.kind] or 7
        local cursor,start,rank,last=1,1,nil,0
        local used=plan.targets[ci]
        local lastByRank={}
        if indices then for _,want in ipairs(list) do if want.man<math.huge then lastByRank[want.rank]=math.max(lastByRank[want.rank] or 0,want.man) end end end
        for _,want in ipairs(list) do
            yield()
            if rank~=want.rank then
                rank=want.rank
                local _,cid=keyOf(want.sample)
                local drawing=cat.manual[cid] or cat.manual[want.sample.base]
                last=0
                if indices then
                    last=lastByRank[rank] or 0
                    if last>0 then start=math.ceil((cursor-1)/rows)*rows+1 end
                elseif drawing then
                    start=math.ceil((cursor-1)/rows)*rows+1
                    for _,pos in pairs(drawing) do last=math.max(last,pos) end
                end
            end
            local target=cursor
            if last>0 then target=math.max(cursor,start+(want.man==math.huge and last or want.man-1)) end
            -- Se a aba acabar, aproveita os vazios anteriores sem perder pilhas que cabem.
            for offset=0,#slots-1 do
                local k=((target>#slots and 1 or target)-1+offset)%#slots+1
                local slot=slots[k]
                if not plan.fixed[ci][slot] and not used[slot] then
                    used[slot]={item=want.key,count=want.count,bound=want.bound,untilEquip=want.sample.holder.untilEquip==true}
                    cursor=k+1
                    break
                end
            end
        end
        return #list
    end
    local byDest={}
    for _,s in ipairs(stacks) do if s.dest then byDest[s.dest]=byDest[s.dest] or {}; table.insert(byDest[s.dest],s) end end
    for ci,c in ipairs(containers) do
        if acceptIndex[ci] or isMisc[ci] then
            yield()
            local dir=(c.rule or {}).dir or "asc"
            local keyOf=isMisc[ci] and function(s) local b=s.base and cat.byID[s.base]; return b and b.index or 999,s.base end
                or function(s) local i=bestIndex(acceptIndex[ci],s.cats); return i or 999,i and acceptList[ci][i] end
            local n=fill(ci,desired(byDest[ci] or {},dir,keyOf,c.key),keyOf)
            local accept={}
            for i,id in ipairs(acceptList[ci] or {}) do accept[i]=cat.byID[id] end
            plan.tabs[#plan.tabs+1]={ci=ci,key=c.key,label=c.label,accept=accept,misc=isMisc[ci]==true,dir=dir,stacks=n,slots=c.slots or 0,bank=bankOf(ci)}
        end
    end
    for _,t in ipairs(bagTargets or {}) do plan.targets[t.ci][t.slot]={item=t.item,count=t.count,bound=t.bound,untilEquip=t.untilEquip} end
    -- Contas e listas para a tela, o autoteste e o sentinela.
    for _,s in ipairs(stacks) do
        yield()
        if s.toGuild then
            plan.counts.guild=plan.counts.guild+1
            if s.item.reagent==true or s.item.classID==7 then plan.counts.reagents=(plan.counts.reagents or 0)+1 end
            plan.toGuild[#plan.toGuild+1]=s
        elseif s.here and s.dest==s.ci then plan.counts.kept=plan.counts.kept+1 end
        if s.carry then if s.dest then plan.counts.carry=plan.counts.carry+1 else plan.counts.carryStay=plan.counts.carryStay+1 end end
        if s.held then plan.counts.held=plan.counts.held+1 end
        if s.dest and isMisc[s.dest] then plan.counts.leftovers=plan.counts.leftovers+1 end
        if s.dest and s.dest~=s.ci then plan.counts.moved=plan.counts.moved+1 end
        if s.stayReason then plan.stays[#plan.stays+1]={stack=s,reason=s.stayReason} end
        if s.stranded then plan.stranded[#plan.stranded+1]={stack=s,reasons=s.reasons}
        elseif (s.dest or s.toBag) and s.dest~=s.ci and not s.bag and (s.foreign or not (acceptIndex[s.ci] or isMisc[s.ci])) then
            local ci=s.dest
            local c=ci and containers[ci]
            local kind=s.toBag and "bags" or (ci and isMisc[ci] and "misc") or "tab"
            plan.evicted[#plan.evicted+1]={stack=s,to=kind,label=c and c.label or nil,bank=ci and bankOf(ci),reasons=s.reasons}
        end
    end
    plan.stackList=stacks
    if scope.mode=="carry" then return plan end -- Só a lista de espera alimenta O.CarryPlan.
    -- Simulação: os mesmos passos da execução, num estado copiado.
    local state=copyState(scope)
    local steps={}
    local failure
    plan.plannedWithdrawals,plan.withdrawDenied={},{}
    for _=1,O.MAX_STEPS do
        yield()
        local step,why=O.NextStep(scope,plan,state)
        if not step then failure=why; break end
        steps[#steps+1]=step
        O.Apply(state,step,scope)
        local source=containers[step.from.ci]
        if source.perm and step.from.ci~=step.to.ci then
            plan.plannedWithdrawals[step.from.ci]=(plan.plannedWithdrawals[step.from.ci] or 0)+1
        end
    end
    plan.plannedWithdrawals=nil
    plan.steps=steps
    plan.failure=failure~="done" and failure or nil
    plan.moves=#steps
    local count={merge=0,move=0,swap=0,split=0,park=0}
    for _,st in ipairs(steps) do count[st.type]=(count[st.type] or 0)+1; if st.split then count.split=count.split+1 end end
    plan.count=count
    -- "Pilhas que se juntam": os passos de juntar (Micoflor 50 + 170 vira 200 + 20: um passo).
    plan.merges=count.merge
    -- Retiradas da guilda: cada passo que tira de uma aba e põe em outro lugar gasta uma retirada daquela aba.
    if scope.kind=="guild" then
        local need={}
        for _,st in ipairs(steps) do
            local a,b=containers[st.from.ci],containers[st.to.ci]
            if not a.bag and st.from.ci~=st.to.ci then need[st.from.ci]=(need[st.from.ci] or 0)+1 end
            if st.type=="swap" and not b.bag and st.from.ci~=st.to.ci then need[st.to.ci]=(need[st.to.ci] or 0)+1 end
        end
        if plan.failure then
            for ci in pairs(plan.withdrawDenied) do
                need[ci]=math.max(need[ci] or 0,containers[ci].perm.withdraw+1)
            end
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
    plan.withdrawDenied=nil
    plan.stackLimits=nil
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
local function maxOf(scope,key) return stackLimit(scope.info and scope.info(key)) end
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
    -- 0.33.0: pausa por contêiner dentro do passo (no plano em fatias): a busca da origem percorre todas as abas, e um passo
    -- só já passava do orçamento de um quadro na guilda cheia.
    local yield=scope.yield or function() end
    local function bankOf(ci) local c=containers[ci]; return c.bag and "bags" or c.bank or scope.kind end
    local function mayMove(ci,to)
        if not accepts(containers,ci,to) then return false end
        if ci==to then return true end
        local perm=containers[ci].perm
        return not perm or perm.withdraw~=0
    end
    local function mayMerge(ci,to)
        if ci==to then return true end
        local perm=containers[ci].perm
        local limit=perm and perm.withdraw
        local spent=plan.plannedWithdrawals and plan.plannedWithdrawals[ci] or 0
        if not mayMove(ci,to) then return false end
        if limit and limit>=0 and spent>=limit then
            if plan.withdrawDenied then plan.withdrawDenied[ci]=true end
            return false
        end
        return true
    end
    -- Itens que algum alvo pede (só esses se juntam e se movem), por item e vínculo. Os alvos não mudam durante o plano: a
    -- tabela é feita uma vez (0.30.0; antes era refeita a cada passo, lixo para o coletor do Lua).
    local wanted=plan.wanted
    if not wanted then
        wanted={}
        plan.demand={}
        for ci,targets in pairs(plan.targets) do
            yield()
            local demand={}
            for _,t in pairs(targets) do
                local key=keyOfStack(t)
                wanted[key]=true; demand[key]=(demand[key] or 0)+t.count
            end
            plan.demand[ci]=demand
        end
        plan.wanted=wanted
    end
    -- 1) Juntar pilhas incompletas do mesmo item (a menor vai para a maior; empate: a de lugar posterior vai para a anterior).
    local partial,holdings={},{}
    local limits=plan.stackLimits or {}
    plan.stackLimits=limits
    local function eligibleCount(e,ci)
        if scope.kind=="guild" and scope.mode~="stow" and containers[ci].bag then return e.carryCount or 0 end
        return e.count
    end
    for ci,c in ipairs(containers) do
        yield()
        local held={}
        local localPartial={}
        holdings[ci]=held
        for slot=1,c.slots or 0 do
            local e=state[ci][slot]
            local k=e and keyOfStack(e)
            if e and wanted[k] and moving(plan,state,ci,slot) then
                held[k]=(held[k] or 0)+eligibleCount(e,ci)
                local max=limits[e.item]
                if max==nil then max=maxOf(scope,e.item) or false; limits[e.item]=max end
                if not c.bag and max and e.count<max then
                    local previous=localPartial[k]
                    if previous then
                        local from,to=slot,previous.slot
                        local nFrom,nTo=e.count,previous.count
                        if nFrom>nTo then from,to=to,from; nFrom,nTo=nTo,nFrom end
                        local amount=math.min(nFrom,max-nTo)
                        return {type="merge",from={ci=ci,slot=from},to={ci=ci,slot=to},
                            item=e.item,count=amount,split=amount<nFrom}
                    end
                    local candidate={ci=ci,slot=slot,count=e.count,max=max,item=e.item,key=k}
                    localPartial[k]=candidate
                    partial[#partial+1]=candidate
                end
            end
        end
    end
    -- Completa uma pilha no destino que precisa receber este item antes de abrir
    -- um espaço novo. Uma aba só pode doar o excedente dos próprios alvos.
    for i,to in ipairs(partial) do
            if i%16==0 then yield() end
            local itemKey=to.key
            local deficit=(plan.demand[to.ci][itemKey] or 0)-(holdings[to.ci][itemKey] or 0)
            if deficit>0 then
                for ci,c in ipairs(containers) do
                    yield()
                    local excess=(holdings[ci][itemKey] or 0)-(plan.demand[ci][itemKey] or 0)
                    if ci~=to.ci and excess>0 and mayMerge(ci,to.ci) then
                        for slot=1,c.slots or 0 do
                            local e=state[ci][slot]
                            if e and keyOfStack(e)==itemKey and moving(plan,state,ci,slot) then
                                local own=plan.targets[ci][slot]
                                if not sameStack(e,own) then
                                    local amount=math.min(eligibleCount(e,ci),excess,deficit,to.max-to.count)
                                    if amount>0 then
                                        return {type="merge",from={ci=ci,slot=slot},to={ci=to.ci,slot=to.slot},
                                            item=to.item,count=amount,split=amount<e.count,marked=c.bag and e.carryCount~=nil}
                                    end
                                end
                            end
                        end
                    end
                end
            end
    end
    -- 2) Alvos na ordem das abas e, dentro da aba, por coluna.
    local oversized=false
    for ci,c in ipairs(containers) do
        yield()
        local targets=plan.targets[ci]
        for _,slot in ipairs(O.FillOrder(scope.kind,c.slots or 0,c.rowMajor)) do
            local t=targets[slot]
            if t then
                local cur=state[ci][slot]
                local targetKey=keyOfStack(t)
                local compatible=cur and keyOfStack(cur)==targetKey
                if compatible and cur.count>t.count then oversized=true
                elseif not sameStack(cur,t) then
                    local merge=compatible and cur.count<t.count
                    local needed=merge and t.count-cur.count or t.count
                    -- Origem: a mesma pilha (item e quantidade) fora de um alvo já certo. Prefere quem não está em alvo.
                    local best,bestScore
                    for sci,sc in ipairs(containers) do
                        yield()
                        for sslot=1,sc.slots or 0 do
                            local e=state[sci][sslot]
                            if e and keyOfStack(e)==targetKey
                                and not (sci==ci and sslot==slot) and moving(plan,state,sci,sslot)
                                and (merge and mayMerge(sci,ci) or not merge and mayMove(sci,ci)) then
                                local own=plan.targets[sci] and plan.targets[sci][sslot]
                                local settled=own and sameStack(e,own)
                                local reserve=own and keyOfStack(own)==targetKey and own.count or 0
                                local available=eligibleCount(e,sci)-reserve
                                if not cur and eligibleCount(e,sci)==needed then available=needed end
                                if not settled and available>0 then
                                    local score=(available==needed and 0 or available>needed and 2 or 5)+(own and 1 or 0)
                                    if not bestScore or score<bestScore then best,bestScore={ci=sci,slot=sslot,count=e.count,available=available,marked=sc.bag and e.carryCount~=nil},score end
                                end
                            end
                        end
                    end
                    if not best then return nil,"no_source",{ci=ci,slot=slot,item=t.item,count=t.count} end
                    local amount=math.min(best.available,needed)
                    local split=best.count>amount
                    if merge or not cur then
                        return {type=merge and "merge" or "move",from={ci=best.ci,slot=best.slot},to={ci=ci,slot=slot},item=t.item,count=amount,split=split,marked=best.marked}
                    end
                    -- Alvo ocupado. a) A pilha que está nele tem um alvo próprio vazio: vai para lá (sem passo perdido).
                    local own
                    for pci,pc in ipairs(containers) do
                        if not own and mayMove(ci,pci) then
                            for _,pslot in ipairs(O.FillOrder(scope.kind,pc.slots or 0,pc.rowMajor)) do
                                local pt=plan.targets[pci][pslot]
                                if pt and not state[pci][pslot] and sameStack(cur,pt) then own={ci=pci,slot=pslot}; break end
                            end
                        end
                    end
                    if own then return {type="move",from={ci=ci,slot=slot},to=own,item=cur.item,count=cur.count,split=false} end
                    -- b) Troca direta: pilha inteira, entre abas do banco (nunca com a bolsa); na guilda só dentro da mesma aba,
                    -- para não gastar retirada à toa.
                    local guild=scope.kind=="guild"
                    if not compatible and amount==t.count and not split and not containers[best.ci].bag and bankOf(best.ci)==bankOf(ci) and (not guild or best.ci==ci) then
                        return {type="swap",from={ci=best.ci,slot=best.slot},to={ci=ci,slot=slot},item=t.item,count=t.count,
                            back=cur.item,backCount=cur.count}
                    end
                    -- c) Estacionar: espaço vazio que não é alvo de ninguém, primeiro na mesma aba.
                    local park
                    local order={ci}
                    for pci in ipairs(containers) do if pci~=ci then order[#order+1]=pci end end
                    for _,pci in ipairs(order) do
                        local pc=containers[pci]
                        if not pc.bag and not park and mayMove(ci,pci) and bankOf(pci)==bankOf(ci) then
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
    return nil,oversized and "no_source" or "done"
end
-- Transporte para a guilda (0.34.0) ---------------------------------------------------------------------------------------
-- Na visita ao banco: as pilhas que esperam a guilda completam as pilhas das
-- bolsas e usam espaços livres. A bolsa de reagentes só recebe reagentes.
-- Devolve um plano com
-- os mesmos campos que a execução usa (targets, fixed, steps), mode = "carry", e as listas carry (o que vai) e rest (o que
-- fica). Na guilda, essas pilhas entram no plano como origem (items[espaço].carry).
function O.CarryPlan(scope,plan)
    local containers=scope.containers or {}
    local info=scope.info or function() return {} end
    local out,place,finish=placement(scope,"carry")
    out.catalog=plan and plan.catalog or scope.catalog
    local normal,reagents={},{}
    local marked={}
    local room=scope.markRoom or math.huge
    out.free,out.fit=0,0
    for ci,c in ipairs(containers) do
        if c.bag then
            local list=(c.reagent or c.id==5) and reagents or normal
            list[#list+1]=ci
            marked[ci]={}
            for slot=1,c.slots or 0 do
                local entry=c.items and c.items[slot]
                if not entry then out.free=out.free+1
                elseif entry.carry then marked[ci][slot]=true end
            end
        end
    end
    local all={}
    for _,ci in ipairs(reagents) do all[#all+1]=ci end
    for _,ci in ipairs(normal) do all[#all+1]=ci end
    local list={}
    for _,s in ipairs(plan and plan.toGuild or {}) do if not containers[s.ci].bag then list[#list+1]=s end end
    table.sort(list,function(a,b) if a.ci~=b.ci then return a.ci<b.ci end; return a.slot<b.slot end)
    for _,s in ipairs(list) do
        if scope.yield then scope.yield() end
        s.item=s.item or info(s.key) or {}
        local reagent=s.item.reagent==true or s.item.classID==7
        local first=#out.steps+1
        local moved=place(s,s.count,reagent and all or normal,function(ci,slot)
            if marked[ci][slot] then return true end
            if room<=0 then return false end
            marked[ci][slot]=true; room=room-1
            return true
        end)
        if moved>0 then out.fit=out.fit+1 end
        if moved==s.count then
            out.carry[#out.carry+1]={stack=s,to=out.steps[first].to,guildTab=s.guildTab}
        else out.rest[#out.rest+1]={stack=s,guildTab=s.guildTab} end
    end
    out.counts.guild=#out.rest
    return finish()
end
-- "Só listar" (0.34.0): o que levar e para qual aba da guilda, sem ocupar as bolsas. { stack, guildTab }.
function O.CarryList(plan)
    local out={}
    for _,s in ipairs(plan and plan.toGuild or {}) do out[#out+1]={stack=s,guildTab=s.guildTab} end
    return out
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
        state[to.ci][to.slot]={item=a.item,count=step.count,bound=a.bound==true,untilEquip=a.untilEquip}
        a.count=a.count-step.count
        if a.count<=0 then state[from.ci][from.slot]=nil end
    elseif step.type=="swap" then
        state[to.ci][to.slot],state[from.ci][from.slot]=a,b
    end
    if step.marked and a.carryCount then
        local left=a.carryCount-step.count
        a.carryCount=left>0 and left or nil
    end
    return true
end

function O.Expected(state,step)
    local from,to=step.from,step.to
    local mini={[from.ci]={},[to.ci]={}}
    local function copy(e)
        return e and {item=e.item,count=e.count,bound=e.bound,untilEquip=e.untilEquip,carryCount=e.carryCount} or nil
    end
    mini[from.ci][from.slot]=copy(state[from.ci][from.slot])
    mini[to.ci][to.slot]=copy(state[to.ci][to.slot])
    O.Apply(mini,step)
    return {from=mini[from.ci][from.slot],to=mini[to.ci][to.slot]}
end

function O.IncompletePairs(scope,state)
    local duplicate=0
    for ci,c in ipairs(scope.containers) do
        if not c.bag then
            local seen={}
            for _,e in pairs(state[ci] or {}) do
                local limit=stackLimit(scope.info(e.item))
                if limit and e.count<limit then
                    local key=stackKey(e.item,e.bound,e.untilEquip)
                    if seen[key] then duplicate=duplicate+1 end
                    seen[key]=true
                end
            end
        end
    end
    return duplicate
end

-- Conferência no fim: espaços cujo conteúdo não é o do alvo. Devolve a lista { ci, slot, want, have }.
function O.Verify(plan,state,yield)
    local wrong={}
    yield=yield or function() end
    for ci,targets in pairs(plan.targets) do
        for slot,t in pairs(targets) do
            yield()
            local cur=state[ci] and state[ci][slot]
            if not sameStack(cur,t) then wrong[#wrong+1]={ci=ci,slot=slot,want=t,have=cur} end
        end
        for slot in pairs(plan.cleared and plan.cleared[ci] or {}) do
            yield()
            local cur=state[ci] and state[ci][slot]
            if cur then wrong[#wrong+1]={ci=ci,slot=slot,have=cur} end
        end
    end
    table.sort(wrong,function(a,b) if a.ci~=b.ci then return a.ci<b.ci end; return a.slot<b.slot end)
    return wrong
end

-- Tarefas de outros personagens ------------------------------------------------------------------------------------------
-- holdings: posses da base da conta (AccountInventory h.Each) de personagens que não são o atual; cat: O.Catalog; rules:
-- regras das abas. Devolve { owner, item (itemString), count, key, kind, cat }. Destinos: as abas do Bando de Guerra e da
-- guilda do personagem atual que aceitam uma categoria do item, na ordem dos bancos da categoria (padrão guilda, depois
-- Bando de Guerra). Vinculado ao personagem não entra; vinculado ao Bando de Guerra só vai ao Bando de Guerra; "fica
-- comigo" não vira tarefa.
function O.Tasks(holdings,cat,rules,info,me,guildKey,yield,guildForOwner)
    yield=yield or function() end
    cat=cat or O.Catalog()
    local function destinations(tabRules,forGuild)
        local dest={}
        for _,r in ipairs(tabRules or {}) do
            local kind,owner=O.ParseTabKey(r.key)
            if not r.misc and (kind=="warband" or (kind=="guild" and owner==forGuild)) then
                for i,id in ipairs(r.accept or {}) do
                    dest[id]=dest[id] or {}
                    table.insert(dest[id],{key=r.key,kind=kind,i=i})
                end
            end
        end
        return dest
    end
    local accountDest,byOwner=destinations(rules,guildKey),{}
    local tasks,by={},{}
    for _,h in ipairs(holdings or {}) do
        yield()
        if h.kind=="char" and h.owner~=me and (h.place=="bags" or h.place=="bank") then
            local item=info(h.item) or {pending=true}
            if not item.pending and not (item.itemID and cat.keep[item.itemID]) then
                local base=O.CategoryOf(cat,item,h)
                local options={}
                local dest=accountDest
                if guildForOwner then
                    dest=byOwner[h.owner]
                    if not dest then
                        local ownRules,ownGuild=guildForOwner(h.owner)
                        dest=destinations(ownRules,ownGuild)
                        byOwner[h.owner]=dest
                    end
                end
                for id in pairs(O.Members(cat,base,item,h)) do for _,d in ipairs(dest[id] or {}) do options[#options+1]=d end end
                local warbandFirst=base~=nil and cat.order[base]==O.ORDER_WARBAND
                local function rank(d) if d.kind=="guild" then return warbandFirst and 2 or 1 end; return warbandFirst and 1 or 2 end
                table.sort(options,function(a,b) if rank(a)~=rank(b) then return rank(a)<rank(b) end; return a.key<b.key end)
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
                    if not t then t={owner=h.owner,item=h.item,itemID=item.itemID,name=item.name,sortName=fold(item.name or ""),count=0,key=pick.key,kind=pick.kind,cat=base and cat.byID[base]}; by[k]=t; tasks[#tasks+1]=t end
                    t.count=t.count+(h.count or 0)
                end
            end
        end
    end
    sortInSlices(tasks,function(a,b)
        if a.owner~=b.owner then return a.owner<b.owner end
        if a.sortName~=b.sortName then return a.sortName<b.sortName end
        return a.key<b.key end,yield)
    return tasks
end

-- Lista guardada (base da conta) × tarefas de agora (O.Tasks). Uma tarefa guardada que não aparece mais (a base viu o item
-- sair do personagem) é riscada com a hora; a que continua tem a quantidade atualizada; as novas entram. Riscadas há mais
-- de O.TASK_KEEP segundos saem. Devolve a lista nova e quantas foram riscadas agora.
O.TASK_KEEP=7*86400
function O.UpdateTasks(saved,fresh,now,labels,yield)
    yield=yield or function() end
    local out,index,crossed={},{},0
    local function id(task) return tostring(task.owner).."|"..tostring(task.item).."|"..tostring(task.key) end
    for _,task in ipairs(fresh or {}) do yield(); index[id(task)]=task end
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
        yield()
        local k=id(task)
        if not kept[k] then
            kept[k]=true
            out[#out+1]={owner=task.owner,item=task.item,count=task.count,key=task.key,label=labels and labels[task.key] or nil,created=now}
        end
    end
    return out,crossed
end
