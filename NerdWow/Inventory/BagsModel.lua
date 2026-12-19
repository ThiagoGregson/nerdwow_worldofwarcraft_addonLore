local _,addon=...
-- Aba Bolsas da janela Bolsas e profissões (0.53.0; referência: Identidade/tela-1-jogo.html, section.chars.bags, aba
-- tab-bag, nerdwow.js bgGridHTML/bgSum). Lua puro: recebe os blocos já lidos (bolsas do personagem atual pela API de
-- contêineres, ou as fotos do inventário da conta) e devolve as seções da grade, a ocupação por tipo e por expansão e o
-- lixo. Nada aqui lê o jogo nem mexe em frame.
--
-- bloco = { key, title, icon?, quality?, size = número de espaços ou nil (desconhecido: só as pilhas da foto),
--           bag = BagIndex do jogo quando o bloco é do personagem atual (casas seguras), cells = { [n] = entrada | false } }
-- entrada = { item = dados do item (Inventory/ItemSearch: itemID, name, icon, quality, classID, subclassID, expansion),
--             count, bag?, slot?, junk?, value? (preço de venda × pilha), isNew?, locked?, level? }
local M={}
addon.BagsModel=M
local S=addon.ItemSearch

M.MODES={{key="bag",name="Por bolsa",tip="Cada bolsa separada, como no jogo"},
    {key="one",name="Bolsa única",tip="Todas as bolsas numa grade só (bolsas combinadas)"},
    {key="cat",name="Por categoria",tip="Agrupa os espaços por tipo de item"},
    {key="exp",name="Por expansão",tip="Agrupa os espaços pela expansão do item"}}
M.SORTS={{key="pos",name="Como estão"},{key="cat",name="Organizar: por tipo"},{key="exp",name="Organizar: por expansão"},
    {key="q",name="Organizar: por qualidade"},{key="n",name="Organizar: por nome"}}
M.PLACES={{key="bags",name="Bolsas"},{key="bank",name="Banco"},{key="warband",name="Bando de Guerra"}}
-- Cores do mockup (BG_CC e BG_EC) e, para o que o mockup não tem, tons vizinhos.
M.TYPE_ORDER={"equipamento","montaria","mascote","receita","reagente","consumivel","gema","missao","diversos","bolsa","lixo"}
M.TYPE_COLORS={equipamento="3d9bff",montaria="c86cff",mascote="ff7ad9",receita="ffd100",reagente="2bd94f",consumivel="ff9e5e",
    gema="5fe3ff",missao="e6c35c",diversos="9fd8ff",bolsa="ff8000",lixo="9d9d9d"}
M.EXP_COLORS={[0]="e6c35c",[1]="7ad13a",[2]="6fc3ff",[3]="ff7a2f",[4]="32d1a0",[5]="c8733a",[6]="5ee07a",[7]="4f8cff",
    [8]="a59bff",[9]="e8b45a",[10]="d6a84a",[11]="b07cff"}
M.NO_EXP_COLOR="8a8a8a"
M.SIZE={min=1.7,max=3.2,default=2.15,step=.15}

local TYPE_INDEX={}
for i,key in ipairs(M.TYPE_ORDER) do TYPE_INDEX[key]=i end
local TYPE_NAMES={}
for _,t in ipairs(S.TYPES) do TYPE_NAMES[t.key]=t.name end

function M.Type(entry) return entry and entry.item and S.Type(entry.item) or "diversos" end
function M.TypeName(key) return TYPE_NAMES[key] or "Diversos" end
function M.Exp(entry)
    local e=entry and entry.item and S.Expansion(entry.item.expansion)
    return e and e.id or nil
end
function M.ExpName(id,short)
    local e=S.Expansion(id)
    if not e then return S.NO_EXPANSION end
    return short and e.short or e.name
end
function M.ExpColor(id) return id~=nil and M.EXP_COLORS[id] or M.NO_EXP_COLOR end
function M.TypeColor(key) return M.TYPE_COLORS[key] or M.TYPE_COLORS.diversos end
function M.Mode(key) for _,m in ipairs(M.MODES) do if m.key==key then return m end end; return M.MODES[1] end
function M.Sort(key) for _,s in ipairs(M.SORTS) do if s.key==key then return s end end; return M.SORTS[1] end
-- Pilha: o que não empilha (equipamento e bolsas) conta um espaço por unidade nas fotos.
function M.Stacks(entry)
    local t=M.Type(entry)
    return t~="equipamento" and t~="bolsa"
end

local function name(entry) return S.Fold(entry.item and entry.item.name or "") end
local function quality(entry) return entry.item and entry.item.quality or 1 end
local ORDER={
    cat=function(a,b)
        local x,y=TYPE_INDEX[M.Type(a)] or 99,TYPE_INDEX[M.Type(b)] or 99
        if x~=y then return x<y end
        if quality(a)~=quality(b) then return quality(a)>quality(b) end
        return name(a)<name(b)
    end,
    exp=function(a,b)
        local x,y=M.Exp(a) or 99,M.Exp(b) or 99
        if x~=y then return x<y end
        local p,q=TYPE_INDEX[M.Type(a)] or 99,TYPE_INDEX[M.Type(b)] or 99
        if p~=q then return p<q end
        return name(a)<name(b)
    end,
    q=function(a,b)
        if quality(a)~=quality(b) then return quality(a)>quality(b) end
        return name(a)<name(b)
    end,
    n=function(a,b) return name(a)<name(b) end,
}
-- Ordem estável: empate fica na posição original (bolsa e espaço).
local function sorted(list,key)
    local fn=ORDER[key]
    if not fn then return list end
    local copy={}
    for i,e in ipairs(list) do copy[i]={e=e,i=i} end
    table.sort(copy,function(a,b)
        if fn(a.e,b.e) then return true end
        if fn(b.e,a.e) then return false end
        return a.i<b.i
    end)
    local out={}
    for i,x in ipairs(copy) do out[i]=x.e end
    return out
end

-- view = { mode = "bag"|"one"|"cat"|"exp", empty = mostrar espaços vazios, sort = M.SORTS, hit = function(entrada) → bool,
--          exp = id da expansão do filtro ou nil }
-- Devolve { sections = { { key, title, icon?, quality?, color?, note, free?, cells = { { entry?, bag?, slot?, hit? } } } },
--   used, capacity (nil se algum bloco não tem tamanho), types = { [tipo] = espaços }, exps = { [id ou -1] = espaços },
--   junk = { stacks, count, value }, hits, total, entries }
function M.Layout(blocks,view)
    view=view or {}
    local mode=view.mode or "bag"
    local result={sections={},used=0,capacity=0,types={},exps={},junk={stacks=0,count=0,value=0},hits=0,total=0,entries={}}
    local function hit(entry)
        if view.exp~=nil and M.Exp(entry)~=view.exp then return false end
        if view.hit then return view.hit(entry)~=false end
        return true
    end
    -- Casas na ordem do jogo: cada uma com a posição original (bolsa e espaço) para o botão seguro.
    local perBlock={}
    for bi,block in ipairs(blocks or {}) do
        local cells,filled,empties={},{},{}
        local size=block.size
        if size==nil then result.capacity=nil end
        local count=size or #(block.cells or {})
        for slot=1,count do
            local entry=block.cells and block.cells[slot] or nil
            if entry then
                entry.bag=entry.bag or block.bag; entry.slot=entry.slot or (block.bag and slot or nil)
                filled[#filled+1]=entry
                result.entries[#result.entries+1]=entry
                result.used=result.used+1
                local t=M.Type(entry)
                result.types[t]=(result.types[t] or 0)+1
                local e=M.Exp(entry) or -1
                result.exps[e]=(result.exps[e] or 0)+1
                if entry.junk then
                    local j=result.junk
                    j.stacks=j.stacks+1; j.count=j.count+(entry.count or 1); j.value=j.value+(entry.value or 0)
                end
                local h=hit(entry)
                result.total=result.total+1
                if h then result.hits=result.hits+1 end
                cells[slot]={entry=entry,bag=block.bag,slot=block.bag and slot or nil,hit=h}
            elseif size then
                local cell={bag=block.bag,slot=block.bag and slot or nil}
                cells[slot]=cell; empties[#empties+1]=cell
            end
        end
        if result.capacity then result.capacity=result.capacity+(size or 0) end
        perBlock[bi]={block=block,cells=cells,count=count,filled=filled,empties=empties}
    end
    local sort=view.sort or "pos"
    -- "Organizar": as entradas ocupam as casas na nova ordem; as casas vazias vêm depois (só a exibição muda).
    local function arrange(list,count,empties)
        if sort=="pos" then return list end
        local items={}
        for _,cell in ipairs(list) do if cell.entry then items[#items+1]=cell end end
        local entries={}
        for i,cell in ipairs(items) do entries[i]=cell.entry end
        local order=sorted(entries,sort)
        local byEntry={}
        for _,cell in ipairs(items) do byEntry[cell.entry]=cell end
        local out={}
        for i,entry in ipairs(order) do out[i]=byEntry[entry] end
        for _,cell in ipairs(empties) do out[#out+1]=cell end
        return out
    end
    local function visible(list)
        if view.empty~=false then return list end
        local out={}
        for _,cell in ipairs(list) do if cell.entry then out[#out+1]=cell end end
        return out
    end
    if mode=="bag" then
        for _,b in ipairs(perBlock) do
            local list={}
            for slot=1,b.count do if b.cells[slot] then list[#list+1]=b.cells[slot] end end
            local used=#b.filled
            result.sections[#result.sections+1]={key=b.block.key,title=b.block.title,icon=b.block.icon,quality=b.block.quality,
                note=b.block.size and (used.." / "..b.block.size) or (used..(used==1 and " pilha" or " pilhas")),
                cells=visible(arrange(list,b.count,b.empties))}
        end
    elseif mode=="one" then
        local list,empties,count=({}),({}),0
        for _,b in ipairs(perBlock) do
            for slot=1,b.count do if b.cells[slot] then list[#list+1]=b.cells[slot] end end
            for _,cell in ipairs(b.empties) do empties[#empties+1]=cell end
            count=count+b.count
        end
        local first=perBlock[1] and perBlock[1].block or {}
        local bags=#perBlock
        result.sections[1]={key="one",title=view.oneTitle or "Bolsas combinadas",icon=first.icon,quality=first.quality,
            note=bags..(bags==1 and " bolsa" or " bolsas").." · "..result.used..(result.capacity and (" / "..result.capacity) or ""),
            cells=visible(arrange(list,count,empties))}
    else
        local groups,order={},{}
        local all={}
        for _,b in ipairs(perBlock) do
            for slot=1,b.count do local cell=b.cells[slot]; if cell and cell.entry then all[#all+1]=cell end end
        end
        local entries={}
        for i,cell in ipairs(all) do entries[i]=cell.entry end
        local byEntry={}
        for _,cell in ipairs(all) do byEntry[cell.entry]=cell end
        local list=sort=="pos" and entries or sorted(entries,sort)
        for _,entry in ipairs(list) do
            local key
            if mode=="cat" then key=M.Type(entry) else key=M.Exp(entry) or -1 end
            local g=groups[key]
            if not g then g={key=key,cells={}}; groups[key]=g; order[#order+1]=key end
            g.cells[#g.cells+1]=byEntry[entry]
        end
        table.sort(order,function(a,b)
            if mode=="cat" then return (TYPE_INDEX[a] or 99)<(TYPE_INDEX[b] or 99) end
            return a<b and a~=-1 or b==-1 and a~=-1
        end)
        for _,key in ipairs(order) do
            local g=groups[key]
            local title=mode=="cat" and M.TypeName(key) or (key==-1 and S.NO_EXPANSION or M.ExpName(key))
            local color=mode=="cat" and M.TypeColor(key) or M.ExpColor(key~=-1 and key or nil)
            local n=#g.cells
            result.sections[#result.sections+1]={key=mode..":"..tostring(key),title=title,color=color,group=key,
                note=n..(n==1 and " espaço" or " espaços"),cells=g.cells}
        end
        if view.empty~=false and result.capacity and result.capacity>result.used then
            local free={}
            for _,b in ipairs(perBlock) do for _,cell in ipairs(b.empties) do free[#free+1]=cell end end
            result.sections[#result.sections+1]={key="free",title="Espaços livres",free=true,note=tostring(#free),cells=free}
        end
    end
    return result
end

-- Contagem por expansão do que bate com a busca sem o próprio filtro de expansão (chips "Todas" e cada expansão).
function M.ExpCounts(entries,hit)
    local counts,total={},0
    for _,entry in ipairs(entries or {}) do
        if not hit or hit(entry)~=false then
            local e=M.Exp(entry) or -1
            counts[e]=(counts[e] or 0)+1; total=total+1
        end
    end
    return counts,total
end

-- Segmentos da barra empilhada (ocupação por tipo ou por expansão) na ordem do mockup; o resto da barra são os livres.
function M.Segments(counts,kind)
    local out={}
    if kind=="type" then
        for _,key in ipairs(M.TYPE_ORDER) do
            local n=counts[key]
            if n and n>0 then out[#out+1]={key=key,name=M.TypeName(key),color=M.TypeColor(key),count=n} end
        end
    else
        for id=0,11 do
            local n=counts[id]
            if n and n>0 then out[#out+1]={key=id,name=M.ExpName(id,true),color=M.ExpColor(id),count=n} end
        end
        if counts[-1] and counts[-1]>0 then out[#out+1]={key=-1,name=S.NO_EXPANSION,color=M.NO_EXP_COLOR,count=counts[-1]} end
    end
    return out
end

-- Blocos a partir das fotos do inventário da conta (outro personagem, banco, Bando de Guerra fora da visita): uma por
-- aba, sem tamanho conhecido. holdings = posses do dono naquele lugar ({ item, count, tab }); info(itemString) devolve
-- os dados do item. Equipamento e bolsas (não empilham) ocupam um espaço por unidade.
function M.FromPhotos(holdings,info,titles)
    local tabs,order={},{}
    for _,h in ipairs(holdings or {}) do
        local tab=h.tab or 1
        local b=tabs[tab]
        if not b then b={key="tab:"..tab,title=titles and titles(tab) or ("Aba "..tab),cells={},tab=tab}; tabs[tab]=b; order[#order+1]=tab end
        local item=info(h.item) or {pending=true}
        local entry={item=item,count=h.count or 1,link=item.link,holder=h}
        if not item.pending and not M.Stacks(entry) and (h.count or 1)>1 then
            for _=1,h.count do b.cells[#b.cells+1]={item=item,count=1,link=item.link,holder=h} end
        else
            entry.junk=item.quality==0
            b.cells[#b.cells+1]=entry
        end
    end
    table.sort(order)
    local blocks={}
    for _,tab in ipairs(order) do blocks[#blocks+1]=tabs[tab] end
    return blocks
end

-- Resumo do lixo vendável (só das bolsas do personagem atual): pilhas, unidades, valor em cobre e espaços liberados.
function M.Junk(blocks)
    local stacks,count,value=0,0,0
    for _,block in ipairs(blocks or {}) do
        for _,entry in pairs(block.cells or {}) do
            if entry and entry.junk then stacks=stacks+1; count=count+(entry.count or 1); value=value+(entry.value or 0) end
        end
    end
    return {stacks=stacks,count=count,value=value}
end
