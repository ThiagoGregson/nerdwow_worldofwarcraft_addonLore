local t=...
local test,equal=t.test,t.equal

test("chat: destinos e abreviações dos eventos de jogadores",function()
    local chat=t.core().Chat
    local expected={SAY=1,YELL=1,EMOTE=1,TEXT_EMOTE=1,CHANNEL=1,GUILD=2,OFFICER=2,
        PARTY=3,PARTY_LEADER=3,RAID=3,RAID_LEADER=3,RAID_WARNING=3,INSTANCE_CHAT=3,
        INSTANCE_CHAT_LEADER=3,WHISPER=4,WHISPER_INFORM=4,BN_WHISPER=4,BN_WHISPER_INFORM=4}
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

local function scene()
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
        if kind=="ScrollingMessageFrame" then
            s.log=f
            f.rows={}
            function f:SetMaxLines(n) self.limit=n end
            function f:SetFading(enabled) assert(not enabled) end
            function f:SetHyperlinksEnabled(enabled) self.links=enabled end
            function f:Clear() self.rows={} end
            function f:AddMessage(text)
                self.rows[#self.rows+1]=text
                if #self.rows>self.limit then table.remove(self.rows,1) end
            end
            function f:AtBottom() return self.bottom end
            function f:ScrollToBottom() self.bottom=true end
            function f:ScrollUp() self.bottom=false end
            function f:ScrollDown() self.bottom=true end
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
    s.uiChat.Initialize(s.settings,s.profiles)
    return s
end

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
    assert(s.region("Texto legível") and s.region(secret))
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
