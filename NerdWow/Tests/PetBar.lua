local t=...
local equal=t.equal
local function noop() end
-- Cliente simulado da barra de mascote. Quadro seguro ou pai de um só muda por código comum fora de combate. Gravar um
-- campo que o código seguro lê falha na hora, com o nome do campo.
local READ={popup=true,bar=true,buttonType=true,isExtra=true,CalculateAction=true,GetAttribute=true,GetParent=true,
    GetID=true,none=true,actionButtons=true,isShownExternal=true,visibility=true}
local GUARDED={"Show","Hide","SetShown","SetPoint","ClearAllPoints","SetSize","SetParent","SetFrameStrata","SetFrameLevel",
    "SetAllPoints","SetAttribute","RegisterForClicks","RegisterForDrag","EnableMouse","SetScript"}
local function secretValue() return setmetatable({},{__secret=true}) end
local function scene(options)
    options=options or {}
    local s=t.configuration.cornersScene(1920,1080,{chat=false})
    local e,n=s.r.env,s.n
    s.e=e
    s.drivers,s.faults,s.pet,s.picked,s.prints={},{},{exists=false},{},{}
    local driving
    local create=e.CreateFrame
    e.CreateFrame=function(kind,name,parent,template,id)
        assert(not s.combat,"quadro criado em combate")
        local f=create(kind,name,parent,template)
        if id then f:SetID(id) end
        if not parent then s.listener=f end
        f.parentFrame=parent
        local texture=f.CreateTexture
        function f:CreateTexture(...)
            local region=texture(self,...)
            function region:SetDesaturated(value) self.desaturated=value end
            return region
        end
        f.GetName=function() return name end
        f.events=f.events or {}
        function f:RegisterUnitEvent(event,unit) self.events[event]=unit end
        function f:UnregisterAllEvents() self.events={} end
        function f:UnregisterEvent(event) self.events[event]=nil end
        function f:IsEventRegistered(event) return self.events[event]~=nil end
        f.SetNormalTexture=noop; f.SetPushedTexture=noop; f.SetHighlightTexture=noop
        f.RegisterForDrag=noop; f.RegisterForClicks=noop
        f.SetMouseClickEnabled=noop
        function f:SetMouseMotionEnabled(value) self.motion=value end
        if kind=="Cooldown" then
            f.SetDrawEdge=noop; f.SetDrawSwipe=noop; f.SetHideCountdownNumbers=noop
            function f:Clear() self.duration=nil end
            function f:SetCooldown(start,duration)
                assert(type(start)=="number" and type(duration)=="number","segredo em SetCooldown"); self.duration=duration end
            function f:SetCooldownFromDurationObject(object,clear) assert(object.opaque and clear==true); self.duration=object end
            local label=f:CreateFontString()
            f.GetCountdownFontString=function() return label end
        end
        function f:CreateAnimationGroup()
            assert(not s.combat,"animação criada em combate")
            local g={SetLooping=noop,SetToFinalAlpha=noop}
            function g:CreateAnimation() return {SetFromAlpha=noop,SetToAlpha=noop,SetDuration=noop,SetSmoothing=noop} end
            function g:Play() self.playing=true end
            function g:Stop() self.playing=false end
            function g:IsPlaying() return self.playing==true end
            function g:GetAnimations() return self:CreateAnimation() end
            return g
        end
        function f:CalculateAction() return ((parent and parent:GetAttribute("actionpage") or 1)-1)*12+self:GetID() end
        if template and template:find("Secure",1,true) then
            f.secure=true
            for _,method in ipairs(GUARDED) do
                local original=f[method]
                if original then f[method]=function(...)
                    assert(not s.combat or driving,"mudança protegida em combate: "..method)
                    return original(...)
                end end
            end
            -- Sentinela: o quadro guarda os métodos do simulador e recusa os campos do código seguro.
            local meta=getmetatable(f) or {}
            local index,store=meta.__index,{}
            for key in pairs(READ) do store[key]=rawget(f,key); rawset(f,key,nil) end
            setmetatable(f,{__index=function(self,key)
                    if READ[key] then return store[key] or (type(index)=="table" and index[key]) or nil end
                    if type(index)=="function" then return index(self,key) end
                    return index and index[key]
                end,
                __newindex=function(self,key,value)
                    assert(not READ[key],"campo lido por código seguro: "..tostring(key))
                    rawset(self,key,value)
                end})
        end
        return f
    end
    e.Enum={EditModeActionBarSetting={AlwaysShowButtons=1}}
    e.MainActionBar={GetSettingValueBool=function() return true end}
    e.MultiBarBottomLeft=e.MainActionBar; e.MultiBarBottomRight=e.MainActionBar
    -- Avaliador mínimo das regras usadas: condições sem unidade e [@pet,exists,nodead].
    function s.eval(rule)
        for part in rule:gmatch("[^;]+") do
            local value=part:gsub("%b[]",""):gsub("%s","")
            local any,hit=false,false
            for condition in part:gmatch("%[(.-)%]") do
                any=true
                if condition=="@pet,exists,nodead" then hit=hit or s.pet.exists and not s.pet.dead
                else hit=hit or s[condition]==true end
            end
            if hit or not any then return value end
        end
    end
    e.SecureCmdOptionParse=function(rule) return s.eval(rule) end
    e.RegisterStateDriver=function(frame,key,rule)
        assert(not s.combat,"driver registrado em combate")
        s.drivers[frame]=s.drivers[frame] or {}; s.drivers[frame][key]=rule
        if key=="visibility" then local value=s.eval(rule); frame:SetShown(value=="show") end
    end
    e.UnregisterStateDriver=function(frame,key)
        assert(not s.combat,"driver retirado em combate")
        if s.drivers[frame] then s.drivers[frame][key]=nil end
    end
    -- O gerenciador do jogo age em combate com execução segura.
    function s.drive()
        driving=true
        for frame,rules in pairs(s.drivers) do
            if rules.visibility then
                local shown=s.eval(rules.visibility)=="show"
                if shown~=frame:IsShown() then
                    frame:SetShown(shown)
                    local script=frame.scripts[shown and "OnShow" or "OnHide"]
                    if script then script(frame) end
                    if shown and s.stanceNative and s.stanceNative.up==frame then s.stanceNative.shownBy="jogo" end
                end
            end
        end
        driving=false
    end
    e.C_ActionBar={GetActionCooldownDuration=noop,HasAction=function() return false end}
    e.wipe=function(a) for k in pairs(a) do a[k]=nil end end
    e.print=noop
    e.issecretvalue=function(value) local m=type(value)=="table" and getmetatable(value); return m and m.__secret==true or false end
    e.issecurevariable=function(frame,key) return key~="popup" or frame.popup==nil end
    e.GetActionInfo=noop
    e.UnitExists=function() return s.target==true end
    e.UnitIsVisible=function() return s.pet.exists end
    e.PetHasActionBar=function() return s.pet.exists and not s.pet.dead end
    e.GetPetActionInfo=function(i)
        local a=s.pet.exists and (s.pet.actions or {})[i]
        if not a then return nil end
        return a.name,a.texture,a.token,a.active,a.allowed,a.auto,a.spell,a.checks,a.inRange
    end
    e.GetPetActionCooldown=function(i)
        local cd=s.pet.cooldowns and s.pet.cooldowns[i]
        if cd then return cd[1],cd[2],cd[3] end
        return 0,0,1
    end
    -- Posturas: lista em s.forms, com os mesmos retornos do cliente.
    s.forms=s.forms or {}
    e.GetNumShapeshiftForms=function() return s.formCount or #s.forms end
    e.GetShapeshiftFormInfo=function(i)
        local a=s.forms[i]
        if a then return a.texture,a.active,a.castable==nil or a.castable,a.spell end
    end
    e.GetShapeshiftFormCooldown=function(i)
        local cd=s.formCooldowns and s.formCooldowns[i]
        if cd then return cd[1],cd[2],cd[3] end
        return 0,0,1
    end
    e.GetPetActionSlotUsable=function(i) return s.pet.unusable~=i end
    e.PickupPetAction=function(i) assert(not s.combat,"PickupPetAction em combate"); s.picked[#s.picked+1]=i end
    e.C_Spell={GetSpellCooldownDuration=function(id) return {opaque=true,id=id} end,GetSpellTexture=function() return 1 end}
    e.PET_ATTACK_TEXTURE=132152; e.PET_ACTION_ATTACK="Atacar"; e.PET_MODE_DEFENSIVE="Defensivo"; e.PET_DEFENSIVE_TEXTURE=132110
    e.GetModifiedClick=function() return "SHIFT" end
    e.IsModifiedClick=function() return s.modified==true end
    e.GetCVar=function() return s.uber or "1" end
    e.GetBindingText=function(key) return key end
    e.GetCursorInfo=function() return s.cursor end
    e.Settings=e.Settings or {}
    e.Settings.GetValue=function() return s.locked==true end
    s.keys={ACTIONBUTTON1={"1"},BONUSACTIONBUTTON1={"CTRL-1"},BONUSACTIONBUTTON2={"SHIFT-X","F9"}}
    e.GetBindingKey=function(command) return unpack(s.keys[command] or {}) end
    s.virtual={}
    e.SetOverrideBindingClick=function(_,_,key,name,button) assert(not s.combat); s.bindings[key]=name; s.virtual[key]=button end
    e.GetBindingAction=function(key) return s.bindings[key] and "CLICK "..s.bindings[key]..":"..s.virtual[key] or key end
    s.tip={}
    e.GameTooltip={SetOwner=function(_,owner) s.tip.owner=owner end,Hide=function() s.tip={} end,Show=noop,
        SetPetAction=function(_,i) s.tip.pet=i end,SetShapeshift=function(_,i) s.tip.form=i end,SetText=function(_,text) s.tip.text=text end,
        AddLine=function(_,text) s.tip.key=text end}
    local bars=true
    n.NativeActions={Active=function() return not bars end,Disable=function() bars=false end,Restore=function() bars=true end}
    -- Barra nativa: quadro comum com botões, eventos e mouse. Show e Hide próprios gravam campo e são proibidos aqui.
    local function native(name,children)
        local f=create("Frame",nil,e.UIParent)
        f.live={}; f.mouse=true; f.up=e.UIParent; f.on=true
        f.GetName=function() return name end
        f.GetParent=function(self) return self.up end
        f.SetParent=function(self,parent) assert(not s.combat); self.up=parent end
        f.GetChildren=function() return unpack(children or {}) end
        f.GetScript=function() return noop end
        f.IsEventRegistered=function(self,event) if self.live[event]=="pet" then return true,"pet" end return self.live[event] end
        f.RegisterEvent=function(self,event) self.live[event]=true end
        f.RegisterUnitEvent=function(self,event,unit) self.live[event]=unit end
        f.UnregisterEvent=function(self,event) self.live[event]=nil end
        f.IsMouseClickEnabled=function(self) return self.mouse end
        f.SetMouseClickEnabled=function(self,value) assert(not s.combat); self.mouse=value end
        f.IsMouseMotionEnabled=function() return false end
        f.IsMouseWheelEnabled=function() return false end
        f.Show=function() error("Show do Modo de Edição grava isShownExternal") end
        f.Hide,f.SetShown=f.Show,f.Show
        f.SetShownBase=function(self,value) assert(not s.combat); self.on=value end
        return f
    end
    local first=native("PetActionButton1")
    first.live.UPDATE_BINDINGS=true
    first.icon={SetTexture=function(self,value) self.texture=value end,SetShown=function(self,value) self.shown=value end}
    first.SetHotkeys=function() s.hotkeys=(s.hotkeys or 0)+1 end
    local bar=native("PetActionBar",{first})
    bar.live={PET_BAR_UPDATE=true,UNIT_AURA="pet",PLAYER_TARGET_CHANGED=true}
    bar.actionButtons={first}
    bar.GetSettingValueBool=function() s.reads=(s.reads or 0)+1; return s.always==true end
    bar.IsInitialized=function() return s.uninitialized~=true end
    e.PetActionBar=bar
    -- StanceBar: o OnShow dela grava campos. Reaparecer por SetParent do addon contaminaria a barra.
    local stance=native("StanceBar",{native("StanceButton1")})
    stance.live={UPDATE_SHAPESHIFT_COOLDOWN=true}
    stance.SetShownBase=function() error("SetShownBase não é usado em StanceBar") end
    for _,method in ipairs({"Update","Select","UpdateState"}) do stance[method]=function() error("método com escrita: "..method) end end
    local attach=stance.SetParent
    stance.SetParent=function(self,parent)
        attach(self,parent)
        if parent==e.UIParent or parent:IsShown() then self.shownBy="addon" else self.shownBy=nil end
    end
    e.StanceBar=stance; s.stanceNative=stance
    s.native={bar=bar,button=first}
    n.DiagnosticAPI.Record=function(_,code,fault,context) s.faults[#s.faults+1]=code.."/"..tostring(context.stage).."/"..tostring(type(fault)=="table" and fault.message or fault) end
    n.DiagnosticAPI.Capture=function(fault) return fault end
    n.DiagnosticAPI.Try=function(fn,...)
        local result={pcall(fn,...)}
        if result[1] then return unpack(result) end
        return false,{message=tostring(result[2])}
    end
    n.StatusBarsUI={ReferenceCorners=function() return false end,Dock=function() return {top=990,left=0,right=1920,foot=4,seam=1} end}
    n.Wow.Print=function(text) s.prints[#s.prints+1]=text end
    n.SelfTestAPI={Running=function() return s.testing==true end}
    if options.player then n.PlayerFrameUI={Place=options.player} end
    if options.target then n.TargetFrameUI={Place=options.target} end
    for _,name in ipairs({"NativeTree","NativePet","NativeStance","ActionView","StanceView","ActionFlyouts","PetBar","StanceBar","ActionBars"}) do t.loadModule("Integration/"..name..".lua",n,e) end
    local place=n.ActionView.Layout
    n.ActionView.Layout=function(dock,...) s.dock=dock; return place(dock,...) end
    if options.before then options.before(s) end
    s.bars,s.ui,s.stances=n.ActionBarsUI,n.PetBarUI,n.StanceBarUI
    s.bars.Initialize(s.settings)
    local mainListener=s.listener
    function s.main(event,...) mainListener.scripts.OnEvent(mainListener,event,...) end
    s.main("PLAYER_ENTERING_WORLD")
    s.view=s.ui.State().view
    s.stance=s.stances and s.stances.State().view
    for _,f in ipairs(s.r.frames) do if f.events and f.events.UPDATE_SHAPESHIFT_FORMS and f~=stance then s.stanceListener=f end end
    function s.shift(event)
        local f=s.stanceListener
        assert(f.events[event],"evento não registrado: "..event)
        f.scripts.OnEvent(f,event)
        s.r.advance(.01)
    end
    if s.view then
        for _,f in ipairs(s.r.frames) do if f.events and f.events.PET_BAR_UPDATE and f~=bar then s.petListener=f end end
    end
    function s.fire(event,...)
        local f=s.petListener
        assert(f.events[event],"evento não registrado: "..event)
        f.scripts.OnEvent(f,event,...)
        s.r.advance(.01)
    end
    function s.clean() equal(table.concat(s.faults,"\n"),"") end
    return s
end
local function hunter()
    return {exists=true,actions={
        {name="PET_ACTION_ATTACK",texture="PET_ATTACK_TEXTURE",token=true},
        {name="Mordida",texture=132278,allowed=true,auto=true,spell=17253,checks=true,inRange=true},
        {name="Rosnar",texture=132270,allowed=true,auto=false,spell=2649},
        {name="PET_MODE_DEFENSIVE",texture="PET_DEFENSIVE_TEXTURE",token=true,active=true},
    }}
end

t.test("barra de mascote: dez espaços seguros, teclas do jogo, pintura e posição na aba de cima",function()
    local s=scene({before=function(s) s.pet=hunter() end})
    local view=s.view
    s.clean()
    equal(#view.row.buttons,10)
    assert(view.tab:IsVisible() and not view.lid:IsShown())
    for i,b in ipairs(view.row.buttons) do
        equal(b.frame.template,"SecureActionButtonTemplate")
        equal(b.frame:GetAttribute("type"),"pet"); equal(b.frame:GetAttribute("action"),i)
        equal(b.frame:GetAttribute("*type2"),"macro"); equal(b.frame:GetAttribute("shift-type1"),"none")
        equal(b.arrow,nil)
    end
    -- As teclas são as que o jogador já usa em BONUSACTIONBUTTON, com botão virtual próprio.
    equal(s.bindings["CTRL-1"],"NerdWowPetKey1"); equal(s.virtual["CTRL-1"],"Key")
    equal(s.bindings["SHIFT-X"],"NerdWowPetKey2"); equal(s.bindings["F9"],"NerdWowPetKey2")
    equal(s.bindings["1"],"NerdWowAction1Key1"); equal(s.virtual["1"],"LeftButton")
    local a,b,c,d,empty=unpack(view.row.buttons)
    equal(a.key:GetText(),"C1"); equal(b.key:GetText(),"SX"); equal(empty.key:GetText(),"")
    equal(a.icon:GetTexture(),132152); equal(d.icon:GetTexture(),132110)
    assert(b.auto:IsShown() and b.pulse:IsPlaying() and not c.auto:IsShown() and not a.auto:IsShown())
    assert(d.inner[1]:IsShown() and not a.inner[1]:IsShown())
    equal(b.frame:GetAttribute("*macrotext2"),"/petautocasttoggle Mordida")
    equal(a.frame:GetAttribute("*macrotext2"),""); equal(empty.frame:GetAttribute("*macrotext2"),"")
    s.settings.Set("reduceMotion",true)
    assert(b.auto:IsShown() and not b.pulse:IsPlaying())
    -- Vazios seguem a escolha do perfil e aparecem ao arrastar.
    assert(not empty.grid:IsShown())
    s.fire("PET_BAR_SHOWGRID"); assert(empty.grid:IsShown())
    s.fire("PET_BAR_HIDEGRID"); assert(not empty.grid:IsShown())
    s.always=true; s.main("EDIT_MODE_LAYOUTS_UPDATED"); assert(not empty.grid:IsShown())
    s.settings.Set("petRowEmpty","show"); assert(empty.grid:IsShown())
    -- Piso de leitura da tecla e alvo de clique em cada tamanho e número de linhas.
    for _,size in ipairs({85,100,130}) do
        for rows=1,3 do
            s.settings.Apply({textSize=size,actionRows=tostring(rows)})
            local scale=s.n.FontAPI.Scale(size)
            equal(select(2,a.key:GetFont()),scale.number)
            assert(select(2,a.key:GetFont())>=scale.minimum-.001)
            assert(a.frame:GetWidth()>=scale.body*s.n.Typography.CLICK and a.frame:GetWidth()>=scale.number*2.1)
            local block=s.bars.Block()
            assert(block.pet.left>0 and block.pet.right<block.width and block.pet.top<0)
            assert(block.top+block.pet.top>0,"aba fora da tela")
        end
    end
    -- Linhas reduzidas ao limite ainda contêm a aba.
    s.settings.Apply({actionRow1Scale=70,actionRow1Gap=0,actionRows="1"})
    local block=s.bars.Block(); assert(block.pet.left>0 and block.pet.right<block.width)
    s.clean()
    assert(s.bars.SecureFields())
end)

t.test("barra de mascote: surge, morre e é dispensado em combate sem mudança protegida",function()
    local s=scene()
    local view=s.view
    assert(not view.tab:IsShown() and view.lid:IsShown())
    s.combat=true
    s.pet=hunter()
    s.drive(); s.fire("UNIT_PET","player"); s.fire("PET_BAR_UPDATE")
    assert(view.tab:IsShown() and not view.lid:IsShown())
    equal(view.row.buttons[1].icon:GetTexture(),132152)
    -- O nome da ação automática espera o fim da luta: atributo protegido não muda em combate.
    equal(view.row.buttons[2].frame:GetAttribute("*macrotext2"),nil); assert(s.ui.State().stale)
    for _,event in ipairs({"PET_BAR_UPDATE_COOLDOWN","PET_BAR_UPDATE_USABLE","PET_UI_UPDATE","UNIT_AURA","UNIT_FLAGS",
        "PLAYER_TARGET_CHANGED","PET_BAR_SHOWGRID","PET_BAR_HIDEGRID","PLAYER_CONTROL_LOST"}) do s.fire(event,"pet") end
    s.pet.dead=true; s.drive(); s.fire("PET_BAR_UPDATE")
    assert(not view.tab:IsShown() and view.lid:IsShown())
    s.pet.dead=nil; s.drive(); assert(view.tab:IsShown())
    s.pet={exists=false}; s.drive(); s.fire("UNIT_PET","player")
    assert(not view.tab:IsShown() and view.lid:IsShown())
    s.pet=hunter(); s.drive()
    -- Trocas de opção na luta ficam pendentes.
    s.settings.Set("petBar","off"); assert(view.tab:IsShown() and s.bars.Surface().pending)
    s.settings.Set("petBar","on")
    s.keys.BONUSACTIONBUTTON1={"F8"}; s.main("UPDATE_BINDINGS"); equal(s.bindings["F8"],nil)
    s.clean()
    s.combat=false
    s.main("PLAYER_REGEN_ENABLED"); s.fire("PLAYER_REGEN_ENABLED")
    equal(view.row.buttons[2].frame:GetAttribute("*macrotext2"),"/petautocasttoggle Mordida")
    equal(s.bindings["F8"],"NerdWowPetKey1"); equal(view.row.buttons[1].key:GetText(),"F8")
    s.clean()
end)

t.test("barra de mascote: veículo, controle, batalha de mascotes e contorno fechado pela tampa",function()
    local s=scene({before=function(s) s.pet=hunter() end})
    local view,root=s.view,s.bars.Surface().root
    for _,state in ipairs({"vehicleui","overridebar","possessbar"}) do
        s.combat=true; s[state]=true; s.drive()
        assert(not view.tab:IsShown() and view.lid:IsShown(),state)
        s[state]=false; s.drive()
        assert(view.tab:IsShown() and not view.lid:IsShown(),state)
        s.combat=false
    end
    s.petbattle=true; s.drive(); assert(not root:IsShown() and not view.tab:IsVisible())
    s.petbattle=false; s.drive(); assert(view.tab:IsVisible())
    -- As duas regras são opostas em todas as combinações: nunca há vão nem linha dupla no contorno.
    for mask=0,63 do
        local function bit(i) return math.floor(mask/2^i)%2==1 end
        s.petbattle,s.vehicleui,s.overridebar,s.possessbar=bit(0),bit(1),bit(2),bit(3)
        s.pet.exists,s.pet.dead=bit(4),bit(5)
        assert((s.eval(s.ui.TAB_RULE)=="show")~=(s.eval(s.ui.LID_RULE)=="show"))
    end
end)

t.test("barra de mascote: a tampa cobre exatamente o vão do contorno, com e sem janelas ao lado",function()
    local function window(side,offset,height)
        return function(block)
            local width=block.side*8
            return {left=side=="left" and block.left-width or block.left+block.width,top=block.top+offset,width=width,
                height=block.height-offset}
        end
    end
    for _,case in ipairs({{},{0,0},{40,60},{-60,-60},{-60,40}}) do
        local s=scene({player=case[1] and window("left",case[1]),target=case[2] and window("right",case[2]),
            before=function(s) s.pet=hunter() end})
        s.clean()
        local view,root=s.view,s.bars.Surface().root
        local lid,tab=view.lid.points[1],view.tab.points[1]
        local from,to=lid[4],lid[4]+view.lid:GetWidth()
        local block=s.bars.Block()
        -- Os traços do alto das barras e a tampa se encostam sem vão nem sobreposição.
        local before,after=false,false
        for _,part in ipairs(s.dock.union.edge.s) do
            local p=part.points and part.points[1]
            if p and part:IsShown() and math.abs(p[5]-lid[5])<.01 then
                if math.abs(p[4]+part:GetWidth()-from)<.01 then before=true end
                if math.abs(p[4]-to)<.01 then after=true end
                assert(p[4]+part:GetWidth()<=from+.01 or p[4]>=to-.01,"traço sob a tampa")
                assert(part:GetWidth()>0,"traço invertido")
            end
        end
        assert(before and after,"vão no contorno")
        equal(tab[4],block.pet.left)
        -- Base da aba e tampa no mesmo alto de linha.
        assert(math.abs((-tab[5]+view.tab:GetHeight())-(-lid[5]))<.01)
        assert(view.tab:GetHeight()>block.side*.8,"aba baixa demais")
    end
end)

t.test("barra de mascote: recarga, alcance e valores secretos",function()
    local s=scene({before=function(s) s.pet=hunter() end})
    local a,b,c=unpack(s.view.row.buttons)
    s.pet.cooldowns={[2]={90,12,1}}
    s.fire("PET_BAR_UPDATE_COOLDOWN")
    equal(b.cd.duration,12); equal(c.cd.duration,nil)
    -- Recarga restrita: vai o objeto opaco da magia. Comando sem magia fica sem recarga.
    local hidden=secretValue()
    s.pet.cooldowns={[1]={hidden,hidden,1},[2]={hidden,hidden,1}}
    s.fire("PET_BAR_UPDATE_COOLDOWN")
    equal(b.cd.duration.id,17253); equal(a.cd.duration,nil)
    -- Estado restrito preserva o último valor público, sem erro.
    s.pet.actions[2].auto,s.pet.actions[2].active,s.pet.actions[2].inRange=hidden,hidden,hidden
    s.fire("PET_BAR_UPDATE"); assert(b.auto:IsShown()); s.clean()
    s.pet.actions[2].auto,s.pet.actions[2].active=false,false
    -- O repetidor só existe com alvo e habilidade que mede alcance.
    assert(not s.ui.State().ticking)
    s.pet.actions[2].inRange=true; s.target=true
    s.fire("PLAYER_TARGET_CHANGED"); assert(s.ui.State().ticking); assert(not b.far)
    s.pet.actions[2].inRange=false; s.tick(); assert(b.far)
    s.target=false; s.fire("PLAYER_TARGET_CHANGED"); assert(not s.ui.State().ticking)
    s.target=true; s.fire("PLAYER_TARGET_CHANGED"); assert(s.ui.State().ticking)
    s.pet={exists=false}; s.drive(); s.r.advance(.01); assert(not s.ui.State().ticking)
    s.clean()
end)

t.test("barra de mascote: pegar, soltar, clique modificado e dica",function()
    local s=scene({before=function(s) s.pet=hunter() end})
    local f=s.view.row.buttons[2].frame
    local run=f.scripts
    s.locked=true; run.OnDragStart(f); equal(#s.picked,0)
    s.modified=true; run.OnDragStart(f); equal(s.picked[1],2)
    run.PostClick(f,"LeftButton",true); equal(#s.picked,1)
    run.PostClick(f,"LeftButton",false); equal(#s.picked,2)
    run.PostClick(f,"Key",false); equal(#s.picked,2)
    s.modified=false; run.PostClick(f,"LeftButton",false); equal(#s.picked,2)
    s.locked=false; run.OnDragStart(f); equal(#s.picked,3)
    s.cursor="spell"; run.OnReceiveDrag(f); equal(#s.picked,3)
    s.cursor="petaction"; run.OnReceiveDrag(f); equal(#s.picked,4)
    s.combat=true; run.OnDragStart(f); run.OnReceiveDrag(f); s.modified=true; run.PostClick(f,"LeftButton",false); equal(#s.picked,4)
    s.combat=false
    run.OnEnter(f); equal(s.tip.pet,2); run.OnLeave(f); equal(s.tip.pet,nil)
    s.uber="0"; run.OnEnter(f); equal(s.tip.text,"Mordida"); equal(s.tip.key,"SHIFT-X")
    local attack=s.view.row.buttons[1].frame
    attack.scripts.OnEnter(attack); equal(s.tip.text,"Atacar")
    s.tip={}; local empty=s.view.row.buttons[9].frame; empty.scripts.OnEnter(empty); equal(s.tip.owner,nil)
end)

t.test("barra de mascote: Ocultar mantém os atalhos, avisa uma vez e a barra do jogo volta com as barras do jogo",function()
    local s=scene({before=function(s) s.pet=hunter() end})
    local view,native=s.view,s.native
    local plain=s.bars.Block().height
    assert(s.n.NativePet.Active() and native.bar.up~=s.e.UIParent and not native.bar.mouse and not native.button.mouse)
    assert(not next(native.bar.live) and not next(native.button.live))
    local issues={}; s.n.NativePet.Audit(noop,issues); equal(#issues,0)
    s.settings.Set("petBar","off")
    assert(not view.tab:IsShown() and not view.lid:IsShown() and s.ui.Surface()==nil and s.bars.Block().pet==nil)
    equal(s.bars.Block().height,plain)
    -- Ocultar não devolve a barra do jogo. As teclas continuam no botão seguro.
    assert(s.n.NativePet.Active()); equal(s.bindings["CTRL-1"],"NerdWowPetKey1")
    equal(#s.prints,1); assert(s.prints[1]:find("oculta",1,true) and s.prints[1]:find("atalhos",1,true))
    s.fire("PET_BAR_UPDATE"); s.fire("UNIT_PET","player"); equal(#s.prints,1)
    s.settings.Set("petBar","on"); assert(view.tab:IsShown())
    s.testing=true; s.settings.Set("petBar","off"); equal(#s.prints,1); s.testing=false
    s.settings.Set("petBar","on")
    s.combat=true; s.settings.Set("actionBarsEnabled",false); assert(s.n.NativePet.Active()); s.combat=false
    s.main("PLAYER_REGEN_ENABLED")
    assert(not s.n.NativePet.Active() and native.bar.up==s.e.UIParent and native.bar.mouse and native.button.mouse and native.bar.on)
    equal(native.bar.live.UNIT_AURA,"pet"); equal(native.bar.live.PET_BAR_UPDATE,true); equal(native.button.live.UPDATE_BINDINGS,true)
    equal(native.button.icon.texture,132152); equal(s.hotkeys,1)
    assert(not next(s.bindings) and not view.tab:IsShown() and s.ui.Off() and s.bars.Off())
    s.settings.Set("actionBarsEnabled",true)
    assert(s.n.NativePet.Active() and view.tab:IsShown() and s.bindings["CTRL-1"])
    -- Sem mascote na devolução, a barra do jogo volta oculta.
    s.pet={exists=false}; s.settings.Set("actionBarsEnabled",false); equal(native.bar.on,false)
    s.clean()
end)

t.test("barra de mascote: amostra do autoteste, combate no meio e volta ao driver",function()
    local s=scene()
    local view=s.view
    t.loadModule("Diagnostics/SelfTestFixtures.lua",s.n,s.e)
    local data=s.n.SelfTestFixtures.Pet()
    s.ui.UseFixture(data)
    assert(view.tab:IsShown() and not view.lid:IsShown() and not (s.drivers[view.tab] or {}).visibility)
    equal(view.row.buttons[5].key:GetText(),"C5"); assert(view.row.buttons[5].auto:IsShown() and view.row.buttons[9].inner[1]:IsShown())
    assert(view.row.buttons[10].grid:IsShown() and not view.row.buttons[10].icon:IsShown())
    s.ui.UseFixture({none=true}); assert(not view.tab:IsShown() and view.lid:IsShown())
    s.ui.UseFixture(data); s.bars.UseFixture({},1)
    s.combat=true; s.ui.UseFixture(nil); s.bars.UseFixture(nil); s.combat=false
    s.main("PLAYER_REGEN_ENABLED")
    equal(s.drivers[view.tab].visibility,s.ui.TAB_RULE); equal(s.drivers[view.lid].visibility,s.ui.LID_RULE)
    assert(not view.tab:IsShown() and view.lid:IsShown())
    s.clean()
end)

t.test("barra de mascote: esmaecer alcança a aba, a tampa e os botões, mesmo antes de o mascote surgir",function()
    local s=scene()
    local view=s.view
    
    equal(view.grain.parent,view.art); equal(view.lidEdge.parent,view.lidArt)
    s.n.UnitFrame={list={},Follow=noop}
    t.loadModule("Integration/CenterFade.lua",s.n,s.e)
    s.n.CenterFade.Initialize(s.settings)
    for _,case in ipairs({{"all",.25,.25},{"bars",.25,1},{"art",1,.25}}) do
        s.n.CenterFade.Preview(case[1])
        equal(view.row.frame:GetAlpha(),case[2]); equal(view.art:GetAlpha(),case[3]); equal(view.lidArt:GetAlpha(),case[3])
        s.combat=true; s.pet=hunter(); s.drive(); equal(view.row.frame:GetAlpha(),case[2])
        s.pet={exists=false}; s.drive(); s.combat=false
        s.n.CenterFade.Preview(nil)
        equal(view.row.frame:GetAlpha(),1)
    end
end)

t.test("barra de mascote: uma falha dela não derruba as barras 1 a 3",function()
    local s=scene({before=function(s)
        s.pet=hunter()
        s.n.PetBarUI.Build=function() error("falha simulada") end
    end})
    assert(s.bars.Surface() and s.bindings["1"]=="NerdWowAction1Key1")
    assert(s.faults[1]:find("pet_bar_failed/Build",1,true))
    -- Controle negativo: a sentinela acusa gravação de campo seguro e mudança protegida em combate.
    s=scene({before=function(s) s.pet=hunter() end})
    local f=s.view.row.buttons[1].frame
    local ok,why=pcall(function() f.popup=true end); assert(not ok and why:find("campo lido por código seguro"))
    s.combat=true
    ok,why=pcall(function() s.view.tab:Hide() end); assert(not ok and why:find("mudança protegida em combate"))
end)
return {scene=scene,hunter=hunter,secret=secretValue}
