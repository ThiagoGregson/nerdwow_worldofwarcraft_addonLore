local t=...
local equal=t.equal
local U=t.unit
local secret,isSecret,noop=U.secret,U.isSecret,U.noop

-- Cena do jogador com o alvo ligado. O contêiner de efeitos do cliente é simulado pelo contrato do 120107:
-- cria botões em lotes de 10, recusa acesso a eles com efeitos protegidos e só atualiza quando pedido.
local function targetScene(width,height,options)
    options=options or {}
    local s=U.scene(width,height,options)
    local e,n=s.r.env,s.n
    s.shown=nil
    e.TargetFrame={GetName=function() return "TargetFrame" end}
    e.AnchorUtil={FlowDirection={Left="left",Down="down"}}
    e.AuraContainerSortMethod={Expiration=4}; e.AuraContainerSortDirection={Normal=0}
    local create=e.CreateFrame
    e.CreateFrame=function(kind,name,parent,template,id)
        if kind=="AuraContainer" and options.auras==false then error("tipo desconhecido") end
        local before=s.combat
        -- Botões de efeito e regiões comuns podem nascer em combate.
        if kind=="AuraButton" then s.combat=false end
        local f=create(kind,name,parent,template,id)
        s.combat=before
        function f:SetClipsChildren(value) self.clips=value end
        function f:SetAlphaFromBoolean(value,on,off)
            self.alphaInput=value
            if not isSecret[value] then self:SetAlpha(value and on or off) end
        end
        function f:SetStatusBarColor(...) self.barColor={...} end
        function f:SetTimerDuration(duration,interpolation,direction)
            if s.refuseDuration then error("duração recusada") end
            self.duration,self.direction=duration,direction
        end
        local createLabel=f.CreateFontString
        function f:CreateFontString(...)
            local label=createLabel(self,...)
            label.SetAlphaFromBoolean=self.SetAlphaFromBoolean
            return label
        end
        local texture=f.CreateTexture
        function f:CreateTexture(...)
            local o=texture(self,...)
            function o:SetSpriteSheetCell(cell,rows,columns) self.cell,self.sheet=cell,rows.."x"..columns end
            function o:SetAtlas(atlas) self.atlas=atlas end
            local setTexture=o.SetTexture
            function o:SetTexture(value,...)
                if isSecret[value] then self.secretTexture=value; return end
                return setTexture(self,value,...)
            end
            return o
        end
        if kind=="AuraContainer" then
            equal(template,"CustomAuraContainerTemplate")
            s.container=f; f.groups={}; f.updates=0
            f.SetFlowLayoutAnchorPoint=noop
            function f:SetFlowLayoutGrowthDirection(x,y) self.growth=x.."/"..y end
            function f:SetFlowLayoutMaximumLineSize(value) self.line=value end
            function f:SetUnit(unit) self.unit=unit end
            function f:AddAuraGroup(key,filter,spec)
                local g={filter=filter,spec=spec,enabled=true,buttons={}}
                self.groups[key]=g
                for i=1,10 do
                    local b=e.CreateFrame("AuraButton",nil,f)
                    for _,method in ipairs({"SetIcon","SetDurationText"}) do
                        b[method]=function(self,region) assert(region); self[method.."Value"]=region end
                    end
                    function b:SetTooltipAnchorPoint(point) self.tip=point end
                    function b:SetMouseClickEnabled(value) self.click=value end
                    spec.initializeFrame(b)
                    local size=b.SetSize
                    function b:SetSize(...) assert(not s.sealed,"efeito protegido"); return size(self,...) end
                    g.buttons[i]=b
                end
            end
            function f:SetAuraGroupMaxFrameCount(key,count) self.groups[key].spec.maxFrameCount=count end
            function f:SetAuraGroupLayout(key,layout) self.groups[key].spec.layout=layout end
            function f:SetAuraGroupEnabled(key,value) self.groups[key].enabled=value end
            function f:SetAuraGroupCandidateFilters(key,value) self.groups[key].candidates=value end
            function f:UpdateAllAuras() self.updates=self.updates+1 end
        end
        return f
    end
    s.unit.target={name="Arcturis",level=81,power=3,token="ENERGY",max=100}
    s.there=options.empty~=true
    s.target={attack=true,class="rareelite",kind="Fera"}
    local T=s.target
    e.UnitExists=function() return s.there end
    e.UnitIsVisible=function() return s.there end
    e.UnitIsConnected=function() return T.offline~=true end
    e.UnitPlayerControlled=function() return T.player==true end
    e.UnitIsPlayer=function() return T.player==true end
    e.UnitIsTapDenied=function() return T.tapped==true end
    e.UnitCanAttack=function() return T.attack end
    e.UnitCreatureType=function() return T.kind,T.id end
    e.UnitIsGameObject=function() return T.object==true end
    e.UnitIsPVP=function() return T.pvp end
    e.UnitIsPVPFreeForAll=function() return T.ffa==true end
    e.UnitFactionGroup=function(unit) if unit=="player" then return s.faction or "Alliance" end; return T.faction end
    e.UnitClassification=function() return T.class end
    e.UnitIsCorpse=function() return T.corpse==true end
    e.UnitIsWildBattlePet=function() return false end
    e.UnitIsBattlePetCompanion=function() return false end
    e.UnitIsQuestBoss=function() return T.quest==true end
    e.UnitDetailedThreatSituation=function(player,target)
        equal(player,"player"); equal(target,"target")
        if s.threat then return false,s.threat.status,s.threat.percent end
    end
    e.UnitIsDeadOrGhost=function(unit) if unit=="target" then return T.dead==true end; return s.dead==true end
    e.GetRaidTargetIndex=function() return T.mark end
    local exists,name,health=e.UnitExists,e.UnitName,e.UnitHealthPercent
    e.UnitExists=function(unit) if unit=="targettarget" then return s.tot~=nil end; return exists(unit) end
    e.UnitName=function(unit) if unit=="targettarget" then return s.tot.name end; return name(unit) end
    e.UnitHealthPercent=function(unit,...) if unit=="targettarget" then return s.tot.life end; return health(unit,...) end
    e.UnitIsDead=function(unit) return unit=="targettarget" and s.tot.dead end
    e.UnitIsUnit=function() return s.tot and s.tot.you end
    e.UnitInVehicle=function() return s.vehicle end
    e.Enum.StatusBarTimerDirection={ElapsedTime=1,RemainingTime=2}
    e.Enum.StatusBarInterpolation={Immediate=0}
    e.UnitCastingInfo=function()
        local cast=s.cast
        if cast and not cast.channel then return cast.name,nil,cast.icon,nil,nil,false,nil,cast.shield,nil,cast.id end
    end
    e.UnitChannelInfo=function()
        local cast=s.cast
        if cast and cast.channel then return cast.name,nil,cast.icon,nil,nil,false,cast.shield,nil,false,0,cast.id end
    end
    e.UnitCastingDuration=function() return s.cast.duration end
    e.UnitChannelDuration=e.UnitCastingDuration
    e.C_Timer.NewTimer=function(delay,fn)
        local timer={fn=fn,Cancel=function(self) self.cancelled=true end}
        s.castTimer=timer
        return timer
    end
    s.nativeTarget=true
    n.NativeTarget={Active=function() return not s.nativeTarget end,Resume=noop,Full=function() return s.full==true end,
        Disable=function(full) assert(not s.combat); s.nativeTarget=false; s.full=full end,
        Restore=function() assert(not s.combat); s.nativeTarget=true end}
    t.loadModule("Integration/TargetView.lua",n,e)
    t.loadModule("Integration/TargetExtras.lua",n,e)
    t.loadModule("Integration/TargetFrame.lua",n,e)
    s.alvo=n.TargetFrameUI
    s.alvo.Initialize(s.settings)
    local listener=s.listener
    s.ear=listener
    function s.aim(name,...) listener.scripts.OnEvent(listener,name,...) end
    if options and options.target==false then s.settings.Set("targetFrameEnabled",false) end
    if options.extras then s.settings.Set("targetExtras",true) end
    if options.beforeEntry then options.beforeEntry(s) end
    s.aim("PLAYER_ENTERING_WORLD")
    return s
end

t.test("texto das barras: configurações independentes no alvo e no jogador",function()
    local s=targetScene(1920,1080)
    local player,target=s.player.Surface().view,s.alvo.Surface().view
    s.combat=true
    s.settings.Apply({barTextTargetHealth="none",barTextTargetPower="val",barTextPlayerPower="pct"})
    s.clean()
    assert(not target.health.value.shown and not target.health.percent.shown)
    assert(target.power.value.shown and not target.power.percent.shown)
    assert(player.health.value.shown and player.health.percent.shown)
    assert(not player.power.value.shown and player.power.percent.shown)
end)

t.test("janela do alvo: quadro seguro, valores protegidos, troca e perda de alvo em combate",function()
    local s=targetScene(1920,1080)
    s.clean()
    local ui=s.alvo
    local surface=assert(ui.Surface())
    local root,v=surface.root,surface.view
    equal(root.template,"SecureUnitButtonTemplate"); equal(root:GetAttribute("unit"),"target")
    equal(root:GetAttribute("*type1"),"target"); equal(root:GetAttribute("*type2"),"togglemenu"); equal(root.clicks,"AnyUp")
    equal(root.driver,"visibility [petbattle] hide; show"); equal(s.nativeTarget,false); assert(ui.SecureFields())
    assert(v.front.shown and v.art.shown and not v.empty.shown)
    equal(v.name.text,"Arcturis"); equal(v.tag.text,"Fera · Raro elite"); equal(v.level.text,81)
    assert(isSecret[v.health.status.value] and isSecret[v.health.value.text] and isSecret[v.power.status.value])
    assert(v.colors:find("hostile")); assert(not v.mark.shown and not v.quest.shown)
    for _,frame in ipairs({root,v.art,v.front,v.empty,v.strip,v.health.status,v.power.status,s.container}) do equal(frame.scripts.OnUpdate,nil) end
    -- Em combate, a troca e a perda do alvo só mexem em conteúdo: qualquer chamada protegida da raiz falharia.
    s.combat=true
    local left,top,wide,tall=root.left,root.top,root.width,root.height
    s.unit.target={name="Lunaris com um nome comprido demais para a janela",level=0,power=0,token="MANA",max=0}
    s.target.attack,s.target.class,s.target.kind,s.target.mark,s.target.quest=false,"normal","Humanoide",8,true
    local updates=s.container.updates
    s.aim("PLAYER_TARGET_CHANGED"); s.clean()
    equal(v.level.text,"??"); equal(v.tag.text,"Humanoide"); assert(v.colors:find("friendly"))
    assert(v.name.width<=v.g.bodyWidth and not v.tag.shown,"nome por cima da classificação")
    equal(v.mark.cell,8); equal(v.mark.sheet,"4x4"); assert(v.mark.shown and v.quest.shown)
    assert(not v.power.value.shown); equal(s.container.updates,updates+1)
    s.there=false; s.aim("PLAYER_TARGET_CHANGED"); s.clean()
    assert(v.empty.shown and not v.front.shown and not v.art.shown and root.shown); equal(v.none.text,"Sem alvo")
    s.read=nil; s.aim("UNIT_HEALTH","target"); equal(s.read,nil)
    s.there=true; s.aim("PLAYER_TARGET_CHANGED"); assert(v.front.shown and not v.empty.shown)
    for i,value in ipairs({root.left or 0,root.top or 0,root.width,root.height}) do equal(value,({left or 0,top or 0,wide,tall})[i]) end
    -- Vida, nível, classificação, reação, morte e marcador por evento.
    s.read=nil; s.aim("UNIT_HEALTH","target"); equal(s.read,"target")
    s.unit.target.level=70; s.aim("UNIT_LEVEL","target"); equal(v.level.text,70)
    s.unit.target.name="Bronn"; s.target.class="worldboss"; s.aim("UNIT_CLASSIFICATION_CHANGED","target"); equal(v.tag.text,"Humanoide · Chefe")
    s.target.attack=true; s.aim("UNIT_FACTION","target"); assert(v.colors:find("hostile"))
    s.target.dead=true; s.aim("UNIT_HEALTH","target"); assert(v.colors:find("dead")); equal(v.portrait.desaturated,true)
    s.target.dead=false; s.target.tapped=true; s.aim("UNIT_FACTION","target"); assert(v.colors:find("dead")); equal(v.portrait.desaturated,false)
    s.target.mark=nil; s.aim("RAID_TARGET_UPDATE"); assert(not v.mark.shown)
    s.clean()
    -- Se o cliente recusar o valor do marcador, o do alvo anterior não fica na tela.
    s.target.mark=3; s.aim("RAID_TARGET_UPDATE"); assert(v.mark.shown)
    v.mark.SetSpriteSheetCell=function() error("valor recusado") end
    s.aim("PLAYER_TARGET_CHANGED"); assert(not v.mark.shown and s.faults[1]:find("target_frame_failed/mark"))
end)

t.test("janela do alvo: identidade e marcador protegidos chegam só aos widgets",function()
    local s=targetScene(1920,1080)
    local v=s.alvo.Surface().view
    s.combat=true
    s.unit.target.name,s.unit.target.level=secret(),secret()
    s.target.kind,s.target.mark=secret(),secret()
    s.aim("PLAYER_TARGET_CHANGED"); s.clean()
    assert(isSecret[v.name.text] and isSecret[v.level.text] and isSecret[v.mark.cell] and v.mark.shown)
    equal(v.tag.text,"Raro elite"); assert(v.tag.shown and v.name.width+v.tag.width<=v.g.bodyWidth)
    -- De volta a um alvo aberto, a medida do nome volta também.
    s.unit.target.name,s.unit.target.level="Bronn",72; s.target.kind,s.target.mark="Humanoide",nil
    s.aim("PLAYER_TARGET_CHANGED"); s.clean()
    equal(v.name.text,"Bronn"); equal(v.level.text,72); assert(not v.mark.shown)
end)

t.test("janela do alvo: efeitos pelo contêiner do cliente, em uma linha e com o filtro do jogo",function()
    local s=targetScene(1920,1080)
    s.clean()
    local v,c=s.alvo.Surface().view,s.container
    equal(c.unit,"target"); equal(c.growth,"left/down"); assert(v.strip.clips and c.parent==v.strip)
    equal(c.groups.own.filter,"HARMFUL|INCLUDE_NAME_PLATE_ONLY|PLAYER"); equal(c.groups.buffs.filter,"HELPFUL")
    assert(c.groups.own.spec.layout.layoutIndex<c.groups.buffs.spec.layout.layoutIndex)
    assert(c.groups.own.enabled); equal(c.groups.other.candidates.isFromPlayerOrPlayerPet,false)
    local b=c.groups.own.buttons[1]
    assert(b.SetIconValue and b.SetDurationTextValue and b.click==false); equal(b.width,v.g.icon)
    assert(v.g.columns*(v.g.icon+.2*v.g.q)-.2*v.g.q<=v.g.bodyWidth+.01)
    assert(b.SetDurationTextValue~=nil and select(2,b.SetDurationTextValue:GetFont())==s.n.FontAPI.Scale(100).number)
    -- Aliado ou jogador: todos os debuffs, como no jogo.
    s.target.attack=false; s.combat=true; s.aim("PLAYER_TARGET_CHANGED"); s.clean()
    assert(not c.groups.own.enabled and c.groups.other.candidates==nil)
    s.combat=false
    -- Texto maior refaz as medidas. Com efeitos protegidos o cliente recusa e a próxima vez tenta de novo.
    s.sealed=true; s.settings.Set("textSize",130)
    assert(s.faults[1]:find("target_frame_failed/auras_layout")); s.sealed=nil
    s.settings.Set("actionRows","1"); equal(b.width,v.g.icon)
    -- Sem o contêiner, o resto da janela continua.
    local bare=targetScene(1920,1080,{auras=false})
    assert(bare.faults[1]:find("target_frame_failed/auras")); equal(#bare.faults,1)
    equal(bare.alvo.Surface().view.name.text,"Arcturis"); equal(bare.nativeTarget,false)
end)

t.test("janela do alvo e do jogador: entrada, recarga e falhas persistentes",function()
    for _,full in ipairs({false,true}) do
        for _,player in ipairs({false,true}) do
            for _,target in ipairs({false,true}) do
                for _,stage in ipairs({"layout","resume"}) do
                    for session=1,2 do
                        local s=targetScene(1920,1080,{player=player,target=target,extras=full})
                        local warnings={}
                        s.n.Wow.Print=function(text) warnings[#warnings+1]=text end
                        local function fail() error("falha persistente") end
                        if stage=="layout" then
                            s.n.PlayerView.Layout=fail
                            s.n.TargetView.Layout=fail
                        else
                            s.n.NativePlayer.Resume=fail
                            s.n.NativeTarget.Resume=fail
                        end
                        for entry=1,2 do
                            if player then s.event("PLAYER_ENTERING_WORLD") end
                            if target then s.aim("PLAYER_ENTERING_WORLD") end
                        end
                        equal(s.prompts,nil)
                        equal(#warnings,(player and 1 or 0)+(target and 1 or 0))
                        equal(#s.faults,#warnings)
                        for _,fault in ipairs(s.faults) do assert(fault:find("/"..stage)) end
                        for _,warning in ipairs(warnings) do assert(not warning:find("recarreg")) end
                        assert(player and s.player.Surface().root.shown or not player and s.native)
                        assert(target and s.alvo.Surface().root.shown or not target and s.nativeTarget)
                        if target then
                            equal(s.full,full)
                            assert(not s.alvo.ReloadNeeded())
                            s.settings.Set("targetExtras",not full)
                            equal(s.prompts,1)
                            assert(s.alvo.ReloadNeeded())
                        end
                        if player then
                            s.settings.Set("playerFrameEnabled",false)
                            equal(s.prompts,target and 2 or 1)
                            assert(s.player.ReloadNeeded())
                        end
                        if target then
                            s.settings.Set("targetFrameEnabled",false)
                            equal(s.prompts,player and 3 or 2)
                        end
                    end
                end
            end
        end
    end
end)

t.test("recarga: entrada com perfil tardio e escolha diferente da anterior",function()
    for _,combat in ipairs({false,true}) do
        local fresh=targetScene(1920,1080,{beforeEntry=function(s)
            s.n.UnitFrame.WaitForProfile()
            assert(s.profiles.Bind("Player-2"))
            assert(s.profiles.Create("Sem janela"))
            assert(s.settings.Set("targetFrameEnabled",false))
            assert(s.profiles.Bind("Player-1"))
            s.combat=combat
            s.prompts=0
        end})
        assert(fresh.nativeTarget)
        if combat then
            fresh.combat=false
            fresh.aim("PLAYER_REGEN_ENABLED")
        end
        assert(fresh.profiles.Bind("Player-2"))
        fresh.n.UnitFrame.ProfileReady()
        equal(fresh.prompts,0)
        assert(fresh.nativeTarget)
    end
end)

t.test("janela do alvo: escolha por perfil e recarga das duas opções",function()
    local s=targetScene(1920,1080)
    local initial=s.profiles.Active()
    s.full=true
    s.aim("PLAYER_ENTERING_WORLD")
    equal(s.prompts,nil)
    s.full=false
    s.settings.Set("targetExtras",true)
    equal(s.prompts,1)
    s.profiles.Create("Outro")
    assert(not s.settings.Read("targetExtras"))
    s.profiles.Use(initial)
    assert(s.settings.Read("targetExtras"))
    s.settings.Set("playerFrameEnabled",false)
    s.settings.Set("targetFrameEnabled",false)
    s.profiles.Use("Outro")
    s.profiles.Use(initial)
    local settings=s.n.Settings.Open(s.root)
    assert(not settings.Read("playerFrameEnabled") and not settings.Read("targetFrameEnabled"))
    assert(settings.Read("targetExtras"))
    local reloaded=targetScene(1920,1080,{extras=settings.Read("targetExtras")})
    assert(reloaded.full and reloaded.alvo.Surface().extras.active)
    equal(reloaded.prompts,nil)
    local fresh=targetScene(1920,1080,{player=false,target=false,extras=true})
    assert(fresh.native and fresh.nativeTarget and not fresh.player.Surface() and not fresh.alvo.Surface())
    equal(fresh.prompts,nil)
end)

t.test("janela do alvo: opção em combate espera, mantém a janela até a recarga",function()
    local s=targetScene(1920,1080)
    local ui=s.alvo
    local root=ui.Surface().root
    s.combat=true; s.settings.Set("targetFrameEnabled",false)
    assert(ui.Surface().pending and not s.nativeTarget and root.shown and not ui.Off())
    s.combat=false; s.aim("PLAYER_REGEN_ENABLED")
    assert(ui.ReloadNeeded() and s.prompts==1 and not s.nativeTarget and root.shown and next(s.ear.events))
    assert(s.player.Surface() and not s.native and s.bars.union.target.c[4].shown)
    local fresh=targetScene(1920,1080,{target=false})
    assert(fresh.nativeTarget and fresh.alvo.Off() and not next(fresh.ear.events))
    assert(fresh.player.Surface() and not fresh.bars.union.target.c[4].shown and not fresh.bars.union.edge.k2.shown)
    fresh.settings.Set("targetFrameEnabled",true); fresh.clean()
    assert(fresh.alvo.Surface() and not fresh.nativeTarget)
    s.settings.Set("targetFrameEnabled",true); s.clean()
    assert(not ui.ReloadNeeded() and root.shown)
    s.n.TargetView.Layout=function() error("desenho inválido") end
    ui.Layout()
    assert(not s.nativeTarget and ui.Surface() and root.shown and not ui.ReloadNeeded() and s.prompts==1 and s.player.Surface()); assert(s.faults[1]:find("target_frame_failed/layout"))
end)

t.test("bloco central: ajustes por linha, extremos e encaixe das duas janelas",function()
    for _,screen in ipairs({{1280,720},{1920,1080},{3440,1440}}) do
        local s=targetScene(screen[1],screen[2])
        local h=s.settings
        for _,size in ipairs({85,100,130}) do
            h.Set("textSize",size)
            for count=1,3 do
                h.Set("actionRows",tostring(count))
                local b=s.bars.block
                equal(b.width,b.side*12.88+b.side*.14+b.side*1.24)
                equal(b.height,b.side*1.14+(count-1)*(b.side*1.14+b.side*.11)+b.side*.6)
                for _,case in ipairs({{70,0},{130,300},{70,300},{130,0}}) do
                    local changes={}
                    for i=1,3 do
                        local key="actionRow"..i
                        changes[key.."Scale"]=i==1 and case[1] or i==2 and 100 or 130
                        changes[key.."Gap"]=i==1 and case[2] or i==2 and 0 or 300
                    end
                    assert(h.Apply(changes))
                    s.clean()
                    local block=s.bars.block
                    local player,target=s.player.Bounds(),s.alvo.Bounds()
                    local detail=screen[1].." / "..size.." / "..count.." / "..case[1].." / "..case[2]
                    assert(player.left>=-.01 and target.left+target.width+(target.reach and target.reach.right or 0)<=screen[1]+.01,detail)
                    assert(math.abs(player.left+player.width-block.left)<.01,detail)
                    assert(math.abs(target.left-block.left-block.width)<.01,detail)
                    assert(block.top>=0 and block.bottom==s.dock.top,detail)
                    local bottom=0
                    for n=1,count do
                        local row=block.rows[n]
                        assert(row.side>0 and row.gap>=0 and row.width<=block.width,detail)
                        assert(row.bottom>=bottom and row.bottom+row.height<=block.height,detail)
                        bottom=row.bottom+row.height
                    end
                    for field,value in pairs(changes) do equal(h.Read(field),value) end
                end
                for n=1,3 do
                    h.Set("actionRow"..n.."Scale",100)
                    h.Set("actionRow"..n.."Gap",100)
                end
            end
        end
    end
end)

t.test("janela do alvo: contorno espelhado, texto, saída do veículo e área livre em três tamanhos",function()
    for _,screen in ipairs({{3440,1440},{1920,1080},{1280,720}}) do
        local s=targetScene(screen[1],screen[2])
        local v,p=s.alvo.Surface().view,s.player.Surface().view
        for _,size in ipairs({85,100,130}) do
            for rows=1,3 do
                s.settings.Set("textSize",size); s.settings.Set("actionRows",tostring(rows)); s.clean()
                local where=screen[1].."x"..screen[2].." "..size.."% "..rows
                local own,block=s.box(v.root),s.bars.block
                local scale=s.n.FontAPI.Scale(size)
                assert(math.abs(own.left-block.left-block.width)<.1 and own.left+own.width<=screen[1]+.1,where)
                assert(math.abs(own.top+own.height-block.bottom)<.1,where)
                equal(select(2,v.name:GetFont()),scale.name); equal(select(2,v.none:GetFont()),scale.italic)
                assert(v.health.frame.height>=scale.number*1.3 and v.g.icon+.2*v.g.q>=scale.number*1.2,where)
                -- Os tempos dos efeitos ficam dentro do couro.
                assert(v.strip.height and v.g.pad+v.g.body<=own.height+.1,where)
                local union=s.bars.union
                assert(not v.edge.c[1].shown and not s.bars.edge.c[1].shown and union.edge.c[1].shown,where)
                assert(math.abs(union.edge.s[2].width+.64*block.side-(own.left+own.width-s.box(p.root).left))<.1,where)
                equal(union.edge.k2.shown,union.fill2.shown)
                -- Todo trecho do aro tem comprimento positivo: nenhum canto passa por cima do outro.
                for _,o in ipairs({union.edge,union.seam}) do
                    for i,line in ipairs(o.s) do if line.shown then assert(line.width>=0 and line.height>=0,where.." fio "..i) end end
                end
                -- A saída do veículo se ancora nas barras, pelo canto inferior direito delas.
                local button=s.bars.exit
                local point,anchor,relative,x,y=unpack(button.points[#button.points])
                assert(anchor==s.bars.frame and relative=="BOTTOMRIGHT",where.." âncora da saída")
                local left=block.left+block.width+x-(point=="BOTTOMRIGHT" and button.width or 0)
                local bottom=block.bottom-y
                assert(left>=0 and left+button.width<=screen[1]+.1,where.." saída fora da tela")
                assert(left>=own.left+own.width-.1 or bottom<=math.min(own.top,block.top)+.1,where.." saída sobre a janela")
            end
        end
        s.n.CornersUI.Apply()
        local corner,own=s.box(s.n.CornersUI.Surface().right),s.box(v.root)
        assert(corner.left>=own.left+own.width-.1 or corner.top+corner.height<=own.top+.1,"canto sobre a janela em "..screen[1])
    end
end)

t.test("janela do alvo: exemplo do autoteste não toca no alvo real, com e sem as barras",function()
    local s=targetScene(1920,1080,{bars=false})
    s.clean()
    local v=s.alvo.Surface().view
    assert(v.edge.c[1].shown and v.leather.c[1].shown)
    local sample={name="Exemplo",tag="Fera · Elite",level="81",mode="hostile",token="ENERGY",portrait=1,mark=3,
        health={percent=62,text="2,4 mi"},power={percent=55,text="55"},auras={{icon=1,text="12 s",debuff=true},{icon=2,text=""}}}
    s.read=nil; s.alvo.UseFixture(sample); s.clean()
    equal(s.read,nil); equal(v.name.text,"Exemplo"); equal(v.health.percent.text,"62%"); equal(v.root.strata,"DIALOG")
    assert(not s.container.shown and v.samples[2].frame.shown); equal(v.samples[1].time.text,"12 s")
    s.aim("PLAYER_TARGET_CHANGED"); equal(v.name.text,"Exemplo")
    s.alvo.UseFixture({empty=true}); assert(v.empty.shown and not v.front.shown)
    s.alvo.UseFixture(nil); s.clean()
    assert(s.container.shown and not v.samples[1].frame.shown and v.name.text=="Arcturis"); equal(v.root.strata,"LOW")
end)

-- Molduras, caveira, estandarte, medalhão e silhueta à vista, pelo nome do arquivo.
local function pieces(v)
    local function name(o) return o.shown and tostring(o.texture):match("target(%w+)$") or nil end
    return {frame=name(v.frame),flag=name(v.flag),medal=name(v.medal),figure=name(v.figure),
        crest=v.crest.shown and v.crest.texture or nil,boss=v.boss.shown==true}
end
-- Retângulo na tela, seguindo as âncoras até a raiz. O s.box do cenário só lê quadros presos ao UIParent.
local function area(s,v,o)
    if o==v.root then return s.box(o) end
    if o==v.front then return s.box(v.root) end
    local point,target,relative,x,y=unpack((assert(o.points and o.points[1],"região sem ponto")))
    assert(relative=="TOPLEFT" and (point=="TOPLEFT" or point=="TOPRIGHT"),"âncora inesperada")
    local base=area(s,v,target)
    return {left=base.left+x-(point=="TOPRIGHT" and o.width or 0),top=base.top-y,width=o.width,height=o.height}
end

t.test("janela do alvo: moldura de cada classificação, caveira no chefe e troca em combate sem mover o quadro",function()
    local s=targetScene(1920,1080)
    s.clean()
    local v=s.alvo.Surface().view
    local root,T=v.root,s.target
    local before=s.box(root)
    local bar=area(s,v,v.health.frame)
    s.combat=true
    T.id=1
    for _,case in ipairs({{"normal"},{"trivial"},{"minus"},{"elite","FrameElite"},{"rare","FrameRare"},{"rareelite","FrameRareElite"},
        {"worldboss","FrameBoss"},{"normal"}}) do
        T.class=case[1]; s.aim("PLAYER_TARGET_CHANGED"); s.clean()
        local p=pieces(v)
        equal(p.frame,case[2]); equal(p.boss,case[1]=="worldboss"); equal(v.level.shown,not p.boss); equal(v.badge[1].shown,not p.boss)
        -- O aro comum sai com a moldura, e só o retrato sobe.
        equal(v.collar.c[1].shown,case[2]==nil); equal(v.beads[1].shown,case[2]==nil)
        local lift=case[2] and 1.3*v.g.q or 0
        assert(math.abs(area(s,v,v.art).top-before.top+lift)<.1 and math.abs(area(s,v,v.pins).top-before.top+lift)<.1,case[1])
        for box,old in pairs({[s.box(root)]=before,[area(s,v,v.health.frame)]=bar}) do
            for _,key in ipairs({"left","top","width","height"}) do equal(box[key],old[key]) end
        end
    end
    -- O nível real continua no selo, inclusive o desconhecido de um chefe de masmorra.
    T.class="elite"; s.unit.target.level=-1; s.aim("PLAYER_TARGET_CHANGED"); equal(v.level.text,"??"); assert(v.level.shown)
    T.class="rare"; s.aim("UNIT_CLASSIFICATION_CHANGED","target"); equal(pieces(v).frame,"FrameRare")
    -- Marcador de raide e aviso de chefe de missão ficam acima da moldura e do estandarte.
    T.mark,T.quest=8,true; T.faction,T.pvp="Horde",true; s.aim("PLAYER_TARGET_CHANGED"); s.clean()
    assert(v.mark.shown and v.quest.shown and v.mark.parent==v.pins and v.quest.parent==v.pins)
    equal(v.pins.mouse or false,false); equal(v.pins.scripts.OnUpdate,nil)
    s.there=false; s.aim("PLAYER_TARGET_CHANGED"); assert(not v.art.shown and not v.front.shown)
end)

t.test("janela do alvo: estandarte da própria facção, da outra e de livre para todos, por evento",function()
    local s=targetScene(1920,1080)
    local v,T=s.alvo.Surface().view,s.target
    s.combat=true
    local ink=s.n.DialogueThemes.Resolve(nil,nil,"nerdistorias").ink
    local shade
    local kit=s.n.Window.Kit
    local paint=kit.ink
    kit.ink=function(object,hex,alpha) if object==v.name then shade=hex end; return paint(object,hex,alpha) end
    local function check(flag,crest,hot,event,unit)
        s.aim(event or "UNIT_FACTION",unit or "target"); s.clean()
        local p=pieces(v)
        equal(p.flag,flag); equal(p.crest,crest); equal(shade,hot and "ff6a50" or ink)
    end
    T.faction,T.pvp="Alliance",false; check(nil,nil,false)
    T.pvp=true; check("PvpAlliance",516949,false)
    T.faction="Horde"; check("PvpHorde",516953,true)
    -- Mudou a facção do jogador, não a do alvo.
    s.faction="Horde"; check("PvpHorde",516953,false,"UNIT_FACTION","player")
    T.ffa=true; check("PvpFFA",nil,true)
    T.ffa,T.faction=false,"Neutral"; check(nil,nil,false)
    T.faction=nil; check(nil,nil,false,"PLAYER_TARGET_CHANGED")
    -- Regra de jogo que desliga o PvP nos quadros.
    T.faction="Horde"; check("PvpHorde",516953,false)
    s.r.env.Enum.GameRule={UnitFramePvPContextualDisabled=7}
    s.r.env.C_GameRules={IsGameRuleActive=function(rule) return rule==7 end}
    check(nil,nil,false)
    kit.ink=paint
end)

t.test("janela do alvo: medalhão dos dez tipos pelo identificador e silhueta só sem retrato",function()
    local s=targetScene(1920,1080)
    local v,T=s.alvo.Surface().view,s.target
    s.combat=true
    -- O texto é sempre o mesmo: quem decide é o identificador.
    T.kind,T.class="Texto traduzido","normal"
    for id,name in pairs({[1]="Beast",[2]="Dragonkin",[3]="Demon",[4]="Elemental",[6]="Undead",[7]="Humanoid",[8]="Critter",[9]="Mech",[12]="Pet",[14]="Pet"}) do
        T.id=id; s.aim("PLAYER_TARGET_CHANGED"); s.clean()
        local p=pieces(v)
        equal(p.medal,"Type"..name); equal(p.figure,"Kind"..name)
        local medal,label=area(s,v,v.medal),area(s,v,v.name)
        assert(label.left+label.width<=medal.left+.35*v.g.q+.1,"nome sob o medalhão")
    end
    T.id,T.kind=7,"Texto traduzido"
    s.aim("UNIT_MODEL_CHANGED","target")
    equal(pieces(v).figure,"KindHumanoid"); equal(v.figure.parent,v.portrait.parent)
    T.id=secret()
    s.aim("UNIT_MODEL_CHANGED","target"); s.clean()
    equal(pieces(v).figure,nil); assert(v.back.shown)
    T.object,T.id=true,nil; s.aim("PLAYER_TARGET_CHANGED"); equal(pieces(v).medal,"TypeObject"); T.object=nil
    for _,id in ipairs({5,10,11,13,15}) do
        T.id=id; s.aim("PLAYER_TARGET_CHANGED"); s.clean()
        assert(not v.medal.shown and not v.figure.shown); equal(v.g.medal,0)
    end
    -- A silhueta fica atrás do retrato. Na troca, a imagem do alvo anterior sai antes de pedir a nova.
    T.id=3; v.portrait.texture="anterior"
    local seen="não pedido"
    s.r.env.SetPortraitTexture=function(texture) seen=texture.texture end
    s.aim("PLAYER_TARGET_CHANGED"); equal(seen,nil); assert(v.figure.shown)
    equal(v.figure.layer or "BACKGROUND","BACKGROUND")
    -- Outros eventos não apagam o retrato, para ele não piscar.
    v.portrait.texture="atual"; s.aim("UNIT_FLAGS","target"); equal(seen,"atual")
end)

t.test("janela do alvo: tipo e PvP protegidos somem sem levar as outras peças",function()
    local s=targetScene(1920,1080)
    local v,T=s.alvo.Surface().view,s.target
    s.combat=true
    T.class,T.id,T.faction,T.pvp="elite",3,"Horde",true
    s.aim("PLAYER_TARGET_CHANGED"); s.clean()
    equal(pieces(v).flag,"PvpHorde"); equal(pieces(v).medal,"TypeDemon")
    T.kind,T.id,T.pvp,s.unit.target.name=secret(),secret(),secret(),secret()
    s.aim("PLAYER_TARGET_CHANGED"); s.clean()
    local p=pieces(v)
    equal(p.frame,"FrameElite"); equal(p.flag,nil); equal(p.crest,nil); equal(p.medal,nil); equal(p.figure,nil)
    assert(isSecret[v.name.text]); equal(v.tag.text,"Elite")
    -- Livre para todos é público, mesmo com a identidade protegida.
    T.ffa=true; s.aim("UNIT_FACTION","target"); s.clean(); equal(pieces(v).flag,"PvpFFA")
    -- Se uma leitura falhar, nada do alvo anterior fica, e nome e vida continuam.
    s.unit.target.name="Bronn"; T.id=3
    s.r.env.UnitClassification=function() if not s.once then s.once=true; error("recusado") end; return "elite" end
    s.aim("PLAYER_TARGET_CHANGED")
    p=pieces(v); equal(p.frame,nil); equal(p.flag,nil); equal(p.medal,nil)
    equal(v.name.text,"Bronn"); assert(isSecret[v.health.status.value]); assert(s.faults[1]:find("target_frame_failed/insignia"))
end)

t.test("janela do alvo: outros temas ficam sem as peças, e a moldura cabe na tela",function()
    local s=targetScene(1920,1080)
    local T=s.target
    T.class,T.id,T.faction,T.pvp="worldboss",3,"Horde",true
    s.settings.Set("themeAuto",false)
    for _,theme in ipairs({"neutral","quelthalas","alliance","horde","druid","hunter"}) do
        s.settings.Set("theme",theme); s.clean()
        local v=s.alvo.Surface().view
        local p=pieces(v)
        assert(not (p.frame or p.flag or p.medal or p.figure or p.crest or p.boss) and v.level.shown and v.badge[1].shown,theme)
        equal(v.g.space,.5*v.g.q); equal(v.g.reach,nil); equal(area(s,v,v.art).top,s.box(v.root).top); assert(not v.collar.c[1].shown)
    end
    for _,screen in ipairs({{3440,1440},{1920,1080},{1280,720}}) do
        local z=targetScene(screen[1],screen[2])
        z.target.class="worldboss"
        for _,size in ipairs({85,100,130}) do
            z.settings.Set("textSize",size); z.clean()
            local v=z.alvo.Surface().view
            local where=screen[1].."x"..screen[2].." "..size.."%"
            local frame,bounds,p=area(z,v,v.frame),z.alvo.Bounds(),v.g.portrait
            equal(pieces(v).frame,"FrameBoss")
            assert(math.abs(frame.width-2.44*p)<.1,where)
            local right=frame.left+.9941*frame.width
            assert(right<=screen[1]+.5,where.." moldura fora da tela "..right)
            assert(frame.top+.9492*frame.height<=screen[2],where.." pingente fora da tela")
            assert(right<=bounds.left+bounds.width+1 and frame.top+.041*frame.height>=bounds.top-1,where.." moldura fora da área reservada")
        end
    end
end)

local function targetTree(s)
    local e,frame=s.env,s.frame
    return function(name)
        local f=frame(name,e.UIParent)
        for _,event in ipairs({"PLAYER_TARGET_CHANGED","UNIT_HEALTH","RAID_TARGET_UPDATE"}) do f:RegisterEvent(event) end
        f:RegisterUnitEvent("UNIT_TARGET","target")
        f.TargetFrameContainer=frame(nil,f); f.TargetFrameContent=frame(nil,f)
        f.TargetFrameContent:SetPoint("TOPLEFT",f,"TOPLEFT",1,2)
        local context=frame(nil,f.TargetFrameContent); f.TargetFrameContent.TargetFrameContentContextual=context
        context.NumericalThreat=frame(nil,context); context.NumericalThreat:SetPoint("BOTTOM",f.TargetFrameContent,"TOP",0,0)
        f.bar=frame(nil,f.TargetFrameContent); f.bar:RegisterUnitEvent("UNIT_HEALTH","target")
        f.auras=frame(nil,context); f.auras.GetObjectType=function() return "AuraContainer" end
        f.spellbar=frame(name.."SpellBar",f); f.totFrame=frame(name.."ToT",f)
        f.spellbar:RegisterEvent("PLAYER_TARGET_CHANGED")
        for _,piece in ipairs({context.NumericalThreat,f.spellbar,f.totFrame}) do piece.watch=true end
        return f
    end
end
t.test("janela do alvo: esvazia o quadro nativo, mantém conjuração e alvo do alvo e devolve",function()
    local s=U.native("DRUID",{modules={"NativeUnit","NativeTarget"}})
    local e,N,tree=s.env,s.n.NativeTarget,targetTree(s)
    local target,focus,boss=tree("TargetFrame"),tree("FocusFrame"),tree("Boss1TargetFrame")
    local threat=target.TargetFrameContent.TargetFrameContentContextual.NumericalThreat
    local home=threat.parent
    local function issues() local list={}; N.Audit(noop,list); return table.concat(list,", ") end
    s.combat=true; N.Disable(); assert(not N.Active()); s.combat=false
    for _=1,2 do
        N.Disable(); assert(N.Active()); equal(issues(),"")
        -- A casca segue visível e com os eventos das peças vivas. Retrato, barras e efeitos ficam ocultos e mudos.
        assert(target:IsVisible() and not target.mouse and target.parent==e.UIParent)
        assert(target:IsEventRegistered("PLAYER_TARGET_CHANGED") and target:IsEventRegistered("UNIT_TARGET"))
        assert(not target:IsEventRegistered("UNIT_HEALTH") and not target:IsEventRegistered("RAID_TARGET_UPDATE"))
        assert(not target.bar:IsVisible() and not target.bar:IsEventRegistered("UNIT_HEALTH") and not target.auras:IsVisible())
        for _,piece in ipairs({target.spellbar,target.totFrame}) do assert(piece:IsVisible() and piece.mouse); equal(piece.parent,target) end
        assert(target.spellbar:IsEventRegistered("PLAYER_TARGET_CHANGED"))
        target.mouse=true
        s.combat=true; N.Resume(); assert(target.mouse)
        s.combat=false; N.Resume(); assert(not target.mouse)
        equal(issues(),"")
        assert(threat:IsVisible()); equal(threat.parent,target); equal(threat.points[1][2],target.TargetFrameContent)
        -- Em combate nada volta. Foco e chefes nunca mudam.
        s.combat=true; N.Disable(); assert(N.Active()); s.combat=false
        for _,other in ipairs({focus,boss}) do
            assert(other.bar:IsVisible() and other.mouse and other:IsEventRegistered("UNIT_HEALTH") and other.bar:IsEventRegistered("UNIT_HEALTH"))
        end
        s=U.native("DRUID",{modules={"NativeUnit","NativeTarget"}})
        e,N,tree=s.env,s.n.NativeTarget,targetTree(s)
        target,focus,boss=tree("TargetFrame"),tree("FocusFrame"),tree("Boss1TargetFrame")
        threat=target.TargetFrameContent.TargetFrameContentContextual.NumericalThreat
        home=target.TargetFrameContent.TargetFrameContentContextual
        assert(not N.Active())
        assert(target.bar:IsVisible() and target.mouse and target:IsEventRegistered("UNIT_HEALTH")); equal(threat.parent,home)
        equal(select(2,target.bar:IsEventRegistered("UNIT_HEALTH")),"target"); equal(target.TargetFrameContent.points[1][4],1)
    end
end)

-- OnShow e OnHide da ameaça levam o cliente a comparar a contagem de efeitos, que é protegida: a partir do addon, erro.
t.test("janela do alvo: trocar o quadro nativo não aciona OnShow nem OnHide da ameaça, da conjuração e do alvo do alvo",function()
    for _=1,12 do
        local s=U.native("DRUID",{modules={"NativeUnit","NativeTarget"}})
        targetTree(s)("TargetFrame")
        s.scripts=0
        for _=1,2 do s.n.NativeTarget.Disable() end
        equal(s.scripts,0)
    end
end)

t.test("janela do alvo: consultas protegidas, pré-validação e recusa de alteração",function()
    for _,denied in ipairs({false,true}) do
        local s=U.native("DRUID",{modules={"NativeUnit","NativeTarget"}})
        local target=targetTree(s)("TargetFrame")
        local N=s.n.NativeTarget
        local calls=0
        local function restricted()
            calls=calls+1
            if denied then error("EventRegistrations") end
            return s.secret()
        end
        target.bar.IsEventRegistered,target.bar.IsMouseMotionEnabled=restricted,restricted
        target.auras.GetChildren,target.auras.UnregisterEvent=restricted,restricted
        local content=target.TargetFrameContent
        local threat=content.TargetFrameContentContextual.NumericalThreat
        local anchor=content.GetPoint
        content.GetPoint=restricted
        assert(not pcall(N.Disable) and not N.Active())
        assert(threat.parent==content.TargetFrameContentContextual and content.parent==target and target.bar:IsVisible())
        content.GetPoint=anchor
        local setParent=content.SetParent
        content.SetParent=function(self,parent)
            if parent~=target then error("pai recusado") end
            setParent(self,parent)
        end
        assert(not pcall(N.Disable) and not N.Active())
        assert(threat.parent==content.TargetFrameContentContextual and target.TargetFrameContainer.parent==target)
        assert(content.parent==target and target.bar:IsVisible())
        s=U.native("DRUID",{modules={"NativeUnit","NativeTarget"}})
        target=targetTree(s)("TargetFrame")
        N=s.n.NativeTarget
        target.bar.IsEventRegistered,target.bar.IsMouseMotionEnabled=restricted,restricted
        target.auras.GetChildren,target.auras.UnregisterEvent=restricted,restricted
        calls=0
        N.Disable()
        assert(N.Active() and calls==0 and not target.auras:IsVisible())
        local issues,unknown={},{}
        N.Audit(noop,issues,unknown)
        assert(#issues==0 and table.concat(unknown):find("UNIT_HEALTH") and table.concat(unknown):find("IsMouseMotionEnabled"))
        t.loadModule("Integration/NativeBags.lua",s.n,s.env)
        t.loadModule("Integration/SelfTest.lua",s.n,s.env)
        local skipped={}
        local writer={Skip=function(entry) skipped[#skipped+1]=entry end}
        local audit=s.n.SelfTestAPI.AuditUnit
        assert(audit(N,writer,"janela_alvo"))
        equal(#skipped,#unknown)
        for _,entry in ipairs(skipped) do
            equal(entry.check,"native_unverifiable")
            equal(entry.scene,"janela_alvo")
            assert(entry.detail:find("TargetFrame"))
        end
        target.bar:RegisterUnitEvent("UNIT_POWER_UPDATE","target")
        local original=target.bar.IsEventRegistered
        target.bar.IsEventRegistered=function(frame,event)
            if event=="UNIT_POWER_UPDATE" then return true end
            return original(frame,event)
        end
        local passed,detail=audit(N,writer,"janela_alvo")
        assert(not passed and detail:find("UNIT_POWER_UPDATE"))
        local fresh=U.native("DRUID",{modules={"NativeUnit","NativeTarget"}})
        local other=targetTree(fresh)("TargetFrame")
        other.bar:RegisterUnitEvent("UNIT_HEALTH","target")
        other.bar.UnregisterEvent=function() error("recusado") end
        local reports,warnings=0,0
        fresh.n.DiagnosticAPI={Record=function(_,code,fault)
            equal(code,"native_unit_refused")
            assert(fault.message:find("TargetFrame"))
            reports=reports+1
        end}
        fresh.n.Wow={Print=function() warnings=warnings+1 end}
        fresh.n.NativeTarget.Disable()
        assert(fresh.n.NativeTarget.Active() and reports>0 and warnings==0)
        local refusedIssues,refusedUnknown={},{}
        fresh.n.NativeTarget.Audit(noop,refusedIssues,refusedUnknown)
        assert(table.concat(refusedIssues):find("UNIT_HEALTH"))
        assert(table.concat(refusedUnknown):find("recusado"))
        local count=reports
        fresh.n.NativeTarget.Disable()
        equal(reports,count)
        local shell=U.native("DRUID",{modules={"NativeUnit","NativeTarget"}})
        local live=targetTree(shell)("TargetFrame")
        shell.n.DiagnosticAPI,shell.n.Wow=fresh.n.DiagnosticAPI,fresh.n.Wow
        live.SetMouseClickEnabled=function() error("recusado") end
        live.SetMouseMotionEnabled=function() error("recusado") end
        shell.n.NativeTarget.Disable()
        assert(shell.n.NativeTarget.Active() and live:IsVisible() and live.mouse)
        equal(warnings,1)
        shell.n.NativeTarget.Disable()
        equal(warnings,1)
        local problems={}
        shell.n.NativeTarget.Audit(noop,problems,{})
        assert(table.concat(problems):find("TargetFrame IsMouseClickEnabled"))
        assert(not other.bar:IsVisible() and not other.TargetFrameContainer:IsVisible())
    end
end)

t.test("janela do alvo: indicadores com combate, edição, cinema, esmaecer e mascotes",function()
    local s=targetScene(1920,1080,{extras=true})
    local n,e=s.n,s.r.env
    local surface=s.alvo.Surface()
    local root,v=surface.root,surface.extras
    s.threat={status=2,percent=91}
    s.target.quest=true
    s.cast={name="Magia",duration={},id=1,shield=false}
    s.tot={name="Guarda",life=secret()}
    local function fire(event,unit)
        v.listener.scripts.OnEvent(v.listener,event,unit)
    end
    local function check(expected)
        for _,item in ipairs({v.cast,v.tot,v.threat,v.quest}) do
            equal(item.frame:IsShown(),expected)
            equal(item.frame:GetParent(),root)
            assert(not item.frame.mouse)
        end
    end
    fire("PLAYER_TARGET_CHANGED")
    check(true)
    local point=root.points[1]
    s.aim("PLAYER_REGEN_DISABLED")
    s.combat=true
    s.there=false; s.tot=nil; s.cast=nil
    fire("PLAYER_TARGET_CHANGED")
    check(false)
    s.there=true
    s.cast={name="Magia",duration={},id=2,shield=false}
    s.tot={name="Guarda",life=secret()}
    fire("PLAYER_TARGET_CHANGED")
    check(true)
    equal(root.points[1],point)
    s.combat=false
    s.aim("PLAYER_REGEN_ENABLED")
    check(true)
    equal(root.driver,"visibility [petbattle] hide; show")
    -- A simulação aplica o resultado do driver. O cliente decide a visibilidade real.
    root:Hide()
    for _,item in ipairs({v.cast,v.tot,v.threat,v.quest}) do assert(not item.frame:IsVisible()) end
    root:Show()
    check(true)
    local function group()
        local a={SetToFinalAlpha=noop,CreateAnimation=noop,Stop=noop,IsPlaying=function() return false end}
        return a
    end
    root.CreateAnimationGroup=group
    s.player.Surface().root.CreateAnimationGroup=group
    n.ActionBarsUI.Surface=function() return nil end
    t.loadModule("Integration/CenterFade.lua",n,e)
    n.CenterFade.Initialize(s.settings)
    n.CenterFade.Preview("all")
    equal(root:GetAlpha(),.25)
    check(true)
    n.CenterFade.Preview(nil)
    equal(root:GetAlpha(),1)
    for _,ui in ipairs(n.UnitFrame.list) do
        local current=ui.Surface()
        local g=current.geometry
        current.root.GetRect=function() return g.left,1080-g.top-g.height,g.width,g.height end
        current.root.GetTop=function() return 1080-g.top end
        current.root.GetLeft=function() return g.left end
        current.root.GetRight=function() return g.left+g.width end
    end
    local block=s.bars.block
    s.bars.frame.GetTop=function() return 1080-block.top end
    s.bars.frame.GetLeft=function() return block.left end
    s.bars.frame.GetRight=function() return block.left+block.width end
    assert(n.EditMode.Open(true),s.faults[1])
    check(true)
    n.EditMode.Close()
    e.NerdWowTargetFrame=root
    e.PlayerFrame,e.TargetFrame=nil,nil
    n.NativeBags={NAMES={},IsBag=function() return false end}
    local hud
    n.Cinematic={CVars=function() return {} end,New=function(api) hud=api; return {} end}
    n.database={BeginCinematicSession=function() return 1 end}
    t.loadModule("Integration/Cinematic.lua",n,e)
    n.CinematicIntegration.New({})
    hud.CaptureHUD()
    hud.HUD(0,false)
    equal(root:GetAlpha(),0)
    check(true)
    hud.HUD(1,true)
    equal(root:GetAlpha(),1)
    check(true)
    s.clean()
end)

t.test("recusas nativas: histórico antigo cheio preserva as duas falhas de janela",function()
    local s=U.native("DRUID",{modules={"NativeUnit"}})
    t.loadModule("Diagnostics/Diagnostics.lua",s.n,s.env)
    local entries={}
    for i=1,50 do
        entries[i]={category="interface",code="native_unit_refused",count=1,message="antigo 0x"..i,context={stage="mute"}}
    end
    entries[1].code="player_frame_failed"
    entries[2].code="target_frame_failed"
    local saved={schemaVersion=1,entries=entries}
    local d=s.n.Diagnostics.Open(saved)
    equal(#entries,50)
    equal(entries[3].message,"antigo 0x3")
    for i=1,2 do
        assert(d.Append({category="interface",code="native_unit_refused",message="recusa",
            context={stage="mute",field="TargetFrame",refusals=3}}))
    end
    equal(#entries,50)
    equal(entries[1].code,"player_frame_failed")
    equal(entries[2].code,"target_frame_failed")
    equal(entries[3].message,"antigo 0x4")
    equal(entries[50].context.refusals,6)
    equal(entries[50].count,1)
    assert(s.n.Diagnostics.Open(saved))
end)

t.test("recusas nativas: grupos estáveis e retenção da falha de janela",function()
    local saved
    for session=1,2 do
        local s=U.native("DRUID",{modules={"NativeUnit","NativeTarget"}})
        t.loadModule("Diagnostics/Diagnostics.lua",s.n,s.env)
        local d,root=s.n.Diagnostics.Open(saved)
        saved=root
        local frame=targetTree(s)("TargetFrame").bar
        frame.GetDebugName=function() return "TargetFrame.Auras 0x"..session end
        frame.UnregisterEvent=function() error("recusado") end
        s.n.DiagnosticAPI={Record=function(category,code,fault,context)
            assert(d.Append({category=category,code=code,message=fault.message,context=context,timestamp=session}))
        end}
        if session==1 then
            assert(d.Append({category="interface",code="target_frame_failed",context={stage="layout"}}))
        else
            assert(d.Append({category="interface",code="outro"}))
        end
        local frames,events={},{}
        s.n.NativeUnit.Collect(frame,frames,nil,"TargetFrame.Auras")
        for i=1,80 do events[i]="EVENT_"..i end
        s.n.NativeUnit.Mute(frames,events,function() return false end)
        equal(#root.entries,session+1)
        local group=root.entries[#root.entries]
        equal(group.code,"native_unit_refused")
        assert(not group.message:find("0x"))
        equal(group.context.refusals,81*session-1)
        frame.SetMouseClickEnabled=function() error("recusado") end
        s.n.NativeUnit.Deafen(frames)
        group=root.entries[#root.entries]
        equal(group.context.refusals,81*session)
        equal(group.count,session)
        equal(root.entries[1].code,"target_frame_failed")
    end
    local d=U.native("DRUID",{modules={"NativeUnit"}})
    t.loadModule("Diagnostics/Diagnostics.lua",d.n,d.env)
    local handle=d.n.Diagnostics.Open(saved)
    for i=1,60 do
        assert(handle.Append({category="interface",code="native_unit_refused",message="quadro "..i,
            context={stage="mute",field="quadro "..i,refusals=1}}))
    end
    equal(#saved.entries,50)
    equal(saved.entries[1].code,"target_frame_failed")
    equal(saved.entries[50].context.field,"quadro 60")
end)

t.test("placas do alvo: ameaça e chefe de missão durante a troca em combate",function()
    local s=targetScene(1920,1080,{extras=true})
    local surface=s.alvo.Surface()
    local v=surface.extras
    local function fire(event,unit)
        assert(v.listener.events[event])
        v.listener.scripts.OnEvent(v.listener,event,unit)
    end
    assert(not v.threat.frame:IsShown() and not v.quest.frame:IsShown())
    assert(not v.threat.frame.mouse and not v.quest.frame.mouse)
    local point=surface.root.points[1]
    s.combat=true
    for status,percent in ipairs({18,62,91,100}) do
        s.threat={status=status-1,percent=percent}
        fire("UNIT_THREAT_SITUATION_UPDATE","player")
        assert(v.threat.frame:IsShown())
        equal(v.threat.text.text,percent.."%")
        for i,tick in ipairs(v.threat.ticks) do
            equal(tick.tint[1]~=0x68/255,i<=status)
        end
    end
    s.target.quest=true
    fire("QUEST_LOG_UPDATE")
    assert(v.quest.frame:IsShown() and not surface.view.quest:IsShown())
    s.threat.percent=secret()
    fire("UNIT_THREAT_LIST_UPDATE","target")
    equal(v.threat.text.text,"—")
    s.threat.status=secret()
    s.threat.percent=91
    fire("UNIT_THREAT_SITUATION_UPDATE","target")
    equal(v.threat.text.text,"—")
    s.threat=nil
    fire("PLAYER_TARGET_CHANGED")
    assert(not v.threat.frame:IsShown() and v.quest.frame:IsShown())
    s.target.quest=false
    fire("UNIT_CLASSIFICATION_CHANGED","target")
    assert(not v.quest.frame:IsShown())
    s.threat={status=0,percent=0}
    fire("PLAYER_TARGET_CHANGED")
    equal(v.threat.text.text,"0%")
    s.there=false
    fire("PLAYER_TARGET_CHANGED")
    assert(not v.threat.frame:IsShown() and not v.quest.frame:IsShown())
    s.there=true
    s.target.quest=true
    fire("PLAYER_TARGET_CHANGED")
    assert(v.threat.frame:IsShown() and v.quest.frame:IsShown())
    s.vehicle=true
    fire("UNIT_ENTERED_VEHICLE","player")
    fire("QUEST_LOG_UPDATE")
    assert(not v.threat.frame:IsShown() and not v.quest.frame:IsShown())
    s.vehicle=false
    fire("UNIT_EXITED_VEHICLE","player")
    assert(v.threat.frame:IsShown() and v.quest.frame:IsShown())
    equal(surface.root.points[1],point)
    s.clean()
    local shell=targetScene(1920,1080)
    shell.target.quest=true
    shell.aim("PLAYER_TARGET_CHANGED")
    assert(shell.alvo.Surface().view.quest:IsShown() and not shell.alvo.Surface().extras)
end)

t.test("placas do alvo: opção antiga, casca, combate e recarga",function()
    local s=targetScene(1920,1080)
    assert(not s.full and not s.alvo.Surface().extras)
    assert(s.settings.Set("targetExtras",true))
    assert(s.alvo.ReloadNeeded() and s.prompts==1 and not s.full)
    assert(s.settings.Set("targetExtras",false))
    assert(not s.alvo.ReloadNeeded() and s.prompts==1)
    s.aim("PLAYER_REGEN_DISABLED"); s.combat=true
    assert(s.settings.Set("targetExtras",true))
    assert(s.alvo.Surface().pending and not s.full and s.prompts==1)
    s.combat=false; s.aim("PLAYER_REGEN_ENABLED")
    assert(s.alvo.ReloadNeeded() and s.prompts==2)
    local fresh=targetScene(1920,1080,{extras=true})
    fresh.clean()
    assert(fresh.full and fresh.alvo.Surface().extras.active)
    assert(fresh.settings.Set("targetExtras",false))
    assert(fresh.alvo.ReloadNeeded() and fresh.prompts==1 and fresh.alvo.Surface().extras.active)
end)

t.test("placas do alvo: duração, segredos, fins comprovados, troca de alvo e alvo secundário",function()
    local s=targetScene(1920,1080,{extras=true})
    s.clean()
    local v=s.alvo.Surface().extras
    local p,q=v.cast,v.tot
    local function fire(event,...) v.listener.scripts.OnEvent(v.listener,event,...) end
    assert(not p.frame:IsShown() and not q.frame:IsShown())
    local token=secret()
    s.cast={name="Evocação dos Guardiões do Observatório Crepuscular",duration=token,id=1,shield=false}
    fire("UNIT_SPELLCAST_START","target")
    assert(p.frame:IsShown() and p.bar:IsShown() and p.bar.duration==token)
    equal(p.bar.direction,1); equal(p.note.text,"Conjurando")
    s.cast.channel=true; s.cast.shield=token
    s.combat=true
    fire("UNIT_SPELLCAST_CHANNEL_START","target")
    equal(p.bar.direction,2); assert(p.shieldSign.alphaInput==token)
    s.refuseDuration=true
    fire("UNIT_SPELLCAST_CHANNEL_UPDATE","target")
    fire("UNIT_SPELLCAST_CHANNEL_UPDATE","target")
    assert(p.frame:IsShown() and not p.bar:IsShown() and #s.faults==1)
    fire("UNIT_SPELLCAST_CHANNEL_STOP","target",token,token,token,1)
    assert(not p.frame:IsShown())
    s.refuseDuration=false
    s.cast={name=token,icon=token,duration={},id=2}
    fire("UNIT_SPELLCAST_START","target")
    assert(rawequal(p.name.text,token),"nome protegido")
    assert(rawequal(p.icon.secretTexture,token),"ícone protegido")
    equal(p.sign.text,"?")
    fire("UNIT_SPELLCAST_INTERRUPTED","target",token,token,token,2)
    equal(p.note.text,"Interrompida")
    s.cast=nil
    fire("PLAYER_TARGET_CHANGED")
    assert(s.castTimer.cancelled and not p.frame:IsShown())
    s.cast={name="Teste",duration={},id=3,shield=true}
    fire("UNIT_SPELLCAST_START","target")
    assert(p.shieldNote.alpha==1)
    fire("UNIT_SPELLCAST_STOP","target",token,token,3)
    assert(not p.frame:IsShown())
    fire("UNIT_SPELLCAST_SUCCEEDED","target",token,token,3)
    equal(p.note.text,"Concluída")
    s.castTimer.fn()
    assert(not p.frame:IsShown())
    s.tot={name=token,life=token,you=token}
    fire("UNIT_TARGET","target")
    assert(q.frame:IsShown() and q.name.text==token and q.bar.value==token and q.you.alphaInput==token)
    s.tot.dead=true
    fire("UNIT_HEALTH","targettarget")
    assert(q.icon.desaturated and q.note.text=="Morto")
    s.tot=nil
    fire("UNIT_TARGET","target")
    assert(not q.frame:IsShown())
end)

t.test("placas do alvo: quadro nativo inteiro oculto e recusa de pai preserva o original",function()
    local s=U.native("DRUID",{modules={"NativeUnit","NativeTarget"}})
    local target=targetTree(s)("TargetFrame")
    local N=s.n.NativeTarget
    local move=target.SetParent
    function target:SetParent() error("pai recusado") end
    assert(not pcall(N.Disable,true) and not N.Active() and target:IsVisible())
    target.SetParent=move
    s.combat=true; N.Disable(true); assert(not N.Active() and target:IsVisible())
    s.combat=false; N.Disable(true)
    assert(N.Full() and not target:IsVisible() and not target.mouse)
    assert(not target.spellbar:IsVisible() and not target.spellbar:IsEventRegistered("PLAYER_TARGET_CHANGED"))
    assert(not target.totFrame:IsVisible() and not target.bar:IsEventRegistered("UNIT_HEALTH"))
    local issues={}
    N.Audit(noop,issues,{})
    equal(#issues,0)
end)

t.test("placas do alvo: amostras com uma a três linhas mantêm a reserva e a entrada",function()
    for _,width in ipairs({1280,1920,3440}) do
        local s=targetScene(width,width==1280 and 720 or width==1920 and 1080 or 1440)
        local ui=s.alvo
        for rows=1,3 do
            assert(s.settings.Set("actionRows",tostring(rows)))
            for _,size in ipairs({85,100,130}) do
                s.settings.Set("textSize",size)
                local root=ui.Surface().root
                local width,height=root.width,root.height
                local before=root.points[1]
                local sample={cast="cast",tot="normal",threat=2,percent=91,quest=true}
                assert(ui.TestExtras(sample))
                local v=ui.Surface().extras
                local reserve=v.bounds
                assert(v.threat.frame:IsShown() and v.quest.frame:IsShown())
                assert(v.threat.text:GetUnboundedStringWidth()<=v.threat.text:GetWidth()+.5)
                assert(v.quest.text:GetUnboundedStringWidth()<=v.quest.text:GetWidth()+.5, v.quest.text:GetUnboundedStringWidth().." / "..v.quest.text:GetWidth())
                assert(v.threat.frame.points[1][5]+v.threat.frame.height<v.tot.frame.points[1][5])
                assert(reserve.left+reserve.width<=s.r.env.UIParent:GetWidth()+.01)
                assert(reserve.top>=0)
                for _,state in ipairs({"cast","channel","shield","unknown","interrupted","done"}) do
                    sample.cast=state
                    assert(ui.TestExtras(sample))
                    assert(v.cast.frame:IsShown() and v.tot.frame:IsShown())
                    assert(not v.cast.frame.mouse and not v.tot.frame.mouse)
                    equal(v.bounds.top,reserve.top); equal(v.bounds.width,reserve.width)
                    equal(root.width,width); equal(root.height,height); equal(root.points[1],before)
                end
                ui.TestExtras({})
                assert(not v.cast.frame:IsShown() and not v.tot.frame:IsShown() and not v.active)
                assert(not v.threat.frame:IsShown() and not v.quest.frame:IsShown())
            end
        end
        s.clean()
    end
end)
