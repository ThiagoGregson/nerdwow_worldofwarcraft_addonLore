local _,addon=...
-- Profissões: contrato puro. O cache guarda somente números codificados, uma vez por receita da conta.
local P={MAX_CACHE_BYTES=240*1024,MAX_LIST_BYTES=48*1024,MAX_ACCOUNT_LIST_BYTES=160*1024,MAX_SLOTS=64}
addon.Professions=P
local function integer(n) return type(n)=="number" and n>=0 and n<2^31 and n==math.floor(n) end
function P.ID(n) return integer(n) and n>0 and n or nil end
function P.EncodeIDs(ids)
    local list={}
    for id,value in pairs(ids or {}) do
        if P.ID(id) then list[#list+1]=value==false and -id or id end
    end
    table.sort(list,function(a,b) return math.abs(a)<math.abs(b) end)
    local encoded=table.concat(list,",")
    return #encoded<=P.MAX_LIST_BYTES and encoded or nil
end
function P.DecodeIDs(encoded)
    local ids={}
    if type(encoded)~="string" or #encoded>P.MAX_LIST_BYTES or encoded:find("[^%d,%-]") then return ids end
    for part in encoded:gmatch("[^,]+") do
        local n=tonumber(part)
        if n and P.ID(math.abs(n)) then ids[math.abs(n)]=n>0 end
    end
    return ids
end
-- Descritor: saída, ícone, fonte, 1 = esquema incompleto; cada slot obrigatório: quantidade e itens alternativos.
function P.EncodeDescriptor(d)
    if type(d)~="table" or type(d.slots)~="table" or #d.slots>P.MAX_SLOTS then return end
    local out={table.concat({P.ID(d.output) or 0,P.ID(d.icon) or 0,integer(d.source) and d.source or 0,d.incomplete and 1 or 0},",")}
    for _,slot in ipairs(d.slots) do
        if not P.ID(slot.need) or type(slot.ids)~="table" or #slot.ids==0 or #slot.ids>64 then return end
        local ids,seen={slot.need},{}
        local choices={}
        for _,id in ipairs(slot.ids) do
            if not P.ID(id) then return end
            if not seen[id] then seen[id]=true; choices[#choices+1]=id end
        end
        table.sort(choices)
        for _,id in ipairs(choices) do ids[#ids+1]=id end
        out[#out+1]=table.concat(ids,",")
    end
    return table.concat(out,";")
end
function P.DecodeDescriptor(encoded)
    if type(encoded)~="string" or #encoded>16384 or encoded:find("[^%d,;]") then return end
    local parts={}
    for part in encoded:gmatch("[^;]+") do
        local row={}
        for n in part:gmatch("[^,]+") do
            n=tonumber(n); if not integer(n) then return end
            row[#row+1]=n
        end
        parts[#parts+1]=row
    end
    local head=parts[1]
    if not head or #head~=4 or #parts>P.MAX_SLOTS+1 then return end
    local d={output=P.ID(head[1]),icon=P.ID(head[2]),source=P.ID(head[3]),incomplete=head[4]~=0,slots={}}
    for i=2,#parts do
        local row=parts[i]
        if #row<2 or not P.ID(row[1]) then return end
        local ids={}
        for j=2,#row do if not P.ID(row[j]) then return end; ids[#ids+1]=row[j] end
        d.slots[#d.slots+1]={need=row[1],ids=ids}
    end
    return d
end
function P.CleanGroups(groups)
    local out={}
    for id,g in pairs(type(groups)=="table" and groups or {}) do
        if P.ID(id) and type(g)=="table" and P.ID(g.base) and integer(g.rank) and integer(g.max)
            and integer(g.kind) and g.kind<=3 then
            out[id]={base=g.base,rank=g.rank,max=g.max,kind=g.kind,icon=P.ID(g.icon),
                recipes=type(g.recipes)=="string" and P.EncodeIDs(P.DecodeIDs(g.recipes)) or nil}
        end
    end
    return out
end
-- O limite desconta a entrada anterior ao atualizar; dados de outros personagens não são removidos.
-- Visão registrada. A consulta de metadados traduz IDs e não abre o livro.
function P.Overview(snapshot,current,info)
    local result={characters={},current=current}
    local owners,metadata={},{}
    local function skill(id,base)
        if not metadata[id] then metadata[id]=info(id,base) or {} end
        return metadata[id]
    end
    for _,c in ipairs(snapshot.characters) do
        local entry={guid=c.guid,name=c.name,realm=c.realm,class=c.class,read=c.professionRead,at=c.professionAt,cards={}}
        local cards={}
        for id,g in pairs(c.groups) do
            local card=cards[g.base]
            if not card then
                card={id=g.base,kind=g.kind,icon=g.icon,name=skill(g.base,g.base).name or ("Profissão #"..g.base),
                    skills={},known={},others={}}
                cards[g.base]=card
                entry.cards[#entry.cards+1]=card
                owners[g.base]=owners[g.base] or {}
                owners[g.base][#owners[g.base]+1]=entry
            end
            local m=skill(id,g.base)
            card.skills[#card.skills+1]={id=id,rank=g.rank,max=g.max,expansion=m.expansion}
            if g.recipes~=nil then
                card.registered=true
                for rid,known in pairs(P.DecodeIDs(g.recipes)) do if known then card.known[rid]=true end end
            end
        end
        for _,card in ipairs(entry.cards) do
            table.sort(card.skills,function(a,b)
                if a.id==card.id or b.id==card.id then return b.id==card.id and a.id~=card.id end
                return a.id>b.id
            end)
            card.latest=card.skills[1]
            if card.registered then
                card.count=0
                for _ in pairs(card.known) do card.count=card.count+1 end
            end
            card.known=nil
        end
        table.sort(entry.cards,function(a,b)
            if (a.kind==3)~=(b.kind==3) then return b.kind==3 end
            if a.name~=b.name then return a.name<b.name end
            return a.id<b.id
        end)
        result.characters[#result.characters+1]=entry
    end
    for _,c in ipairs(result.characters) do
        local present={}
        for _,card in ipairs(c.cards) do present[card.id]=true end
        for _,secondary in ipairs({{185,"Culinária",133971},{356,"Pesca",136245},{794,"Arqueologia",441139}}) do
            local id,name,icon=secondary[1],secondary[2],secondary[3]
            if not present[id] then c.cards[#c.cards+1]={id=id,name=name,kind=3,icon=icon,others={}} end
        end
        for _,card in ipairs(c.cards) do
            for _,other in ipairs(owners[card.id] or {}) do
                if other~=c then
                    card.others[#card.others+1]=other.name..(other.realm and (" — "..other.realm) or "")
                end
            end
        end
    end
    return result
end

function P.MergeCache(old,updates)
    local cache,bytes,capped={},0,false
    local function insert(id,encoded)
        if not P.ID(id) or not P.DecodeDescriptor(encoded) then return end
        local cost=#encoded+#tostring(id)+12
        local previous=cache[id] and (#cache[id]+#tostring(id)+12) or 0
        if bytes-previous+cost>P.MAX_CACHE_BYTES then capped=true; return end
        cache[id]=encoded; bytes=bytes-previous+cost
    end
    for id,encoded in pairs(type(old)=="table" and old or {}) do insert(id,encoded) end
    for id,encoded in pairs(updates or {}) do insert(id,encoded) end
    return cache,bytes,capped
end
-- As posses equipadas não são reagentes. Bolsas e banco pessoal formam o subtotal do dono.
function P.Stock(holdings,yield)
    local total,personal,locations={},{},{}
    for _,h in ipairs(holdings or {}) do
        local id=addon.AccountInventory.ItemID(h.item)
        if id and h.place~="equip" and P.ID(h.count) then
            total[id]=(total[id] or 0)+h.count
            locations[id]=locations[id] or {}; table.insert(locations[id],h)
            if h.kind=="char" and (h.place=="bags" or h.place=="bank") then
                personal[h.owner]=personal[h.owner] or {}
                local stock=personal[h.owner]; stock[id]=(stock[id] or 0)+h.count
            end
        end
        if yield then yield() end
    end
    return total,personal,locations
end
local function available(slot,stock)
    local n=0
    for _,id in ipairs(slot.ids) do n=n+(stock[id] or 0) end
    return n
end
-- Fluxo de reagentes entre slots alternativos: uma unidade de estoque só pode ocupar um slot.
local function allocate(slots,stock,crafts)
    local used,assigned,byItem={},{},{}
    local function transfer(slotIndex,limit,visited)
        if visited[slotIndex] then return 0 end
        visited[slotIndex]=true
        local slot=slots[slotIndex]
        for _,id in ipairs(slot.ids) do
            local free=(stock[id] or 0)-(used[id] or 0)
            local added=math.min(limit,free)
            if added>0 then
                assigned[slotIndex][id]=(assigned[slotIndex][id] or 0)+added
                used[id]=(used[id] or 0)+added
                return added
            end
        end
        for _,id in ipairs(slot.ids) do
            for _,other in ipairs(byItem[id] or {}) do
                local old=assigned[other][id] or 0
                if other~=slotIndex and old>0 then
                    local added=transfer(other,math.min(limit,old),visited)
                    if added>0 then
                        assigned[other][id]=old-added
                        assigned[slotIndex][id]=(assigned[slotIndex][id] or 0)+added
                        return added
                    end
                end
            end
        end
        return 0
    end
    for i,slot in ipairs(slots) do
        assigned[i]={}
        for _,id in ipairs(slot.ids) do
            byItem[id]=byItem[id] or {}; table.insert(byItem[id],i)
        end
    end
    local missing={}
    for i,slot in ipairs(slots) do
        local left=slot.need*crafts
        while left>0 do
            local n=transfer(i,left,{})
            if n==0 then break end
            left=left-n
        end
        missing[i]=left
    end
    return missing
end
function P.Craftable(descriptor,stock)
    if not descriptor or descriptor.incomplete or #descriptor.slots==0 then return nil end
    local hi=math.huge
    local seen,overlap={},false
    for _,slot in ipairs(descriptor.slots) do
        hi=math.min(hi,math.floor(available(slot,stock)/slot.need))
        for _,id in ipairs(slot.ids) do if seen[id] then overlap=true end; seen[id]=true end
    end
    if not overlap then return hi end
    local lo=0
    while lo<hi do
        local mid=math.floor((lo+hi+1)/2)
        local missing=allocate(descriptor.slots,stock,mid)
        local fits=true
        for _,n in ipairs(missing) do if n>0 then fits=false; break end end
        if fits then lo=mid else hi=mid-1 end
    end
    return lo
end
-- Snapshot = { characters = {{guid,name,class,groups,tracked}}, cache = id -> compact descriptor }
-- Os nomes são resolvidos pelo cliente apenas em memória. Uma passagem por inventário e uma por receita.
function P.Build(snapshot,holdings,itemInfo,recipeInfo,skillInfo,yield)
    local total,personal,locations=P.Stock(holdings,yield)
    local model={groups={},rows={},byKey={},demand={},usage={},shopping={},tracked=0,unknownTracked=0,count=0,locations=locations}
    local descriptors,items,skills,recipeNames={}, {},{},{}
    local function item(id)
        if not id then return {} end
        if not items[id] then items[id]=itemInfo(id) or {} end
        return items[id]
    end
    local trackedSlots={}
    for order,char in ipairs(snapshot.characters or {}) do
        local tracked=P.DecodeIDs(char.tracked)
        local observed={}
        for id,g in pairs(char.groups or {}) do
            local skill=skills[id]
            if not skill then skill=skillInfo(id,g.base) or {}; skills[id]=skill end
            local group={id=id,base=g.base,rank=g.rank,max=g.max,kind=g.kind,guid=char.guid,character=char.name,class=char.class,order=order,
                name=skill.name or ("Profissão #"..id),expansion=skill.expansion,icon=g.icon,rows={},registered=g.recipes~=nil}
            model.groups[#model.groups+1]=group
            for rid,learned in pairs(P.DecodeIDs(g.recipes)) do
                observed[rid]=true
                local d=descriptors[rid]
                if d==nil then d=P.DecodeDescriptor(snapshot.cache and snapshot.cache[rid]) or false; descriptors[rid]=d end
                local details=recipeNames[rid]
                if not details then details=recipeInfo(rid) or {}; recipeNames[rid]=details end
                local output=d and item(d.output) or {}
                local row={id=rid,key=char.guid..":"..rid,group=group,guid=char.guid,learned=learned,tracked=tracked[rid]==true,
                    title=details.name or output.name or ("Receita #"..rid),icon=d and d.icon or details.icon,descriptor=d or nil,
                    output=output,quality=output.quality,appearance=output.appearance=="faltando",reagents={}}
                if learned and d then
                    row.craftable=P.Craftable(d,total); row.own=P.Craftable(d,personal[char.guid] or {})
                end
                if d then
                    for _,slot in ipairs(d.slots) do
                        local own=available(slot,personal[char.guid] or {})
                        local account=available(slot,total)
                        local names,places={},{}
                        for _,reagent in ipairs(slot.ids) do
                            names[#names+1]=item(reagent).name or ("Item #"..reagent)
                            model.usage[reagent]=true
                            for _,h in ipairs(locations[reagent] or {}) do places[#places+1]=h end
                        end
                        row.reagents[#row.reagents+1]={slot=slot,name=table.concat(names," / "),own=own,total=account,places=places}
                        if row.tracked then
                            trackedSlots[#trackedSlots+1]={slot=slot,row=row}
                        end
                    end
                end
                model.count=model.count+1
                if row.tracked then model.tracked=model.tracked+1; if not d or d.incomplete then model.unknownTracked=model.unknownTracked+1 end end
                group.rows[#group.rows+1]=row; model.rows[#model.rows+1]=row; model.byKey[row.key]=row
                if yield then yield() end
            end
            table.sort(group.rows,function(a,b) if a.title~=b.title then return a.title<b.title end; return a.id<b.id end)
        end
        for rid,active in pairs(tracked) do if active and not observed[rid] then model.tracked=model.tracked+1; model.unknownTracked=model.unknownTracked+1 end end
    end
    table.sort(model.groups,function(a,b)
        if a.order~=b.order then return a.order<b.order end
        if a.name~=b.name then return a.name<b.name end
        return a.id<b.id
    end)
    local slots={}
    for i,entry in ipairs(trackedSlots) do slots[i]=entry.slot end
    local missing=allocate(slots,total,1)
    for i,entry in ipairs(trackedSlots) do
        local slot,row=entry.slot,entry.row
        local key=table.concat(slot.ids,",")
        local shop=model.shopping[key] or {ids=slot.ids,need=0,missing=0,name=table.concat((function()
            local names={}; for _,id in ipairs(slot.ids) do names[#names+1]=item(id).name or ("Item #"..id) end; return names
        end)()," / ")}
        model.shopping[key]=shop
        shop.need,shop.missing=shop.need+slot.need,shop.missing+missing[i]
        for _,id in ipairs(slot.ids) do
            local demand=model.demand[id] or {need=0,missing=0,recipes={}}
            if #slot.ids>1 then demand.alternative=true end
            model.demand[id]=demand
            demand.need,demand.missing=demand.need+slot.need,demand.missing+missing[i]
            demand.recipes[row.key]=row.title
        end
        if yield then yield() end
    end
    model.missing=0
    for _,shop in pairs(model.shopping) do if shop.missing>0 then model.missing=model.missing+1 end end
    return model
end
-- Estimativa de bytes do conteúdo serializado (sem nomes dos personagens, que já existiam no inventário).
function P.Bytes(snapshot)
    local bytes,recipes=0,0
    for id,encoded in pairs(snapshot.cache or {}) do bytes=bytes+#tostring(id)+#encoded+20; recipes=recipes+1 end
    for _,c in ipairs(snapshot.characters or {}) do
        if c.tracked then bytes=bytes+#c.tracked+30 end
        for id,g in pairs(c.groups or {}) do
            bytes=bytes+#tostring(id)+96+#(g.recipes or "")
        end
    end
    return bytes,recipes
end

