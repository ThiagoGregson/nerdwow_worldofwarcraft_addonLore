local _,addon=...
-- Aba Sistema do chat (Dev/Chat.md, mockup 04_ChatSistema-v1). Módulo puro: tipos, filtro, marca Novas, grupos de saque
-- e a classificação da cópia da janela padrão. Tudo fica só em memória; nada daqui vai para o perfil nem para relatório.
-- color: texto; tint: ícone. São as cores de ChatTypeInfo clareadas como no mockup (62% e 78% da cor com branco).
local System={LIMIT=250,GROUP=4,TAB=6,STALE=50,Types={
    {id="sistema",name="Sistema",color="feff95",tint="feff70"},
    {id="saque",name="Saque",color="81cc7b",tint="5cbe56"},
    {id="dinheiro",name="Dinheiro",color="feff95",tint="feff70"},
    {id="moeda",name="Moeda",color="81cc7b",tint="5cbe56"},
    {id="experiencia",name="Experiência",color="a0a9ff",tint="8a92ff"},
    {id="pericia",name="Perícia",color="8c9dff",tint="7381ff"},
    {id="conquista",name="Conquista",color="feff95",tint="feff70"},
    {id="addon",name="Addons",color="ffffff",tint="ffffff"},
}}
addon.ChatSystem=System
System.ByID={}
for _,entry in ipairs(System.Types) do System.ByID[entry.id]=entry end
System.Routes={SYSTEM="sistema",LOOT="saque",MONEY="dinheiro",CURRENCY="moeda",COMBAT_XP_GAIN="experiencia",
    SKILL="pericia",ACHIEVEMENT="conquista",GUILD_ACHIEVEMENT="conquista"}
System.PROTECTED="Mensagem protegida pelo jogo."

local fold=addon.Corners.Fold
function System.Plain(value)
    return (value:gsub("|H.-|h(.-)|h","%1"):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|cn.-:",""):gsub("|r",""))
end
-- O texto de conquista do jogo traz %s no lugar do nome.
function System.Named(text,name)
    return (text:gsub("%%s",function() return "["..name:gsub("|","||").."]" end))
end
-- Vínculo do item de um saque, com a cor. Sem vínculo, o texto da mensagem.
local function item(row)
    if not row.item then
        row.item=row.text:match("|c%x%x%x%x%x%x%x%x|Hitem:.-|h.-|h|r") or row.text:match("|cn.-:|Hitem:.-|h.-|h|r")
            or row.text:match("|Hitem:.-|h.-|h") or row.text
    end
    return row.item
end
System.Item=item

-- kind: filtro em uso ("todos" ou um tipo). mark: primeira linha não lida quando a aba abriu (marca Novas).
function System.New()
    local m={rows={},unread=0,counts={},kind="todos",open={},last=0}
    for _,entry in ipairs(System.Types) do m.counts[entry.id]=0 end
    -- Devolve true quando a linha mais antiga saiu para dar lugar à nova.
    function m.Add(row)
        m.last=m.last+1
        row.id=m.last
        local dropped=#m.rows==System.LIMIT
        if dropped then
            local old=table.remove(m.rows,1)
            m.counts[old.type]=m.counts[old.type]-1
            -- O grupo aberto continua aberto quando perde a linha mais antiga.
            if m.open[old.id] then
                m.open[old.id]=nil
                if m.rows[1] and m.rows[1].type=="saque" then m.open[m.rows[1].id]=true end
            end
        end
        m.rows[#m.rows+1]=row
        m.counts[row.type]=m.counts[row.type]+1
        return dropped
    end
    function m.Enter()
        if m.inside then return end
        m.inside=true
        m.mark=m.unread>0 and m.rows[#m.rows-math.min(m.unread,#m.rows)+1].id or nil
    end
    function m.Leave() m.inside,m.mark=false,nil end
    function m.Passes(row,query)
        if m.kind~="todos" and row.type~=m.kind then return false end
        if query=="" then return true end
        if row.protected then return false end
        row.key=row.key or fold(System.Plain(row.text))
        return row.key:find(query,1,true)~=nil
    end
    -- Saques seguidos no fim da lista: a marca Novas, outro tipo e o texto protegido interrompem a sequência.
    function m.Run(last)
        local first=last or #m.rows
        local total=0
        while first>0 do
            local row=m.rows[first]
            if row.type~="saque" or row.protected then break end
            total=total+1
            if row.id==m.mark then break end
            first=first-1
        end
        return total
    end
    -- Linhas a desenhar, na ordem: { kind="novas" }, { kind="linha", row, nested } e { kind="grupo", id, total, names, open }.
    -- O segundo retorno conta as mensagens encontradas, dentro ou fora de grupo.
    function m.Lines(query)
        local result,found={},0
        local rows,index=m.rows,1
        local marked=m.mark==nil or query~=""
        while index<=#rows do
            local row=rows[index]
            if not marked and row.id>=m.mark then
                marked=true
                -- Posição entre a última lida e a primeira nova, depois até do item aberto de um grupo (id + 0,5).
                result[#result+1]={kind="novas",key=m.mark-.25}
            end
            local last=index
            if m.Passes(row,query) then
                if query=="" and row.type=="saque" and not row.protected then
                    while rows[last+1] and rows[last+1].type=="saque" and not rows[last+1].protected and rows[last+1].id~=m.mark do
                        last=last+1
                    end
                end
                local total=last-index+1
                if total>=System.GROUP then
                    local open=m.open[row.id]==true
                    result[#result+1]={kind="grupo",key=row.id,id=row.id,last=rows[last].id,total=total,open=open,
                        time=row.time,names=item(row)..", "..item(rows[index+1])}
                    if open then
                        for i=index,last do result[#result+1]={kind="linha",key=rows[i].id+.5,row=rows[i],nested=true} end
                    end
                else
                    for i=index,last do result[#result+1]={kind="linha",key=rows[i].id,row=rows[i]} end
                end
                found=found+total
            end
            index=last+1
        end
        return result,found
    end
    function m.Empty(query)
        if query~="" then return "Nada encontrado." end
        if m.kind=="todos" then return "Nenhuma mensagem nesta aba ainda." end
        return "Nenhuma mensagem de "..System.ByID[m.kind].name:gsub("^%u",string.lower).." ainda."
    end
    function m.Toggle(id) m.open[id]=not m.open[id] or nil end
    return m
end

-- Raro e épico são escuros demais no fundo da janela: a lista mostra o tom claro do mockup.
local LIGHT={["|cff0070dd"]="|cff62aaff",["|cnIQ3:"]="|cff62aaff",["|cffa335ee"]="|cffd094ff",["|cnIQ4:"]="|cffd094ff"}
function System.Lighten(text)
    return (text:gsub("|cff%x%x%x%x%x%x",LIGHT):gsub("|cnIQ%d:",LIGHT))
end
-- Vínculo como o jogo mandou, sem a cor clareada nem o realce da busca: o servidor recusa um vínculo alterado.
function System.Original(rows,link)
    local head="|H"..link.."|h"
    for i=#rows,1,-1 do
        local text=rows[i].text
        local a=text and text:find(head,1,true)
        if a then
            local _,b=text:find("|h",a+#head,true)
            local before=text:sub(1,a-1)
            local color=before:match("|c%x%x%x%x%x%x%x%x$") or before:match("|cn[^:|]*:$") or ""
            if b then return color..text:sub(a,b)..(color~="" and "|r" or "") end
        end
    end
end

-- Destaca o que foi buscado sem tocar nos códigos do jogo (cor, vínculo e textura). query já vem sem acento.
function System.Mark(text,query,hex)
    if query=="" then return text end
    local chars,key,at={},{},{}
    local i,n=1,#text
    while i<=n do
        local code=text:match("^|H.-|h",i) or text:match("^|c%x%x%x%x%x%x%x%x",i) or text:match("^|cn.-:",i)
            or text:match("^|T.-|t",i) or text:match("^|[hr]",i)
        if code then chars[#chars+1]=code; i=i+#code
        else
            local char=text:match("^||",i) or text:match("^[%z\1-\127]",i) or text:match("^[\194-\244][\128-\191]*",i) or text:sub(i,i)
            chars[#chars+1]=char
            local plain=#char==1 and char:lower() or fold(char)
            for b=1,#plain do key[#key+1]=plain:sub(b,b); at[#at+1]=#chars end
            i=i+#char
        end
    end
    local whole,from=table.concat(key),1
    while true do
        local a,b=whole:find(query,from,true)
        if not a then break end
        -- Um trecho por caractere: assim um código no meio do achado continua inteiro.
        local seen
        for p=a,b do
            local c=at[p]
            if c~=seen then chars[c]="|cff"..hex..chars[c].."|r"; seen=c end
        end
        from=b+1
    end
    return table.concat(chars)
end

-- Cópia da janela padrão. kinds: id de ChatTypeInfo → nome do tipo. Devolve "addon" (aviso de outro addon), "espera"
-- (texto de sistema que pode ter chegado também por evento) ou nil (já veio por evento, é conversa ou é de outro tipo).
function System.Copied(typeID,event,kinds)
    if event~=nil then return end
    local kind=typeID~=nil and kinds[typeID] or nil
    if not kind then return "addon" end
    if kind=="SYSTEM" then return "espera" end
end

-- Linhas das abas: uma linha quando todas cabem com a largura do texto, senão duas de três colunas iguais.
-- widths: largura do texto de cada aba; pad: respiro de cada uma. Devolve { {x, y, w}, … } e o número de linhas.
function System.Tabs(widths,width,pad)
    local sum=0
    for _,w in ipairs(widths) do sum=sum+w+pad end
    local result={}
    if sum<=width then
        local extra,x=(width-sum)/#widths,0
        for i,w in ipairs(widths) do
            result[i]={x=x,y=0,w=w+pad+extra}
            x=x+result[i].w
        end
        return result,1
    end
    local columns=math.ceil(#widths/2)
    for i=1,#widths do result[i]={x=((i-1)%columns)*width/columns,y=math.floor((i-1)/columns),w=width/columns} end
    return result,2
end
-- Botões do filtro: quebram linha quando não cabem. Devolve { {x, y}, … } e a altura usada.
function System.Flow(widths,width,height,gap)
    local result,x,y={},0,0
    for i,w in ipairs(widths) do
        if x>0 and x+w>width then x,y=0,y+height+gap end
        result[i]={x=x,y=y,w=math.min(w,width)}
        x=x+w+gap
    end
    return result,y+height
end
-- Vínculo no campo: espaço antes quando preciso. nil quando a mensagem passaria do limite do jogo.
function System.Insertion(text,cursor,link,limit)
    local before=text:sub(1,cursor)
    local piece=((before=="" or before:find("%s$")) and "" or " ")..link
    if #text+#piece>limit then return end
    return piece
end
