local t=...
local test,equal=t.test,t.equal

test("chat: destinos e abreviações dos eventos de jogadores",function()
    local chat=t.core().Chat
    local expected={SAY=1,YELL=1,EMOTE=1,TEXT_EMOTE=1,CHANNEL=1,GUILD=2,OFFICER=2,
        PARTY=3,PARTY_LEADER=3,RAID=3,RAID_LEADER=3,RAID_WARNING=3,INSTANCE_CHAT=3,
        INSTANCE_CHAT_LEADER=3,WHISPER=4,WHISPER_INFORM=4,BN_WHISPER=4,BN_WHISPER_INFORM=4,
        SYSTEM=6,LOOT=6,MONEY=6,CURRENCY=6,COMBAT_XP_GAIN=6,SKILL=6,ACHIEVEMENT=6,GUILD_ACHIEVEMENT=6}
    for _,event in ipairs(chat.Events) do
        local index,channel,kind=chat.Route(event,1,3)
        equal(index,expected[kind]); assert(channel~="")
        expected[kind]=nil
    end
    equal(next(expected),nil)
    equal(chat.Route("CHAT_MSG_CHANNEL",2,6),5)
    equal(chat.Route("CHAT_MSG_CHANNEL",42,1),5)
    equal(chat.Route("CHAT_MSG_CHANNEL",0,2),1)
    equal(chat.Route("CHAT_MSG_MONSTER_SAY"),nil)
end)

test("chat: rajada limitada por aba, busca literal, citação e não lidas",function()
    local chat=t.core().Chat
    local m=chat.New()
    for i=1,2000 do m.Add(1,{sender="P",text="linha "..i}) end
    equal(#m.tabs[1].rows,chat.LIMIT)
    equal(m.tabs[1].rows[1].text,"linha 1751")
    equal(m.Total(),250)
    m.visible=true
    m.Select(1,"")
    equal(m.Total(),0)
    m.bottom=false
    m.Add(1,{sender="Ágata",text="Expedição, Olívia!"},"olivia")
    m.Add(2,{sender="P",text="Outra"})
    equal(m.Total(),2)
    m.Select(1,"expedicao")
    local row=m.tabs[1].rows[250]
    assert(row.mention and m.Matches(row))
    assert(not m.Matches(m.tabs[1].rows[1]))
    m.Select(1,"[")
    assert(not m.Matches(row))
    m.Select(1,"agata")
    assert(m.Matches(row))
    m.Select(1,"")
    equal(m.Total(),1)
    m.Add(1,{sender="P",text="Olívias"},"olivia")
    assert(not m.tabs[1].rows[250].mention)
end)

test("chat: eventos reais simulados não entram nas cinco raízes salvas",function()
    local c=t.client()
    c.start()
    local ui=c.namespace.ChatUI
    local function saved()
        return t.serialize({c.saved(),c.settings(),c.diagnostics(),c.env.NerdWow_Inventory,c.env.NerdWow_SelfTest})
    end
    local before=saved()
    local trap=setmetatable({}, {__tostring=function() error("leitura secreta") end,
        __concat=function() error("concatenação secreta") end,__index=function() error("acesso secreto") end})
    c.env.issecretvalue=function(v) return v==trap end
    ui.Receive("CHAT_MSG_GUILD",trap,"Teste")
    ui.Receive("CHAT_MSG_GUILD","Teste",trap)
    ui.Receive("CHAT_MSG_CHANNEL","TextoPrivado","NomePrivado",nil,nil,nil,nil,2,4)
    equal(ui.Unread(),2)
    equal(ui.IsShown(),false)
    equal(saved(),before)
    assert(not saved():find("TextoPrivado",1,true) and not saved():find("NomePrivado",1,true))
end)

-- prepare(env, cena): o que o cliente já tem antes de o chat iniciar.
local function scene(prepare)
    local s=t.configuration.cornersScene()
    local env=s.r.env
    env.UnitName=function() return "Aurora" end
    env.date=function() return "12:34" end
    env.ChatTypeInfo={GUILD={r=.3,g=1,b=.4}}
    env.RAID_CLASS_COLORS={MAGE={colorStr="ff69ccf0"}}
    env.GetPlayerInfoByGUID=function() return "Mago","MAGE" end
    local create=env.CreateFrame
    env.CreateFrame=function(kind,...)
        local f=create(kind,...)
        if kind=="EditBox" then
            function f:SetMaxBytes(value) self.maxBytes=value end
        end
        function f:SetHyperlinksEnabled(enabled) self.links=enabled end
        if kind=="ScrollingMessageFrame" then
            s.log=f
            f.rows={}
            function f:SetMaxLines(n) self.limit=n; while #self.rows>n do table.remove(self.rows,1) end end
            function f:SetFading(enabled) assert(not enabled) end
            function f:SetHyperlinksEnabled(enabled) self.links=enabled end
            function f:Clear() self.rows={}; self.offset=0; self.bottom=true end
            function f:AddMessage(text)
                self.rows[#self.rows+1]=text
                -- Como no jogo: quem está lendo acima do fim continua na mesma linha.
                if (self.offset or 0)>0 then self.offset=self.offset+1 end
                if #self.rows>self.limit then table.remove(self.rows,1) end
            end
            function f:AtBottom() return self.bottom end
            function f:ScrollToBottom() self.bottom=true; self.offset=0 end
            function f:ScrollUp() self.bottom=false; self.offset=(self.offset or 0)+1 end
            function f:ScrollDown() self.bottom=true; self.offset=0 end
            function f:GetScrollOffset() return self.offset end
            function f:SetScrollOffset(value) self.offset=value; self.bottom=value==0 end
            function f:GetSpacing() return 2 end
            local set=f.SetFont
            function f:SetFont(...)
                self.kind="FontString"
                local result=set(self,...)
                self.kind="ScrollingMessageFrame"
                return result
            end
        end
        return f
    end
    s.uiChat=s.n.ChatUI
    if prepare then prepare(env,s) end
    s.uiChat.Initialize(s.settings,s.profiles)
    return s
end

test("chat regressão: mensagens próprias e destinatários não somam não lidas",function()
    local s=scene()
    local ui=s.uiChat
    s.r.env.UnitGUID=function() return "Player-1" end
    s.r.env.GetNormalizedRealmName=function() return "Reino" end
    ui.Receive("CHAT_MSG_SAY","Teste","Aurora")
    ui.Receive("CHAT_MSG_PARTY","Teste","Aurora-Reino")
    ui.Receive("CHAT_MSG_GUILD","Teste","Aurora-Reino",nil,nil,nil,nil,nil,nil,nil,nil,nil,"Player-1")
    ui.Receive("CHAT_MSG_WHISPER_INFORM","Teste","Outro")
    ui.Receive("CHAT_MSG_BN_WHISPER_INFORM","Teste","|Kq2|k")
    equal(ui.Unread(),0)
    local secret={}
    s.r.env.issecretvalue=function(value) return value==secret end
    ui.Receive("CHAT_MSG_WHISPER_INFORM",secret,secret)
    equal(ui.Unread(),0)
    ui.Receive("CHAT_MSG_SAY","Teste","Aurora",nil,nil,nil,nil,nil,nil,nil,nil,nil,"Player-2")
    ui.Receive("CHAT_MSG_WHISPER","Teste","Aurora")
    equal(ui.Unread(),2)
    ui.Toggle(true)
    equal(#s.log.rows,2)
    s.log.scripts.OnMouseWheel(s.log,1)
    ui.Receive("CHAT_MSG_SAY","Teste","Aurora")
    equal(ui.Unread(),1)
end)

test("chat regressão: emote textual não repete o remetente",function()
    local s=scene()
    s.uiChat.Toggle(true)
    s.uiChat.Receive("CHAT_MSG_TEXT_EMOTE","Luz acena.","Luz")
    assert(s.log.rows[1]:find("Luz acena.",1,true))
    equal(select(2,s.log.rows[1]:gsub("Luz","")),1)
end)

test("chat regressão: emote livre usa espaço sem dois-pontos",function()
    local s=scene()
    s.uiChat.Toggle(true)
    s.uiChat.Receive("CHAT_MSG_EMOTE","acena.","Luz")
    assert(s.log.rows[1]:find("Luz acena.",1,true))
end)

test("chat regressão: Battle.net preserva somente o identificador completo nos dois sentidos",function()
    local s=scene()
    s.uiChat.Toggle(true)
    s.button("Sussurros").scripts.OnClick()
    for _,event in ipairs({"CHAT_MSG_BN_WHISPER","CHAT_MSG_BN_WHISPER_INFORM"}) do
        s.uiChat.Receive(event,"Teste","|Kq2|k")
        local line=s.log.rows[#s.log.rows]
        assert(line:find("] |Kq2|k: ",1,true))
    end
    s.uiChat.Receive("CHAT_MSG_BN_WHISPER","Teste","|Kq2|k|Hitem:1|hX|h")
    assert(s.log.rows[3]:find("||Kq2||k||Hitem:1||hX||h",1,true))
    s.uiChat.Receive("CHAT_MSG_WHISPER","Teste","|Kq2|k")
    assert(s.log.rows[4]:find("||Kq2||k",1,true))
end)

test("chat regressão: linha censurada preserva o texto sem indexar nem destacar",function()
    local s=scene()
    local env=s.r.env
    local calls=0
    env.C_ChatInfo={IsChatLineCensored=function(id) calls=calls+1; return id==42 end}
    s.uiChat.Toggle(true)
    s.uiChat.Receive("CHAT_MSG_SAY","Aurora teste","Luz",nil,nil,nil,nil,nil,nil,nil,nil,42)
    equal(calls,1)
    local line=s.log.rows[1]
    assert(line:find("Aurora teste",1,true) and not line:find("! ",1,true))
    local search
    for _,f in ipairs(s.r.frames) do
        if f.kind=="EditBox" and f.parent==s.log.parent and f.maxLetters==80 then search=f end
    end
    assert(search)
    search:SetText("teste")
    search.scripts.OnTextChanged(search)
    equal(#s.log.rows,0)
    local secret={}
    env.issecretvalue=function(value) return value==secret end
    s.uiChat.Receive("CHAT_MSG_SAY",secret,"Luz",nil,nil,nil,nil,nil,nil,nil,nil,42)
    s.uiChat.Receive("CHAT_MSG_SAY","Teste","Luz",nil,nil,nil,nil,nil,nil,nil,nil,secret)
    equal(calls,1)
    env.C_ChatInfo.IsChatLineCensored=function() return secret end
    s.uiChat.Receive("CHAT_MSG_SAY","Teste","Luz",nil,nil,nil,nil,nil,nil,nil,nil,43)
    equal(#s.log.rows,0)
    env.C_ChatInfo.IsChatLineCensored=function() return false end
    s.uiChat.Receive("CHAT_MSG_SAY","Teste","Luz",nil,nil,nil,nil,nil,nil,nil,nil,44)
    equal(#s.log.rows,1)
end)

test("chat: canto, rolagem, busca, combate e janela fechada sem redesenho",function()
    local s=scene()
    local ui=s.uiChat
    local button=s.ui.Surface().buttons.chat
    ui.Receive("CHAT_MSG_SAY","Olá Aurora","Nome")
    equal(button.unread.text,"1")
    equal(s.log,nil)
    button.scripts.OnClick(button,"LeftButton")
    equal(ui.Unread(),0)
    local log=s.log
    local env=s.r.env
    local opened=0
    env.IsShiftKeyDown=function() return false end
    env.IsControlKeyDown=env.IsShiftKeyDown
    env.IsAltKeyDown=env.IsShiftKeyDown
    env.SetItemRef=function(link) equal(link,"item:1"); opened=opened+1 end
    local click=log.scripts.OnHyperlinkClick
    click(log,"item:1","[Item]","LeftButton")
    click(log,"player:Nome","[Nome]","LeftButton")
    env.IsShiftKeyDown=function() return true end
    click(log,"item:1","[Item]","LeftButton")
    equal(opened,1)
    assert(log.rows[1]:find("Olá Aurora",1,true))
    log.scripts.OnMouseWheel(log,1)
    s.combat=true
    ui.Receive("CHAT_MSG_SAY","Segunda","Nome")
    equal(ui.Unread(),1)
    assert(s.button("1 nova"))
    log.scripts.OnMouseWheel(log,-1)
    equal(ui.Unread(),0)
    button.scripts.OnClick(button,"LeftButton")
    equal(ui.IsShown(),false)
    for i=1,500 do ui.Receive("CHAT_MSG_SAY","Linha "..i,"Nome") end
    equal(#log.rows,0)
    equal(ui.Unread(),250)
    equal(log.scripts.OnUpdate,nil)
    s.combat=false
    ui.Toggle(true)
    equal(#log.rows,250)
    equal(ui.Unread(),0)
    local secret={}
    s.r.env.issecretvalue=function(v) return v==secret end
    ui.Receive("CHAT_MSG_SAY",secret,"Nome")
    assert(s.region(secret))
    ui.Receive("CHAT_MSG_SAY","Texto legível",secret)
    assert(s.region("Texto legível") and not s.region(secret))
    local protected=0
    for _,row in ipairs(log.rows) do
        if row=="Mensagem protegida pelo jogo." then protected=protected+1 end
    end
    equal(protected,1)
    ui.Toggle(false)
    assert(not s.region("Texto legível"))
    ui.Toggle(true)
    assert(not s.region("Texto legível"))
end)

test("chat: perfil, alfinete, classe, isolamento dos exemplos e conteúdo fora das preferências",function()
    local s=scene()
    local ui=s.uiChat
    assert(s.profiles.Copy("Outro"))
    assert(s.profiles.Shared())
    ui.Toggle(true)
    s.button("Guilda").scripts.OnClick()
    s.button("Fixar").scripts.OnClick()
    ui.Receive("CHAT_MSG_GUILD","Privado","Remetente",nil,nil,nil,nil,nil,nil,nil,nil,nil,"Player-1")
    assert(s.log.rows[1]:find("69ccf0",1,true))
    equal(s.settings.Read("chatTab"),2)
    equal(s.settings.Read("chatPinned"),true)
    assert(s.profiles.SetPieces({chatWindow={x=4,y=3,w=55,h=33}}))
    local frame=ui.UseFixture(4)
    assert(frame:IsShown())
    ui.Receive("CHAT_MSG_GUILD","Durante","Remetente")
    for _,text in ipairs(s.log.rows) do assert(not text:find("Remetente",1,true)) end
    ui.UseFixture(nil)
    equal(#s.log.rows,2)
    assert(s.profiles.Use("Outro"))
    equal(ui.IsShown(),false)
    equal(s.settings.Read("chatTab"),1)
    equal(s.profiles.Pieces().chatWindow,nil)
    assert(s.profiles.Use("Padrão"))
    equal(ui.IsShown(),true)
    equal(s.settings.Read("chatTab"),2)
    equal(s.profiles.Pieces().chatWindow.w,55)
    local saved=t.serialize(s.root)
    assert(not saved:find("Remetente",1,true) and not saved:find("Privado",1,true))
end)


test("chat escrita: comandos, limites e histórico em memória",function()
    local chat=t.core().Chat
    for command,kind in pairs(chat.Commands) do
        local result=assert(chat.Parse("/"..command.." teste","SAY"))
        equal(result.kind,kind); equal(result.text,"teste")
    end
    for _,command in ipairs({"w","t","sussurrar"}) do
        local result=assert(chat.Parse("/"..command.." Luz-Reino teste","SAY"))
        equal(result.target,"Luz-Reino"); equal(result.kind,"WHISPER")
    end
    equal(chat.Parse("/r oi","SAY",nil,"Luz").target,"Luz")
    equal(chat.Parse("/7 oi","SAY").target,7)
    for _,text in ipairs({"","   ","/w","/r","/w |Hitem:1 teste","/convite Luz",string.rep("a",256)}) do
        equal(chat.Parse(text,"SAY"),nil)
    end
    assert(chat.Parse(string.rep("a",255),"SAY"))
    local history=chat.History()
    for i=1,35 do history.Add(tostring(i)) end
    equal(history.Move(-1,"rascunho"),"35")
    equal(history.Move(-40,"35"),"6")
    equal(history.Move(40,"6"),"rascunho")
end)

local function writing()
    local s=scene()
    local env=s.r.env
    local calls={}
    env.C_ChatInfo={
        InChatMessagingLockdown=function() return s.locked==true end,
        SendChatMessage=function(text,kind,language,target)
            calls[#calls+1]={text=text,kind=kind,target=target}
            return s.result
        end
    }
    env.IsInGuild=function() return true end
    env.C_GuildInfo={IsGuildOfficer=function() return true end}
    env.LE_PARTY_CATEGORY_INSTANCE=2
    env.IsInGroup=function() return true end
    env.IsInRaid=function() return s.raid end
    env.GetChannelList=function() return 7,"Geral",false,8,"Fora",true end
    s.uiChat.Toggle(true)
    local input
    for _,f in ipairs(s.r.frames) do
        if f.kind=="EditBox" and f.maxLetters==255 then input=f end
    end
    assert(input)
    equal(input.maxBytes,255)
    return s,input,calls
end

test("chat escrita: ação direta, confirmação, recusa e canal removido",function()
    local s,input,calls=writing()
    local function enter(text)
        input:SetText(text)
        input.scripts.OnEnterPressed(input)
    end
    for _,name in ipairs({"Dizer","Gritar","Grupo","Instância","Guilda","Oficial","7. Geral"}) do
        assert(s.button(name),name)
    end
    assert(not s.button("8. Fora"))
    enter("/g")
    equal(#calls,0)
    enter("Mensagem")
    equal(calls[1].kind,"GUILD")
    equal(#s.log.rows,0)
    equal(input:GetText(),"Mensagem")
    s.uiChat.Receive("CHAT_MSG_GUILD","Mensagem","Aurora")
    equal(input:GetText(),"")
    input.scripts.OnArrowPressed(input,"UP")
    equal(input:GetText(),"Mensagem")
    input.scripts.OnArrowPressed(input,"DOWN")
    equal(input:GetText(),"")
    s.locked=true
    enter("Bloqueada")
    equal(input:GetText(),"Bloqueada")
    s.locked=false
    s.combat=true
    enter("Combate")
    equal(#calls,1)
    s.combat=false
    enter("/comando teste")
    equal(input:GetText(),"/comando teste")
    enter("/7")
    s.r.env.GetChannelList=function() end
    enter("Fora")
    equal(#calls,1)
    equal(input:GetText(),"Fora")
    assert(not s.button("7. Geral"))
    s.result=false
    enter("/s teste")
    equal(input:GetText(),"/s teste")
    equal(#calls,2)
    s.result=nil
    s.raid=true
    enter("/ra teste")
    equal(calls[3].kind,"RAID")
    input:SetText("/w Luz-Reino oi")
    s.button("Enviar").scripts.OnClick()
    equal(calls[4].target,"Luz-Reino")
    equal(calls[4].kind,"WHISPER")
    input:SetFocus()
    input.scripts.OnEscapePressed(input)
    assert(not input:HasFocus())
    input:SetFocus()
    s.uiChat.ReleaseFocus()
    assert(not input:HasFocus())
    input:SetFocus()
    s.uiChat.Toggle(false)
    assert(not input:HasFocus())
    assert(not t.serialize(s.root):find("Luz%-Reino"))
    s.uiChat.Toggle(true)
    equal(input:GetText(),"/w Luz-Reino oi")
    assert(s.profiles.Create("Outro"))
    s.uiChat.Toggle(true)
    equal(input:GetText(),"")
    equal(#calls,4)
end)

test("chat escrita: destinos disponíveis, limite e falhas do cliente",function()
    local s,input,calls=writing()
    for _,command in ipairs({"s","y","p","i","g","o","7","e"}) do
        input:SetText("/"..command.." teste")
        input.scripts.OnEnterPressed(input)
    end
    equal(#calls,8)
    for i,kind in ipairs({"SAY","YELL","PARTY","INSTANCE_CHAT","GUILD","OFFICER","CHANNEL","EMOTE"}) do
        equal(calls[i].kind,kind)
    end
    equal(calls[7].target,"7")
    equal(calls[7].kind,"CHANNEL")
    input:SetText(string.rep("a",255))
    input.scripts.OnEnterPressed(input)
    equal(#calls[9].text,255)
    s.r.env.C_ChatInfo.SendChatMessage=function() error("recusa") end
    input:SetText("Rascunho")
    input.scripts.OnEnterPressed(input)
    equal(input:GetText(),"Rascunho")
    assert(s.region("O jogo recusou a mensagem."))
    s.r.env.C_ChatInfo.InChatMessagingLockdown=function() return true end
    input.scripts.OnEnterPressed(input)
    equal(input:GetText(),"Rascunho")
    assert(s.region("O jogo bloqueou o envio neste momento."))
    s.r.env.C_ChatInfo.InChatMessagingLockdown=function() return false end
    s.r.env.C_ChatInfo.SendChatMessage=function(_,kind) equal(kind,"RAID_WARNING") end
    s.raid=true
    s.r.env.UnitIsGroupLeader=function() return true end
    input:SetText("/rw teste")
    input.scripts.OnEnterPressed(input)
    assert(s.region("Aguardando confirmação. Confira o chat do jogo e use Esc para liberar a tentativa."))
    s.r.env.UnitIsGroupLeader=function() return false end
    input.scripts.OnEnterPressed(input)
    assert(s.region("Este canal não está disponível."))
end)

test("chat escrita: conversas, reinos e cenas sem envio",function()
    local s,input,calls=writing()
    local ui=s.uiChat
    ui.Receive("CHAT_MSG_WHISPER","Mensagem","Luz-Reino")
    ui.Receive("CHAT_MSG_WHISPER","Outra","Luz-Vale")
    ui.Receive("CHAT_MSG_BN_WHISPER","Teste","|Kq2|k")
    local secret={}
    s.r.env.issecretvalue=function(v) return v==secret end
    ui.Receive("CHAT_MSG_WHISPER",secret,"Oculto")
    s.r.env.C_ChatInfo.IsChatLineCensored=function() return true end
    ui.Receive("CHAT_MSG_WHISPER","Teste","Censurado",nil,nil,nil,nil,nil,nil,nil,nil,42)
    s.button("Sussurros 5").scripts.OnClick()
    assert(not s.button("Oculto 1") and not s.button("Censurado 1"))
    local person=assert(s.button("Luz-Reino 1"))
    person.scripts.OnClick(person)
    equal(#s.log.rows,1)
    equal(ui.Unread(),1)
    assert(s.button("Luz-Vale 1"))
    input:SetText("Resposta")
    input.scripts.OnEnterPressed(input)
    equal(calls[1].target,"Luz-Reino")
    local other=assert(s.button("Luz-Vale 1"))
    other.scripts.OnClick(other)
    equal(#s.log.rows,1)
    local dismiss=assert(s.button("×"))
    dismiss.scripts.OnClick(dismiss)
    assert(ui.IsShown() and not s.button("Luz-Vale"))
    equal(#s.log.rows,5)
    equal(ui.Unread(),0)
    for i=1,9 do
        local frame=ui.UseFixture(i)
        assert(frame:IsShown())
        input.scripts.OnEnterPressed(input)
        s.button("Enviar").scripts.OnClick()
    end
    ui.UseFixture(nil)
    equal(#calls,1)
    assert(not t.serialize(s.root):find("Resposta",1,true))
end)

test("chat escrita: troca de destino, resposta e limites das conversas",function()
    local s,input,calls=writing()
    local ui=s.uiChat
    ui.Receive("CHAT_MSG_WHISPER","Primeira","Luz-Reino")
    ui.Receive("CHAT_MSG_WHISPER","Segunda","Luz-Vale")
    s.button("Sussurros 2").scripts.OnClick()
    input:SetText("/r")
    input.scripts.OnEnterPressed(input)
    equal(#calls,0)
    equal(ui.Unread(),1)
    equal(#s.log.rows,1)
    assert(s.button("Luz-Vale"))
    input:SetText("Resposta")
    input.scripts.OnEnterPressed(input)
    equal(calls[1].target,"Luz-Vale")
    ui.Receive("CHAT_MSG_WHISPER_INFORM","Resposta","Luz-Reino")
    equal(input:GetText(),"Resposta")
    ui.Receive("CHAT_MSG_WHISPER_INFORM","Resposta","Luz-Vale")
    equal(input:GetText(),"")
    input:SetText("/s")
    input.scripts.OnEnterPressed(input)
    equal(#s.log.rows,4)
    equal(ui.Unread(),1)
    local unread=assert(s.button("Luz-Reino 1"))
    unread.scripts.OnClick(unread)
    equal(ui.Unread(),0)
    local m=s.n.Chat.New()
    for i=1,251 do
        m.Add(4,{kind="WHISPER",sender="Luz-Reino",text="Teste"})
    end
    equal(m.people["Luz-Reino"].unread,250)
    equal(m.Total(),250)
    m.Add(4,{kind="BN_WHISPER",sender="|Kq1|k",text="Teste"})
    m.visible=true
    m.conversation="Luz-Reino"
    m.Select(4,"")
    equal(m.Total(),1)
    m.conversation=nil
    m.Read()
    equal(m.Total(),0)
end)

test("chat escrita: reino local, maiúsculas, duplicata e saída manual",function()
    local s,input,calls=writing()
    local ui=s.uiChat
    s.r.env.GetNormalizedRealmName=function() return "ReinoLocal" end
    local function enter(raw)
        input:SetText(raw)
        input.scripts.OnEnterPressed(input)
    end
    s.button("Sussurros").scripts.OnClick()
    enter("/w luz Oi")
    enter("/w LUZ-ReinoLocal Oi")
    s.button("Enviar").scripts.OnClick()
    equal(#calls,1)
    ui.Receive("CHAT_MSG_WHISPER_INFORM","Oi","Luz-Outro")
    equal(input:GetText(),"/w LUZ-ReinoLocal Oi")
    equal(#s.log.rows,0)
    local secret={}
    s.r.env.issecretvalue=function(value) return value==secret end
    ui.Receive("CHAT_MSG_WHISPER_INFORM","Oi",secret)
    equal(input:GetText(),"/w LUZ-ReinoLocal Oi")
    ui.Receive("CHAT_MSG_WHISPER_INFORM","Oi","Luz-ReinoLocal")
    equal(input:GetText(),"")
    equal(#s.log.rows,1)
    assert(s.button("Luz-ReinoLocal"))
    ui.Receive("CHAT_MSG_WHISPER","Retorno","LUZ")
    equal(#s.log.rows,2)
    enter("Outra")
    enter("Outra")
    equal(#calls,2)
    input:SetFocus()
    input.scripts.OnEscapePressed(input)
    assert(not input:HasFocus())
    equal(input:GetText(),"Outra")
    equal(#calls,2)
    enter("Outra")
    equal(#calls,3)
    enter("Nova")
    equal(#calls,4)
    ui.Receive("CHAT_MSG_WHISPER_INFORM","Outra","Luz-ReinoLocal")
    equal(input:GetText(),"Nova")
    ui.Receive("CHAT_MSG_WHISPER_INFORM","Nova","Luz-ReinoLocal")
    equal(input:GetText(),"")
    assert(not t.serialize(s.root):find("ReinoLocal",1,true))
end)

test("chat opções: aplicar ao vivo sem perder posição e excluir palavras do layout",function()
    local s,input=writing()
    local ui,h=s.uiChat,s.settings
    local log=s.log
    s.r.env.date=function() return "21:04:33" end
    ui.Receive("CHAT_MSG_CHANNEL","Ação em grupo","Luz-Reino",nil,"7. Geral - Cidade",nil,nil,1,7)
    assert(log.rows[1]:find("21:04|r [7] Luz-Reino: Ação em grupo",1,true))
    input:SetText("Rascunho")
    log.scripts.OnMouseWheel(log,1)
    ui.Receive("CHAT_MSG_SAY","Outra","Luz-Vale")
    equal(ui.Unread(),1)
    assert(h.Apply({chatTs="hms",chatAbbr=false,chatTagStyle="pill",chatBrackets=true,
        chatRealm=true,chatMention=false,chatWords="  ACAO, cura ",chatDensity="wide",chatSize=125,
        chatShadow=false,chatFrameA=50,chatBgA=75,chatText="white"}))
    equal(log:GetScrollOffset(),2) -- uma linha acima do fim e mais uma que chegou
    equal(ui.Unread(),1)
    equal(input:GetText(),"Rascunho")
    assert(log.rows[1]:find("21:04:33",1,true))
    assert(log.rows[1]:find("7. Geral - Cidade",1,true))
    assert(log.rows[1]:find("[Luz*]",1,true))
    assert(log.rows[2]:find("[Luz*2]",1,true))
    assert(log.rows[1]:find("! ",1,true))
    equal(log.spacing,6)
    equal(log.shadow[4],0)
    assert(h.Set("chatWords","privada"))
    local code=s.profiles.Export()
    assert(not code:find("chatWords",1,true) and not code:find("privada",1,true))
    ui.UseFixture(10)
    for _,line in ipairs(log.rows) do assert(not line:find("privada",1,true)) end
    ui.UseFixture(nil)
    equal(h.Read("chatWords"),"privada")
end)

test("chat opções: perfil antigo recebe padrões e troca com a janela aberta",function()
    local s,input=writing()
    assert(s.profiles.Create("Outro"))
    assert(s.settings.Apply({chatTs="off",chatWords="exemplo",chatPinned=true}))
    assert(s.uiChat.Toggle(true))
    s.uiChat.Receive("CHAT_MSG_SAY","Uma linha","Luz")
    assert(not s.log.rows[1]:find("12:34",1,true))
    assert(s.profiles.Shared())
    equal(s.settings.Read("chatTs"),"hm")
    equal(s.settings.Read("chatWords"),"")
    assert(s.profiles.Use("Outro"))
    assert(s.uiChat.IsShown())
    equal(s.settings.Read("chatTs"),"off")
    equal(s.settings.Read("chatWords"),"exemplo")
    local n=t.core()
    local h,root=n.Settings.Open({schemaVersion=1,profiles={Antigo={values={chatPinned=true},pieces={}}}})
    local old=n.Profiles.Open(root,h)
    assert(old.Use("Antigo"))
    equal(h.Read("chatPinned"),true)
    for key,value in pairs(n.Chat.Defaults) do equal(h.Read(key),value,key) end
end)

test("chat opções: resposta com reino oculto e mensagens censuradas",function()
    local s,input,calls=writing()
    local ui=s.uiChat
    ui.Receive("CHAT_MSG_WHISPER","Ação","Luz-Reino")
    ui.Receive("CHAT_MSG_WHISPER","Outra","Luz-Vale")
    s.button("Sussurros 2").scripts.OnClick()
    local button=assert(s.button("Luz-Reino 1"))
    button.scripts.OnClick(button)
    input:SetText("Resposta")
    assert(s.settings.Apply({chatRealm=true,chatTs="off",chatWords="acao"}))
    equal(#s.log.rows,1)
    assert(s.log.rows[1]:find("! ",1,true))
    equal(input:GetText(),"Resposta")
    input.scripts.OnEnterPressed(input)
    equal(calls[1].target,"Luz-Reino")
    s.r.env.C_ChatInfo.IsChatLineCensored=function() return true end
    ui.Receive("CHAT_MSG_SAY","Ação","Oculto",nil,nil,nil,nil,nil,nil,nil,nil,42)
    s.button("Geral 1").scripts.OnClick()
    local line=s.log.rows[1]
    assert(not line:find("Oculto",1,true) and not line:find("! ",1,true))
    assert(s.settings.Set("chatTs","hms"))
    equal(s.log.rows[1],line)
end)

return scene
