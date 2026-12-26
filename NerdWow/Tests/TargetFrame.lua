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
        local texture=f.CreateTexture
        function f:CreateTexture(...)
            local o=texture(self,...)
            function o:SetSpriteSheetCell(cell,rows,columns) self.cell,self.sheet=cell,rows.."x"..columns end
            function o:SetAtlas(atlas) self.atlas=atlas end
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
    e.UnitCreatureType=function() return T.kind end
    e.UnitClassification=function() return T.class end
    e.UnitIsCorpse=function() return T.corpse==true end
    e.UnitIsWildBattlePet=function() return false end
    e.UnitIsBattlePetCompanion=function() return false end
    e.UnitIsQuestBoss=function() return T.quest==true end
    e.UnitIsDeadOrGhost=function(unit) if unit=="target" then return T.dead==true end; return s.dead==true end
    e.GetRaidTargetIndex=function() return T.mark end
    s.nativeTarget=true
    n.NativeTarget={Active=function() return not s.nativeTarget end,Resume=noop,
        Disable=function() assert(not s.combat); s.nativeTarget=false end,
        Restore=function() assert(not s.combat); s.nativeTarget=true end}
    t.loadModule("Integration/TargetView.lua",n,e)
    t.loadModule("Integration/TargetFrame.lua",n,e)
    s.alvo=n.TargetFrameUI
    s.alvo.Initialize(s.settings)
    local listener=s.listener
    s.ear=listener
    function s.aim(name,...) listener.scripts.OnEvent(listener,name,...) end
    s.aim("PLAYER_ENTERING_WORLD")
    return s
end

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

t.test("janela do alvo: opção em combate espera, devolve o nativo e volta",function()
    local s=targetScene(1920,1080)
    local ui=s.alvo
    local root=ui.Surface().root
    s.combat=true; s.settings.Set("targetFrameEnabled",false)
    assert(ui.Surface().pending and not s.nativeTarget and root.shown and not ui.Off())
    s.combat=false; s.aim("PLAYER_REGEN_ENABLED")
    assert(s.nativeTarget and not ui.Surface() and not root.shown and root.driver==nil and ui.Off() and not next(s.ear.events))
    -- A do jogador não muda, e o contorno volta a ser o dela.
    assert(s.player.Surface() and not s.native and not s.bars.union.target.c[4].shown and not s.bars.union.edge.k2.shown)
    s.settings.Set("playerFrameEnabled",false); assert(s.bars.edge.c[1].shown and not s.bars.union.edge.c[1].shown)
    s.settings.Set("targetFrameEnabled",true); s.clean()
    assert(ui.Surface() and not s.nativeTarget and root.shown and s.bars.union.target.c[4].shown and not s.bars.union.player.c[1].shown)
    -- Falha no desenho devolve o quadro do jogo sem levar a do jogador junto.
    s.settings.Set("playerFrameEnabled",true)
    s.n.TargetView.Layout=function() error("desenho inválido") end
    ui.Layout()
    assert(s.nativeTarget and not ui.Surface() and s.player.Surface()); assert(s.faults[1]:find("target_frame_failed/layout"))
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
        assert(threat:IsVisible()); equal(threat.parent,target); equal(threat.points[1][2],target.TargetFrameContent)
        -- Em combate nada volta. Foco e chefes nunca mudam.
        s.combat=true; N.Restore(); assert(N.Active()); s.combat=false
        for _,other in ipairs({focus,boss}) do
            assert(other.bar:IsVisible() and other.mouse and other:IsEventRegistered("UNIT_HEALTH") and other.bar:IsEventRegistered("UNIT_HEALTH"))
        end
        N.Restore(); assert(not N.Active())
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
        for _=1,2 do s.n.NativeTarget.Disable(); s.n.NativeTarget.Restore() end
        equal(s.scripts,0)
    end
end)
