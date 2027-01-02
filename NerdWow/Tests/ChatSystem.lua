-- Aba Sistema e regra da janela do chat (0.86.0; ADR-020, ADR-021, mockup 04_ChatSistema-v1).
local t=...
local test,equal=t.test,t.equal
local TAB=6
local function near(a,b,label) assert(math.abs(a-b)<.01,string.format("%s: esperado %.4f, obtido %.4f",label or "valor",b,a)) end
local function loot(n) return "Você recebe saque: |cff1eff00|Hitem:"..n.."::::|h[Item "..n.."]|h|r." end
-- Cliente com temporizador na fila, janela padrão do jogo e ganchos.
local function scene(options)
    options=options or {}
    local queue={}
    local s=t.chatScene(function(env,s)
        if options.screen then s.r.parent:SetSize(options.screen[1],options.screen[2]) end
        if options.before then options.before(s) end
        env.C_Timer={After=function(delay,callback) queue[#queue+1]={delay=delay,callback=callback} end,NewTicker=env.C_Timer.NewTicker}
        env.IsShiftKeyDown=function() return s.shift==true end
        env.IsControlKeyDown=function() return false end
        env.IsAltKeyDown=env.IsControlKeyDown
        env.hooksecurefunc=function(object,name,callback)
            local original=object[name]
            object[name]=function(...)
                local a,b=original(...)
                callback(...)
                return a,b
            end
        end
        env.ChatTypeInfo={SYSTEM={id=1,r=1,g=1,b=0},LOOT={id=2,r=0,g=.6,b=0},SAY={id=3,r=1,g=1,b=1},
            COMBAT_FACTION_CHANGE={id=4,r=.5,g=.5,b=1},GUILD={id=5,r=.3,g=1,b=.4}}
        s.native={lines={},AddMessage=function(self,...) self.lines[#self.lines+1]={n=select("#",...),...}; return "original",7 end}
        env.DEFAULT_CHAT_FRAME=s.native
        env.ChatFrameUtil={InsertLink=function() return false end}
        env.Ambiguate=function(name) return (name:gsub("%-.*","")) end
        env.GetMouseFoci=function() return {s.target} end
    end)
    s.queue=queue
    function s.flush()
        local list={}
        for i,entry in ipairs(queue) do list[i]=entry; queue[i]=nil end
        for _,entry in ipairs(list) do entry.callback() end
    end
    function s.redraws() local n=0 for _,entry in ipairs(queue) do if entry.delay==.25 then n=n+1 end end return n end
    -- O que fica para o quadro seguinte (números das abas e comparação da cópia), sem o redesenho de 0,25 s.
    function s.frame()
        local list={}
        for i=#queue,1,-1 do if queue[i].delay==0 then table.insert(list,1,table.remove(queue,i)) end end
        for _,entry in ipairs(list) do entry.callback() end
    end
    local button=s.button
    function s.button(...) s.frame(); return button(...) end
    function s.say(kind,text,sender) s.uiChat.Receive("CHAT_MSG_"..kind,text,sender or "") end
    function s.tab(name)
        s.frame()
        for _,f in ipairs(s.r.frames) do
            if f.line and f.text and f.text:find("^"..name) and f.parent and f.parent.name=="NerdWowChat" then return f end
        end
    end
    function s.open(name) s.uiChat.Toggle(true); if name then s.tab(name).scripts.OnClick() end end
    function s.chip(text)
        s.frame()
        for _,f in ipairs(s.r.frames) do if f.kind and f.bg and f.text and f.text:find("^"..text.." %d") and t.configuration.visible(f) then return f end end
    end
    function s.edit(letters)
        for _,f in ipairs(s.r.frames) do if f.kind=="EditBox" and f.maxLetters==letters then return f end end
    end
    -- Lista em uso (a própria na aba Sistema, a do jogo nas outras) e o texto inteiro de cada mensagem.
    function s.board()
        for _,f in ipairs(s.r.frames) do if f.items and f.shown then return f end end
        return s.log
    end
    function s.rows()
        local list=s.board()
        if not list.items then return list.rows end
        local result={}
        for i,item in ipairs(list.items) do result[i]=(item.head and item.head.." " or "")..item.text end
        return result
    end
    -- Desenha a lista e devolve, de baixo para cima, o que está à vista: { body, head, item }.
    function s.draw()
        local list=s.board()
        if list.scripts.OnUpdate then list.scripts.OnUpdate(list,.01) end
        equal(list.scripts.OnUpdate,nil,"a lista parada continua rodando")
        local heads,result={},{}
        for _,f in ipairs(s.r.regions) do
            if f.parent==list and f.shown and f.points and f.points[1] and f.points[1][1]=="TOPLEFT" and f.points[1][2] then heads[f.points[1][2]]=f end
        end
        for _,f in ipairs(s.r.regions) do
            if f.parent==list and f.shown and f.points and f.points[1] and f.points[1][1]=="BOTTOMLEFT" then result[#result+1]={body=f,head=heads[f],x=f.points[1][4],y=f.points[1][5]} end
        end
        table.sort(result,function(a,b) return a.y<b.y end)
        for i,line in ipairs(result) do line.item=list.items[#list.items-list.offset-i+1]; equal(line.body.text,line.item.text) end
        return result,list
    end
    function s.lines(pattern)
        local total=0
        for _,line in ipairs(s.rows()) do if line:find(pattern,1,true) then total=total+1 end end
        return total
    end
    function s.mouse(target)
        s.target=target
        for _,f in ipairs(s.r.frames) do
            if f.events and f.events.GLOBAL_MOUSE_DOWN and f.scripts.OnEvent then f.scripts.OnEvent(f,"GLOBAL_MOUSE_DOWN","LeftButton") end
        end
    end
    return s
end

local EVENTS={
    {"SYSTEM","sistema","Bem-vindo a Dornogal."},{"LOOT","saque",loot(1)},{"MONEY","dinheiro","Você saqueia 2 de ouro."},
    {"CURRENCY","moeda","Você recebe moeda: [Cristais] x45."},{"COMBAT_XP_GAIN","experiencia","Você ganha 4.120 pontos."},
    {"SKILL","pericia","Herborismo subiu para 62."},{"ACHIEVEMENT","conquista","%s conquistou [Explorador]!"},
    {"GUILD_ACHIEVEMENT","conquista","%s conquistou [Guilda]!"},
}

test("aba Sistema: cada tipo de mensagem tem ícone, cor e lugar só nela",function()
    local s=scene()
    for _,e in ipairs(EVENTS) do
        s.say(e[1],e[3],"Nahla-Reino")
        equal(s.uiChat.Unread(),0,"o botão do canto conta só conversas")
    end
    s.native:AddMessage("Aljava: 3 rotas atualizadas.")
    s.open("Sistema 9")
    equal(#s.rows(),10) -- nove mensagens e a marca Novas
    assert(s.rows()[1]:find("  Novas  ",1,true))
    for i,e in ipairs(EVENTS) do
        local line=s.rows()[i+1]
        assert(line:find("Art\\sys_"..e[2]..":",1,true),e[1].." sem o ícone do tipo: "..line)
        assert(line:find((e[3]:gsub("%%s","[Nahla]")),1,true),e[1].." com outro texto: "..line)
    end
    assert(s.rows()[10]:find("sys_addon",1,true) and s.rows()[10]:find("Aljava",1,true))
    for _,name in ipairs({"Geral","Guilda","Grupo","Sussurros","Comércio"}) do
        s.tab(name).scripts.OnClick()
        equal(#s.rows(),0,name.." repete mensagem do sistema")
    end
    local System=s.n.ChatSystem
    for _,entry in ipairs(System.Types) do
        assert(entry.color:match("^%x%x%x%x%x%x$") and entry.tint:match("^%x%x%x%x%x%x$"),entry.id)
        assert(s.n.BookArt["sys_"..entry.id],entry.id.." sem ícone")
    end
end)

test("aba Sistema: filtro por tipo com quantidade, busca sem acento, realce e lista vazia",function()
    local s=scene()
    s.open("Sistema")
    assert(s.region("Nenhuma mensagem nesta aba ainda."))
    for _,e in ipairs(EVENTS) do s.say(e[1],e[3],"Nahla") end
    equal(s.chip("Todos").text,"Todos 8"); equal(s.chip("Conquista").text,"Conquista 2"); equal(s.chip("Addons").text,"Addons 0")
    local chip=s.chip("Conquista")
    chip.scripts.OnClick(chip)
    equal(#s.rows(),2); equal(s.chip("Todos").text,"Todos 8")
    chip=s.chip("Addons"); chip.scripts.OnClick(chip)
    equal(#s.rows(),0); assert(s.region("Nenhuma mensagem de addons ainda."))
    -- Com a lista no fim, o que o filtro esconde não vira não lida; o número do tipo sobe.
    s.say("SYSTEM","Outra")
    equal(s.chip("Sistema").text,"Sistema 2"); equal(s.tab("Sistema").text,"Sistema")
    chip=s.chip("Todos"); chip.scripts.OnClick(chip)
    local search=s.edit(80)
    search:SetText("EXPLORADOR"); search.scripts.OnTextChanged(search)
    equal(#s.rows(),1); assert(s.region("1 resultado"))
    assert(s.rows()[1]:find("|cffffd06bE|r",1,true),"achado sem realce")
    search:SetText("voce"); search.scripts.OnTextChanged(search)
    equal(#s.rows(),4); assert(s.region("4 resultados"))
    search:SetText("zzz"); search.scripts.OnTextChanged(search)
    equal(#s.rows(),0); assert(s.region("Nada encontrado."))
    search:SetText(""); search.scripts.OnTextChanged(search)
    equal(#s.rows(),9)
    -- Realce não quebra os códigos do jogo.
    local marked=s.n.ChatSystem.Mark(loot(7),"item","ffd06b")
    assert(marked:find("|Hitem:7::::|h[",1,true)); equal(s.n.ChatSystem.Plain(marked),s.n.ChatSystem.Plain(loot(7)))
end)

test("aba Sistema: botões do filtro não se sobrepõem na primeira abertura, e o painel abre na janela baixa",function()
    local s=scene()
    s.say("SYSTEM","Uma")
    s.open("Sistema 1")
    local names={"Todos","Sistema","Saque","Dinheiro","Moeda","Experiência","Perícia","Conquista","Addons"}
    local function check()
        local right,y=0,nil
        for _,name in ipairs(names) do
            local b=assert(s.chip(name),name.." ausente")
            local p=b.points[1]
            if p[5]~=y then right,y=0,p[5] end
            assert(p[4]>=right-.01,name.." sobreposto"); right=p[4]+b.width
            assert(b.width>b.label:GetUnboundedStringWidth(),name.." menor que o texto: "..b.width.." "..b.label:GetUnboundedStringWidth())
        end
    end
    check()
    assert(s.profiles.SetPieces({chatWindow={w=1,h=1}}))
    equal(s.chip("Saque"),nil,"janela baixa com a fileira de botões"); assert(not s.button("Gritar"),"barra de canais na janela baixa")
    local chosen=assert(s.chip("Todos"))
    chosen.scripts.OnClick(chosen); check()
    local loot=s.chip("Saque"); loot.scripts.OnClick(loot)
    equal(s.chip("Todos"),nil); assert(s.chip("Saque")); assert(s.region("Nenhuma mensagem de saque ainda."))
    s.tab("Geral").scripts.OnClick(); equal(s.chip("Saque"),nil); assert(s.button("Gritar"),"barra de canais sumiu das outras abas")
end)

test("aba Sistema: marca Novas, não lidas e aviso para quem lê mensagens antigas",function()
    local s=scene()
    for i=1,3 do s.say("SYSTEM","Antiga "..i) end
    s.open("Sistema 3")
    equal(s.tab("Sistema").text,"Sistema")
    s.tab("Geral").scripts.OnClick()
    for i=1,120 do s.say("MONEY","Nova "..i) end
    equal(s.tab("Sistema").text,"Sistema 99+")
    s.tab("Sistema").scripts.OnClick()
    assert(s.rows()[4]:find("Novas",1,true) and s.rows()[5]:find("Nova 1",1,true),"marca fora do lugar")
    equal(s.lines("  Novas  "),1)
    -- Redesenho com a marca na lista e a leitura parada nela (erro de comparação na 0.86.0).
    for _=1,120 do s.board().scripts.OnMouseWheel(s.board(),1) end
    assert(s.settings.Set("chatTs","off")); assert(s.settings.Set("chatTs","hm"))
    equal(s.rows()[#s.rows()-s.board():GetScrollOffset()]:find("Novas",1,true)~=nil,true,"perdeu a linha da marca")
    for _=1,120 do s.board().scripts.OnMouseWheel(s.board(),-1) end
    s.board().scripts.OnMouseWheel(s.board(),1)
    s.say("SYSTEM","Chegou"); assert(s.button("1 nova"))
    s.say("SYSTEM","Chegou de novo"); assert(s.button("2 novas"))
    s.button("2 novas").scripts.OnClick()
    assert(not s.button("2 novas")); equal(s.tab("Sistema").text,"Sistema")
    -- Sair da aba e fechar a janela tiram a marca.
    s.tab("Geral").scripts.OnClick(); s.tab("Sistema").scripts.OnClick(); equal(s.lines("  Novas  "),0)
    s.uiChat.Toggle(false); s.say("SYSTEM","Fechada"); s.open(); equal(s.lines("  Novas  "),1)
    s.uiChat.Toggle(false); s.open(); equal(s.lines("  Novas  "),0)
end)

test("aba Sistema: sequência longa de saque vira grupo, abre, recolhe e respeita busca, filtro e marca",function()
    local s=scene()
    s.open("Sistema")
    for i=1,3 do s.say("LOOT",loot(i)) end
    equal(#s.rows(),3); equal(s.redraws(),0)
    for i=4,40 do s.say("LOOT",loot(i)) end
    equal(s.redraws(),1,"a rajada pede um só redesenho")
    s.flush()
    equal(#s.rows(),1)
    assert(s.rows()[1]:find("40 saques: ",1,true) and s.rows()[1]:find("[Item 1]",1,true) and s.rows()[1]:find("[Item 2]",1,true))
    assert(s.rows()[1]:find("[e mais 38]",1,true))
    local link=s.rows()[1]:match("|H(addon:NerdWow:grupo:%d+)|h")
    s.board().scripts.OnHyperlinkClick(s.board(),link,"[e mais 38]","LeftButton")
    equal(#s.rows(),41); assert(s.rows()[1]:find("[Recolher]",1,true)); equal(s.board():AtBottom(),false)
    s.board().scripts.OnHyperlinkClick(s.board(),link,"[Recolher]","LeftButton")
    equal(#s.rows(),1)
    s.say("MONEY","Interrompe"); s.say("LOOT",loot(50)); s.say("LOOT",loot(51)); s.say("LOOT",loot(52)); s.flush()
    equal(#s.rows(),5)
    local search=s.edit(80)
    search:SetText("item 5"); search.scripts.OnTextChanged(search)
    equal(s.lines(" saques: "),0); equal(#s.rows(),4) -- itens 5, 50, 51 e 52
    search:SetText(""); search.scripts.OnTextChanged(search)
    local m=s.n.ChatSystem.New()
    for i=1,10 do m.Add({type="saque",text=loot(i)}) end
    m.unread=5; m.Enter()
    local list=m.Lines("")
    equal(#list,3); equal(list[1].total,5); equal(list[2].kind,"novas"); equal(list[3].total,5)
    m.Leave(); m.Add({type="saque",protected=true}); for i=1,3 do m.Add({type="saque",text=loot(i)}) end
    list=m.Lines(""); equal(#list,5); equal(list[1].total,10)
end)

test("aba Sistema: a mensagem longa continua embaixo do próprio texto, com qualquer texto e formato de hora",function()
    local LONG="O servidor será reiniciado em quinze minutos para manutenção. Termine as masmorras em andamento e guarde os itens no banco antes do desligamento. "
    for _,text in ipairs({85,100,130}) do for _,chat in ipairs({80,100,160}) do for _,clock in ipairs({"off","hm","hms"}) do
        local s=scene()
        assert(s.settings.Set("textSize",text)); assert(s.settings.Set("chatSize",chat)); assert(s.settings.Set("chatTs",clock))
        s.say("SYSTEM",LONG:rep(4)); s.say("LOOT","Você recebe saque: |cffa335ee|Hitem:5|h["..("Cinturão do Guardião "):rep(8).."]|h|r x1.")
        s.say("MONEY",LONG); s.say("SKILL","Uma linha.")
        s.open("Sistema"); s.tab("Geral").scripts.OnClick(); s.tab("Sistema").scripts.OnClick()
        local shown,list=s.draw()
        local label=text.."% e chat "..chat.."% com hora "..clock
        local previous
        for i,line in ipairs(shown) do
            near(line.x,list.column,label..": texto fora da coluna")
            near(line.x+line.body.width,list.width,label..": largura do texto")
            assert(line.head and line.head.shown,label..": sem hora e ícone")
            local p=line.head.points[1]
            equal(p[3],"TOPLEFT"); near(p[4],-list.column,label..": hora fora da margem"); equal(p[5],0)
            assert(line.head:GetUnboundedStringWidth()<list.column,label..": a hora invade o texto")
            equal(line.head.text:find("|cffb5acbf",1,true)~=nil,clock~="off",label)
            equal(line.head.size,line.body.size); assert(line.body.wrap and line.body.nonSpaceWrap)
            if previous then near(line.y,previous.y+previous.body:GetStringHeight()+list.spacing,label..": sobreposição") end
            previous=line
        end
        equal(shown[1].item.text,"Uma linha."); near(shown[1].body:GetStringHeight(),shown[1].body.size*1.4,"uma linha")
        assert(shown[2].body:GetStringHeight()>shown[1].body:GetStringHeight(),label..": a mensagem longa não quebrou")
    end end end
end)

test("aba Sistema: alinhamento com duas linhas, vínculo na quebra, busca, grupo aberto e marca Novas",function()
    local s=scene()
    s.say("SYSTEM","Antiga"); s.open("Sistema"); s.tab("Geral").scripts.OnClick()
    for i=1,5 do s.say("LOOT",i==2 and "Você recebe saque: |cffa335ee|Hitem:2|h["..("Cinturão do Guardião "):rep(7).."]|h|r." or loot(i)) end
    s.tab("Sistema").scripts.OnClick()
    local shown,list=s.draw()
    equal(#shown,3)
    equal(shown[2].item.head,nil); equal(shown[2].head,nil); equal(shown[2].x,0); near(shown[2].body.width,list.width,"marca Novas")
    near(shown[1].x,list.column,"grupo"); assert(shown[1].body:GetStringHeight()>shown[1].body.size*2,"o grupo com vínculo longo não quebrou")
    local link=shown[1].body.text:match("|H(addon:NerdWow:grupo:%d+)|h")
    list.scripts.OnHyperlinkClick(list,link,"[e mais 3]","LeftButton"); s.draw()
    equal(#list.items,8); equal(list:GetScrollOffset(),2,"a linha do grupo saiu do lugar")
    list:ScrollToBottom()
    shown=s.draw()
    for i=1,5 do
        near(shown[i].x,list.column+list.size*2,"item do grupo"); near(shown[i].x+shown[i].body.width,list.width,"largura do item")
        near(shown[i].head.points[1][4],-list.column,"hora do item")
    end
    near(shown[6].x,list.column,"linha do grupo aberto")
    -- O vínculo que quebra continua inteiro num texto só, e o clique chega com o endereço dele.
    local wrapped=shown[4]; equal(select(2,wrapped.body.text:gsub("|Hitem:2|h","")),1)
    assert(wrapped.body:GetStringHeight()>wrapped.body.size*2)
    local opened
    s.r.env.SetItemRef=function(value) opened=value end
    list.scripts.OnHyperlinkClick(list,"item:2","[Cinturão]","LeftButton"); equal(opened,"item:2")
    equal(list.clips,true); equal(list.links,true)
    -- Duas linhas exatas, rolagem até a primeira mensagem e volta.
    local one=shown[1].body
    local fit=math.floor((list.width-list.column)/(one.size*.5))
    s.say("MONEY",("a"):rep(fit)); s.say("MONEY",("a"):rep(fit+1)); shown=s.draw()
    near(shown[2].body:GetStringHeight(),one.size*1.4,"cabe em uma"); near(shown[1].body:GetStringHeight(),one.size*2.8+list.spacing,"duas linhas")
    for _=1,30 do list.scripts.OnMouseWheel(list,1) end
    shown=s.draw(); equal(#shown,1); assert(shown[1].item.text:find("Antiga",1,true)); near(shown[1].x,list.column)
    list.scripts.OnMouseWheel(list,-1); equal(list:GetScrollOffset(),#list.items-2); list:ScrollToBottom()
    local search=s.edit(80)
    search:SetText("guardiao"); search.scripts.OnTextChanged(search)
    shown=s.draw(); equal(#shown,1); near(shown[1].x,list.column,"busca"); assert(shown[1].body.text:find("|cffffd06b",1,true) and not shown[1].head.text:find("ffd06b",1,true))
    -- As outras abas continuam na lista do jogo.
    s.tab("Geral").scripts.OnClick(); equal(s.board(),s.log); equal(list.shown,false); equal(s.log.shown,true)
    s.uiChat.Toggle(false); equal(#list.items,0)
end)

test("aba Sistema: limite de linhas, contagem por tipo e leitura parada na mesma linha",function()
    local s=scene()
    local m=s.n.ChatSystem.New()
    for i=1,900 do m.Add({type=i%3==0 and "saque" or "sistema",text="linha "..i}) end
    equal(#m.rows,250); equal(m.rows[1].text,"linha 651")
    equal(m.counts.saque+m.counts.sistema,250); equal(m.counts.addon,0)
    s.open("Sistema")
    for i=1,250 do s.say("SYSTEM","Linha "..i) end
    for _=1,20 do s.board().scripts.OnMouseWheel(s.board(),1) end
    local offset=s.board():GetScrollOffset()
    local reading=s.rows()[#s.rows()-offset]
    assert(reading:find("Linha 230",1,true))
    -- Receber sem redesenhar e redesenhar quando as linhas antigas saem: nos dois casos, a mesma linha no fim da vista.
    for i=251,300 do s.say("SYSTEM","Linha "..i) end
    equal(s.redraws(),1); s.flush()
    equal(#s.rows(),250)
    assert(s.rows()[#s.rows()-s.board():GetScrollOffset()]:find("Linha 230",1,true),"perdeu a linha que estava lendo")
    for i=301,2000 do s.say("SYSTEM","Linha "..i) end
    assert(#s.rows()<=s.n.ChatSystemView.LINES)
    s.flush(); equal(#s.rows(),250)
end)

test("aba Sistema: texto protegido só é exibido, sem busca, grupo, conteúdo guardado nem gravação",function()
    local s=scene()
    local function refuse() error("leitura de texto protegido") end
    local trap=setmetatable({}, {__tostring=refuse,__concat=refuse,__index=refuse,__len=refuse,__eq=refuse,__lt=refuse})
    s.r.env.issecretvalue=function(v) return rawequal(v,trap) end
    local before=t.serialize(s.root)
    s.uiChat.Receive("CHAT_MSG_SYSTEM",trap,trap)
    s.uiChat.Receive("CHAT_MSG_ACHIEVEMENT","%s conquistou [X]!",trap)
    equal(t.serialize(s.root),before)
    s.open("Sistema 2")
    equal(s.lines("Mensagem protegida pelo jogo."),2)
    s.uiChat.Receive("CHAT_MSG_SKILL",trap,"")
    for _=1,5 do s.uiChat.Receive("CHAT_MSG_LOOT",trap,"") end
    s.flush()
    equal(s.lines("Mensagem protegida pelo jogo."),8); equal(s.lines(" saques: "),0)
    equal(s.chip("Perícia").text,"Perícia 1"); equal(s.chip("Saque").text,"Saque 5")
    assert(s.region(trap),"o texto aparece na linha de aviso")
    -- A cópia da janela padrão não toca em nada protegido.
    s.native:AddMessage(trap); s.native:AddMessage("x",1,1,1,trap); s.native:AddMessage("x",1,1,1,nil,nil,nil,trap)
    equal(s.chip("Addons").text,"Addons 0")
    local search=s.edit(80)
    search:SetText("protegida"); search.scripts.OnTextChanged(search)
    equal(#s.rows(),0)
    search:SetText(""); search.scripts.OnTextChanged(search)
    s.uiChat.Toggle(false)
    assert(not s.region(trap),"texto protegido ficou na janela fechada")
    for _,text in ipairs({"CHAT_MSG","conquistou","Bem-vindo"}) do assert(not t.serialize(s.root):find(text,1,true)) end
end)

test("aba Sistema: a cópia da janela padrão não a altera e não repete o que veio por evento",function()
    local s=scene()
    local function fields() local list={} for key in pairs(s.native) do list[#list+1]=tostring(key) end table.sort(list) return table.concat(list,",") end
    local before=fields()
    local a,b=s.native:AddMessage("Aviso de addon",1,.5,.2)
    equal(a,"original"); equal(b,7); equal(fields(),before)
    equal(s.native.lines[1].n,4); equal(s.native.lines[1][1],"Aviso de addon")
    s.native:AddMessage("Saque",0,1,0,2)                                   -- já veio por CHAT_MSG_LOOT
    s.native:AddMessage("Reputação",0,1,0,4)                               -- tipo do jogo fora desta entrega
    s.native:AddMessage("Fala",1,1,1,3,0,0,"CHAT_MSG_SAY",{})              -- conversa
    s.native:AddMessage("Fala sem tipo",1,1,1,nil,0,0,"CHAT_MSG_SAY",{})
    s.native:AddMessage(""); s.native:AddMessage(nil)
    -- Sistema por evento antes, por evento depois e só na janela padrão.
    s.say("SYSTEM","Antes"); s.native:AddMessage("Antes",1,1,0,1)
    s.native:AddMessage("Depois",1,1,0,1); s.say("SYSTEM","Depois")
    s.native:AddMessage("Só na janela",1,1,0,1)
    s.flush()
    s.now=101
    s.native:AddMessage("Antes",1,1,0,1); s.flush()                        -- outro momento, sem evento: é mensagem nova
    s.open("Sistema 5")
    for text,total in pairs({["Aviso de addon"]=1,Antes=2,Depois=1,["Só na janela"]=1,["Reputação"]=0,Fala=0}) do equal(s.lines(text),total,text) end
    -- Sessenta textos no mesmo quadro continuam sem repetição.
    for i=1,60 do s.say("SYSTEM","Lote "..i) end
    for i=1,60 do s.native:AddMessage("Lote "..i,1,1,0,1) end
    s.flush(); equal(s.lines("Lote "),60)
end)

test("janela do chat: seis abas pela largura do texto, duas linhas quando não cabem e altura mínima pelo texto",function()
    local s=scene()
    local System=s.n.ChatSystem
    local spots,rows=System.Tabs({40,50,45,80,70,60},600,20)
    equal(rows,1); near(spots[6].x+spots[6].w,600,"fim da linha"); assert(spots[4].w>spots[1].w)
    spots,rows=System.Tabs({40,50,45,80,70,60},400,20)
    equal(rows,2); equal(spots[4].x,0); equal(spots[4].y,1); near(spots[1].w,400/3)
    s.open("Sistema")
    local P,id=s.n.Pieces,"chatWindow"
    local function least(size)
        assert(s.settings.Set("chatSize",size))
        return P.Place(id,1920,1080,s.n.FontAPI.Scale(100),{},{}).limits.minHeight
    end
    local em=s.n.FontAPI.Scale(100).winRow
    near(least(160),math.min(18.5*1.6*em,34*em,1080*.65),"160%"); assert(least(160)>least(100))
    near(least(80),math.min(34*em,1080*.65)*.58,"80%")
    -- Janela no mínimo com 160%: a janela cresce sozinha e o texto não encolhe.
    assert(s.settings.Set("chatSize",100)); assert(s.profiles.SetPieces({chatWindow={w=1,h=1}}))
    local frame=s.r.env.NerdWowChat
    local small=frame.height
    assert(s.settings.Set("chatSize",160))
    assert(frame.height>small,"a altura mínima não acompanhou o texto")
    local function text(name) return s.tab(name).label end
    local size=text("Geral").size or text("Geral").fontSize
    for i=1,300 do s.say("SYSTEM","x"..i) end
    s.tab("Geral").scripts.OnClick()
    for i=1,300 do s.say("SYSTEM","x"..i); s.say("GUILD","y"..i,"Nome"); s.say("PARTY","y"..i,"Nome") end
    equal(text("Geral").size or text("Geral").fontSize,size,"a letra da aba mudou")
    local y={}
    for _,name in ipairs({"Geral","Guilda","Grupo","Sussurros","Comércio","Sistema"}) do
        local tab=s.tab(name)
        y[#y+1]=tab.points[1][5]
        assert(tab.label:GetUnboundedStringWidth()<=tab.width+.01,name.." não cabe na aba")
    end
    equal(y[1],y[3]); equal(y[4],y[6]); assert(y[4]<y[1],"as abas não passaram para duas linhas")
end)

test("chat vínculos: Shift + clique da lista e das bolsas entra só no campo em foco e cabe em 255 bytes",function()
    local s=scene()
    s.say("LOOT",loot(9)); s.open("Sistema")
    local input=s.edit(255)
    local link=loot(9):match("|cff.-|h|r")
    local sent=0
    s.r.env.C_ChatInfo={SendChatMessage=function() sent=sent+1 end,InChatMessagingLockdown=function() return false end}
    s.r.env.SetItemRef=function() error("Shift + clique abriu a dica") end
    local click=s.board().scripts.OnHyperlinkClick
    local util=s.r.env.ChatFrameUtil
    s.shift=true
    click(s.board(),"item:9::::",link,"LeftButton"); equal(util.InsertLink(link),false); equal(input:GetText(),"")
    input:SetFocus()
    click(s.board(),"item:9::::",link,"LeftButton"); equal(input:GetText(),link)
    equal(util.InsertLink(link),false,"o retorno do jogo mudou"); equal(input:GetText(),link.." "..link)
    input:SetText("Olha isto "); click(s.board(),"item:9","[Item 9]","LeftButton"); equal(input:GetText(),"Olha isto |Hitem:9|h[Item 9]|h")
    -- A lista clareia o raro e realça a busca; o campo recebe o vínculo como veio do jogo.
    for _,color in ipairs({"|cff0070dd","|cnIQ4:"}) do
        local rare=color.."|Hitem:77|h[Pedra Rara]|h|r"
        s.say("LOOT","Você recebe saque: "..rare.." x3.")
        local search=s.edit(80)
        search:SetText("pedra"); search.scripts.OnTextChanged(search)
        local line=s.rows()[#s.rows()]
        assert(not line:find(rare,1,true) and line:find("|cff"..(color=="|cnIQ4:" and "d094ff" or "62aaff"),1,true),line)
        input:SetFocus(); input:SetText("")
        click(s.board(),"item:77",line:match("|H.-|h.-|h"),"LeftButton"); equal(input:GetText(),rare)
        search:SetText(""); search.scripts.OnTextChanged(search)
    end
    local long=string.rep("a",250)
    input:SetText(long); equal(util.InsertLink(link),false); equal(input:GetText(),long); assert(s.region("O vínculo não cabe na mensagem."))
    local trap={}; s.r.env.issecretvalue=function(v) return v==trap end
    util.InsertLink(trap); util.InsertLink(nil); equal(input:GetText(),long); equal(sent,0)
    -- O jogo devolve o vínculo com outro código de cor: a confirmação ainda limpa o campo.
    input:SetText("/s "..link); input.scripts.OnEnterPressed(input); equal(sent,1)
    s.say("SAY",(link:gsub("|cff1eff00","|cnIQ2:")),"Aurora"); equal(input:GetText(),"")
end)

-- Ordem -----------------------------------------------------------------------------------------------------------
test("janela do chat: parada fica abaixo; em uso ou digitando vem para a frente; mensagem nova não muda a ordem",function()
    local s=scene()
    local W=s.n.Window
    s.open("Sistema")
    local chat,input,search=s.r.env.NerdWowChat,s.edit(255),s.edit(80)
    local function window(name)
        local f=s.r.env.CreateFrame("Frame",name,s.r.parent); f:Show(); W.RaiseOnClick(f,f); W.Front(f); return f
    end
    local changes=0
    local set=chat.SetFrameLevel
    chat.SetFrameLevel=function(self,value) changes=changes+1; set(self,value) end
    local function above(a,b,label) assert(a:GetFrameLevel()>b:GetFrameLevel(),label) end
    local one=window("JanelaUm"); above(one,chat,"abrir outra janela deixou o chat na frente")
    local two=window("JanelaDois"); above(two,one,"ordem do ADR-020"); above(one,chat,"chat parado")
    equal(chat:GetFrameLevel(),W.STACK.low)
    changes=0
    for i=1,30 do s.say("SYSTEM","Nova "..i); s.say("WHISPER","Oi "..i,"Luz-Reino"); s.native:AddMessage("Aviso "..i) end
    s.flush(); equal(changes,0,"mensagem nova mexeu na ordem"); above(one,chat,"mensagem nova trouxe o chat")
    s.mouse(s.board()); above(chat,two,"clique no chat"); equal(changes,1,"um clique, uma troca")
    s.mouse(s.board()); equal(changes,1,"clique repetido mexeu no nível")
    s.mouse(one); above(one,two,"clique na outra"); above(two,chat,"o chat não desceu")
    s.board().scripts.OnMouseWheel(s.board(),1); above(chat,one,"a roda é uso")
    s.mouse(nil); above(two,chat,"clique no mundo")
    -- Digitando: outra janela aberta ou clicada fica logo abaixo.
    input:SetFocus(); above(chat,one,"cursor no campo")
    input:SetText("Rascunho")
    W.Front(two); above(chat,two,"abriu outra janela durante a digitação"); above(two,one,"ordem das outras")
    s.mouse(one); above(chat,one,"clique fora durante a digitação"); above(one,two,"ordem das outras")
    equal(input:GetText(),"Rascunho"); assert(input:HasFocus(),"perdeu o cursor")
    input.scripts.OnEscapePressed(input); above(two,chat,"Esc depois do uso em outra janela"); equal(input:GetText(),"Rascunho")
    search:SetFocus(); above(chat,one,"cursor na busca"); search:ClearFocus(); above(chat,one,"o último uso foi no chat")
    W.Front(one); above(one,chat,"desce com outra janela"); equal(input:GetText(),"Rascunho")
    -- Abertura pelo jogador fica na frente; a do alfinete fica embaixo.
    s.uiChat.Toggle(false); s.uiChat.Toggle(true); above(chat,one,"aberto pelo jogador")
    s.uiChat.Toggle(false); s.uiChat.Toggle(true,true); above(two,chat,"aberto pelo alfinete"); equal(input:GetText(),"Rascunho")
    -- Combate: a janela com botões seguros não muda de nível, e o chat continua cabendo embaixo.
    one.protected=true; one.IsProtected=function() return true end
    s.combat=true
    local level=one:GetFrameLevel()
    one.SetFrameLevel=function() error("nível mudado em combate") end
    s.mouse(chat); above(chat,one,"uso na luta"); s.mouse(nil); above(one,chat,"parado na luta"); equal(one:GetFrameLevel(),level)
    equal(s.nui and s.nui.Surface().root:GetFrameStrata() or "TOOLTIP","TOOLTIP")
    equal(chat:GetFrameStrata(),"HIGH")
end)

-- Posição ---------------------------------------------------------------------------------------------------------
local SCREENS={{1280,720},{1920,1080},{3440,1440},{1024,768}}
local function old(n,w,h,entry)
    -- Regra de antes: 2,5% da largura e base a 16% da altura.
    local sizes=n.FontAPI.Scale(100)
    local width,height=math.min(w*.94,sizes.winRow*49),math.min(h*.65,sizes.winRow*34)
    return w*.025+(entry.x or 0)*h/100,h-height-h*.16-(entry.y or 0)*h/100
end
test("posição do chat: padrão novo e conversão exata de quem já arrastou, em quatro telas",function()
    for _,size in ipairs(SCREENS) do
        local w,h=size[1],size[2]
        local s=scene({screen=size})
        local sizes=s.n.FontAPI.Scale(100)
        local p=s.n.Pieces.Place("chatWindow",w,h,sizes,{},{})
        near(p.left,1.4*math.min(w/100,1.7778*h/100),"esquerda"); near(h-p.top-p.height,h*.22,"base")
        for _,entry in ipairs({{x=10},{y=-4},{x=3,y=7,scale=.9},{x=0,y=12,w=80,h=40}}) do
            local left,top=old(s.n,w,h,entry)
            local scale=entry.scale or 1
            local moved=s.n.Pieces.Place("chatWindow",w,h,sizes,{chatWindow=s.uiChat.Converted(entry,w,h)},{})
            near(moved.left,left,w.." esquerda")
            local base=top+math.min(h*.65,sizes.winRow*34)
            near(moved.top+moved.height,base,w.." base"); near(moved.scale,scale)
        end
        for _,entry in ipairs({{scale=1.1},{w=60,h=40},{alpha=.5}}) do equal(s.uiChat.Converted(entry,w,h),entry) end
        equal(s.uiChat.Converted(nil,w,h),nil)
    end
end)

test("posição do chat: cada perfil converte uma única vez, também ao importar um código antigo",function()
    local function place(s) return s.n.Pieces.Place("chatWindow",1920,1080,s.n.FontAPI.Scale(100),s.profiles.Pieces(),{}) end
    local s=scene({before=function(s)
        assert(s.profiles.Create("Arrastado")); assert(s.profiles.SetPieces({chatWindow={x=20,y=5},quest={x=3}}))
        assert(s.settings.Set("chatPlaced",false))
        assert(s.profiles.Create("Intacto")); assert(s.profiles.SetPieces({chatWindow={w=60}})); assert(s.settings.Set("chatPlaced",false))
    end})
    equal(s.settings.Read("chatPlaced"),true); equal(s.profiles.Pieces().chatWindow.x,nil); equal(s.profiles.Pieces().chatWindow.w,60)
    assert(s.profiles.Use("Arrastado"))
    local left,top=old(s.n,1920,1080,{x=20,y=5})
    near(place(s).left,left); near(place(s).top,top); equal(s.profiles.Pieces().quest.x,3)
    local x=s.profiles.Pieces().chatWindow.x
    for _=1,3 do assert(s.profiles.Use("Intacto")); assert(s.profiles.Use("Arrastado")) end
    s.uiChat.Initialize(s.settings,s.profiles)
    equal(s.profiles.Pieces().chatWindow.x,x,"converteu de novo")
    -- Código novo leva o campo e não converte; código antigo não tem o campo.
    local code=s.profiles.Export()
    assert(code:find("chatPlaced=1",1,true)); assert(s.profiles.Import(code)); near(place(s).left,left)
    local values=s.n.Profiles.Decode(code); values.chatPlaced=nil
    local previous=s.n.Profiles.Encode(values,{chatWindow={x=20,y=5}})
    assert(not previous:find("chatPlaced",1,true)); assert(s.profiles.Import(previous)); near(place(s).left,left,"código antigo"); near(place(s).top,top)
    equal(s.settings.Read("chatPlaced"),true)
    assert(s.profiles.Restore()); near(place(s).left,1.4*19.2)
    -- Perfil gravado antes do campo existir.
    local n=t.core()
    local _,root=n.Settings.Open({schemaVersion=1,profiles={Antigo={values={chatPinned=true},pieces={chatWindow={x=9}}},Vazio={pieces={chatWindow={x=9}}}}})
    equal(root.profiles.Antigo.values.chatPlaced,false); equal(root.profiles.Vazio.values.chatPlaced,false)
    local _,fresh=n.Settings.Open({}); equal(fresh.chatPlaced,true)
end)

test("posição do chat: aceita qualquer lugar da tela larga e volta pelo menu Restaurar posição",function()
    local s=scene({screen={3440,1440}})
    local P,sizes=s.n.Pieces,s.n.FontAPI.Scale(100)
    s.open()
    local width=P.Place("chatWindow",3440,1440,sizes,{},{}).width
    for _,target in ipairs({{0,0},{3440-width,10},{1700,300}}) do
        local layer=assert(P.MoveTo("chatWindow",3440,1440,sizes,s.profiles.Pieces(),{},target[1],target[2]))
        assert(s.profiles.SetPieces(layer))
        local p=P.Place("chatWindow",3440,1440,sizes,s.profiles.Pieces(),{})
        near(p.left,target[1],"esquerda"); near(p.top,target[2],"alto")
        -- O mesmo lugar depois de sair e entrar, e pelo código do perfil.
        local _,pieces=s.n.Profiles.Decode(s.profiles.Export())
        near(P.Place("chatWindow",3440,1440,sizes,pieces,{}).left,target[1],"código do perfil")
    end
    s.n.Window.profiles=s.profiles
    assert(s.n.Window.Restore("chatWindow")); equal(s.profiles.Pieces().chatWindow,nil)
end)

test("autoteste: cenas da aba Sistema com dados fictícios, sem tocar nas mensagens do jogador",function()
    local s=scene()
    s.say("SYSTEM","Privada"); s.open("Sistema")
    for index=12,13 do
        local frame,tab,_,list=s.uiChat.UseFixture(index)
        s.draw()
        local shown,long,clear=list.Measure()
        assert(shown>0 and clear); assert(index==12 or long>0,"a janela menor não mostra mensagem com mais de uma linha")
        assert(frame:IsShown()); equal(#tab.rows,#s.uiChat.SystemSample); assert(tab.mark)
        for _,entry in ipairs(s.n.ChatSystem.Types) do assert(tab.counts[entry.id]>0,entry.id.." fora da cena") end
        equal(s.lines("Privada"),0); equal(s.lines("12 saques: "),1); equal(s.lines("  Novas  "),1); equal(s.lines("Mensagem protegida"),1)
        s.native:AddMessage("Durante "..index); equal(s.lines("Durante"),0)
        local input=s.edit(255); input:SetFocus(); equal(s.uiChat.Insert("|Hitem:1|h[x]|h"),false); input:ClearFocus()
    end
    s.uiChat.UseFixture(nil); equal(s.lines("Privada"),1); equal(s.lines("Durante"),2)
end)

test("aba Sistema: custo de uma rajada com a janela aberta e fechada dentro do limite",function()
    local KINDS={"SYSTEM","LOOT","LOOT","LOOT","LOOT","LOOT","MONEY","COMBAT_XP_GAIN"}
    for _,open in ipairs({false,true}) do
        local s=scene()
        if open then s.open("Sistema") end
        for i=1,300 do s.say("SYSTEM","Aquecimento "..i) end
        s.flush()
        collectgarbage("collect")
        local samples,total={},0
        for i=1,2000 do
            local start=os.clock()
            s.say(KINDS[i%#KINDS+1],i%2==0 and loot(i) or "Mensagem "..i)
            s.native:AddMessage("Aviso "..i)
            -- Um quadro a cada 5 mensagens e um redesenho a cada 15, como numa rajada de 60 por segundo.
            if i%15==0 then s.flush() elseif i%5==0 then s.frame() end
            if open and i%5==0 then s.draw() end
            samples[i]=(os.clock()-start)*1000; total=total+samples[i]
        end
        table.sort(samples)
        local average,p95=total/#samples,samples[math.ceil(#samples*.95)]
        print(string.format("aba Sistema, janela %s: média %.4f ms, p95 %.4f ms, pico %.2f ms em 2.000 mensagens e 2.000 avisos",
            open and "aberta" or "fechada",average,p95,samples[#samples]))
        assert(average<=.2,"média acima de 0,2 ms: "..average); assert(p95<=2,"p95 acima de 2 ms: "..p95)
    end
end)
