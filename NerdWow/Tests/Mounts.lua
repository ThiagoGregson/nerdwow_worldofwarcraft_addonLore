local t=...
local equal=t.equal
local function scene(w,h)
    local s=t.configuration.accountFixtureScene(w,h)
    s.r.env.coroutine=coroutine; s.r.env.next=next; s.r.env.bit=bit
    for _,path in ipairs({"Inventory/Mounts","Integration/JournalLoot","Integration/Mounts","Integration/Achievements","Integration/Collections"}) do
        t.loadModule(path..".lua",s.n,s.r.env)
    end
    return s,s.n.Mounts,s.n.MountAPI
end

t.configuration.mountScene=function(w,h)
    local s,_,A=scene(w,h)
    local U=s.n.CollectionsUI
    U.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    U.UseFixture(A.Fixture())
    return s,U
end

t.test("montarias: diário, fonte, filtros, sugestões e chances conhecidas",function()
    local s,M,A=scene(1280,720)
    local f=A.Fixture()
    local a,b,c=unpack(f.rows)
    equal(a.spell,40192); equal(a.drop.boss,733); equal(b.drop.boss,1894)
    equal(c.sourceType,3); equal(c.sourceText,"Vendedor"); assert(c.owned and c.usable and not c.drop)
    for _,case in ipairs({{"@Aurora",a,true},{"@Bruma",a,false},{"fonte:chefe",a,true},{"exp:tbc",b,true},
        {"exp:tbc",c,false},{"fonte:vendedor",c,true},{"-grifo",c,false},{"cinzas -branco",a,true},{"chance<2",b,false}}) do
        local fn=M.Filter(case[1],f.chars,f.now)
        equal(not not fn(case[2]),case[3])
    end
    for k,source in pairs({[1]="saque",[2]="missão",[3]="vendedor",[4]="criação",[6]="conquista"}) do
        local j={GetMountInfoByID=function() return "Teste",13819,1,false,false,k,false,true,1,false,false end,
            GetMountInfoExtraByID=function() return nil,nil,"Fonte" end}
        local sample=M.Read(j,1234)
        equal(sample.faction,"Alliance"); equal(sample.class,"PALADIN")
        assert(M.Filter("fonte:"..source,{},0)(sample))
        assert(not M.Filter("fonte:chefe",{},0)(sample))
    end
    equal(a.drop.chance,nil); a.drop.chance=1.5
    assert(not M.Chance(a.drop)); equal(M.Rate(a.drop),"Chance não informada pelo jogo")
    a.drop.reference="Teste"
    equal(M.Rate(a.drop),"Chance: 1.5% · fonte: Teste")
    assert(M.Filter("chance<2",{},0)(a)); assert(not M.Filter("chance<1",{},0)(a))
    equal(M.Suggest("@au",f.chars)[1],"@Aurora")
end)

t.test("montarias: trava da conta, expiração e somente mortes vistas durante rastreio",function()
    local s,M,A=scene(1280,720)
    local env=s.r.env
    env.GetNumSavedInstances=function() return 1 end
    env.GetSavedInstanceInfo=function() return "Raide",1,60,4,true,false,nil,true,nil,nil,4,1,nil,550 end
    env.GetSavedInstanceEncounterInfo=function(_,i) return "Chefe",733+i,i==4 end
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("a",{name="Luz"},100)
    local c={mounts=db.Mounts("a")}
    local a=A.Fixture().rows[1]
    M.drops[183]={a.drop}
    equal(M.Status(a,c,100),"Sem leitura")
    M.Track(c.mounts,183)
    c.mounts.locks=A.Snapshot(100)
    equal(M.Status(a,c,110),"Derrotado"); equal(M.Status(a,c,160),"Livre")
    local track=c.mounts.tracks[183]
    equal(track.attempts,0)
    M.Kill(c.mounts,733,2,160,200); equal(track.attempts,0)
    M.Kill(c.mounts,733,4,160,200); M.Kill(c.mounts,733,4,161,200)
    equal(track.attempts,1); equal(M.Status(a,c,199),"Derrotado")
    M.Track(c.mounts,183); M.Kill(c.mounts,733,4,201,250); equal(track.attempts,1)
    equal(db.Mounts("b"),nil)
end)

t.test("montarias: janela virtualizada, busca, seleção e geometria",function()
    for _,size in ipairs({{1280,720},{2560,1440}}) do
        local s,M,A=scene(unpack(size))
        local U=s.n.CollectionsUI
        U.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
        s.settings.Set("textSize",130)
        local f=A.Fixture()
        U.UseFixture(f)
        assert(U.Toggle(true))
        local v=U.Surface()
        equal(#v.rows,3); assert(v.geometry.capacity>=6)
        U.Query("fonte:chefe"); equal(#U.Surface().rows,2)
        U.Key(v.root,"DOWN"); equal(U.Surface().selected,2)
        U.Key(v.root,"ESCAPE"); assert(not v.root:IsShown())
    end
end)

t.test("coleções: composição da Identidade e regiões visíveis nas três abas",function()
    local s,U=t.configuration.mountScene(2560,1440)
    local fixture=s.n.SelfTestFixtures.AccountCollections()
    U.UseFixture(fixture)
    assert(U.Toggle(true))
    local function check(tab,expected,count)
        local surface=U.Surface()
        equal(surface.tab,tab); equal(#surface.rows,count); equal(surface.rows[surface.selected].name,expected)
        equal(#surface.regions,6)
        for _,region in ipairs(surface.regions) do assert(region.visible,region.name) end
    end
    check(1,"Cabeça de Mimiron",#fixture.rows)
    U.Query("fonte:chefe"); equal(U.Surface().rows[1].name,"Cabeça de Mimiron")
    U.SetTab(2); check(2,"Glaive de Guerra de Azzinoth",#fixture.tmog)
    U.SetTab(3); check(3,"Uma horda de cascos",#fixture.ach)
end)

t.test("montarias: busca fatiada cancela consulta anterior e limita controles",function()
    local s,M,A=scene(1280,720)
    local U,env=s.n.CollectionsUI,s.r.env
    local queue,clock={},0
    env.debugprofilestop=function() clock=clock+.2; return clock end
    env.C_Timer={After=function(_,fn) queue[#queue+1]=fn end}
    local f=A.Fixture()
    for i=4,3000 do f.rows[i]=f.rows[3] end
    U.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    U.UseFixture(f); U.Toggle(true)
    assert(#queue>0)
    U.Query("fonte:vendedor")
    while #queue>0 do table.remove(queue,1)() end
    local v=U.Surface()
    equal(#v.rows,2998)
    -- Duas ações por linha (selecionar e rastrear), mais os controles de detalhe e cabeçalho.
    assert(#v.controls<=2*math.max(14,v.geometry.capacity+4)+24)
    U.Key(v.root,"END"); equal(U.Surface().selected,2998)
end)

t.test("montarias: eventos do cliente, leitura inicial e reinícios distintos",function()
    local s,M,A=scene(1280,720)
    local env=s.r.env
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("eu",{name="Luz"},100)
    local callback,asked
    env.C_MountJournal={}
    env.CreateFrame=function() return {RegisterEvent=function() end,SetScript=function(_,_,fn) callback=fn end} end
    env.RequestRaidInfo=function() asked=true end
    env.GetNumSavedInstances=function() return 0 end
    env.GetServerTime=function() return 100 end
    env.GetQuestResetTime=function() return 10 end
    env.C_DateAndTime={GetSecondsUntilWeeklyReset=function() return 50 end}
    env.issecretvalue=function() return false end
    local diff=2
    env.GetInstanceInfo=function() return nil,nil,diff end
    s.n.AccountInventoryAPI.Me=function() return {guid="eu"} end
    A.Initialize(db)
    callback(nil,"PLAYER_ENTERING_WORLD"); assert(asked)
    callback(nil,"UPDATE_INSTANCE_INFO")
    local d=db.Mounts("eu")
    local f=A.Fixture(); M.drops={[183]={f.rows[1].drop},[213]={f.rows[2].drop}}
    equal(#d.locks,0)
    M.Track(d,213); M.Track(d,183)
    callback(nil,"ENCOUNTER_END",1894,"",2,5,0); equal(d.tracks[213].attempts,0)
    callback(nil,"BOSS_KILL",1894)
    callback(nil,"ENCOUNTER_END",1894,"",2,5,1)
    equal(d.kills["213:1894:2"],110); equal(d.tracks[213].attempts,1)
    diff=4
    callback(nil,"BOSS_KILL",733)
    equal(d.kills["183:733:4"],150); equal(d.tracks[183].attempts,1)
end)

t.test("montarias: diário ao vivo simulado, seleção do rastreio e chips",function()
    local s,M,A=scene(1280,720)
    local U,env=s.n.CollectionsUI,s.r.env
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("eu",{name="Luz"},100)
    db.Mounts("eu").locks={}
    local ids={183,213}
    env.GetServerTime=function() return 100 end
    env.C_Timer={After=function(_,fn) fn() end}
    env.C_MountJournal={GetMountIDs=function() return ids end,
        GetMountInfoByID=function(id) return "Ave "..id,id==183 and 40192 or 46628,123,false,false,1,false,false,nil,false,false end,
        GetMountInfoExtraByID=function() return nil,nil,"Fonte" end}
    A.Initialize(db)
    U.Initialize(s.settings,{Pieces=function() return s.profiles.Pieces() end})
    assert(U.Toggle(true))
    equal(#U.Surface().rows,2)
    for _,b in ipairs(U.Surface().controls) do
        if b.description:find("Luz",1,true) then b.action(); break end
    end
    assert(db.Mounts("eu").tracks[183].active)
    for _,b in ipairs(U.Surface().controls) do
        if b.description:find("Rastreadas",1,true) then b.action(); break end
    end
    equal(#U.Surface().rows,1)
end)

t.test("transmog: mapa por versão, leitura fatiada, pausa, montaria e duas dificuldades",function()
    local s,M=scene(1280,720)
    local J,e=s.n.JournalLoot,s.r.env
    local db=s.n.AccountInventory.Open({})
    local queue,clock,build,diff,combat={},0,"1",1,true
    e.GetBuildInfo=function() return "12.1.7",build end
    e.InCombatLockdown=function() return combat end
    e.EncounterJournal={IsShown=function() return false end}
    local openings,backoff=0,false
    e.GetFramerate=function() return 60 end
    e.debugprofilestop=function() clock=clock+.01; return clock end
    e.C_Timer={After=function(delay,fn)
        if openings>0 and delay>=1 then backoff=true end
        queue[#queue+1]=fn
    end}
    e.EJ_GetNumTiers=function() return 1 end
    e.EJ_GetCurrentTier=e.EJ_GetNumTiers
    e.EJ_SelectTier=function() end
    e.EJ_GetInstanceByIndex=function(i,raid) if i==1 and raid then return 44,"Raide" end end
    e.EJ_SelectInstance=function() openings=openings+1; clock=clock+5 end
    e.EJ_GetEncounterInfoByIndex=function(i) if i==1 then return "Chefe",nil,33,nil,nil,44,55,66 end end
    e.EJ_GetDifficulty=function() return diff end
    e.EJ_SetDifficulty=function(d) diff=d end
    e.EJ_IsValidInstanceDifficulty=function(d) return d==14 or d==15 end
    e.EJ_GetLootFilter=function() return 1,2 end
    e.EJ_SetLootFilter=function() end
    local notices=0
    s.n.NotificationsUI={Notify=function(o) assert(o.title:find("1 montarias e 1 aparências")); notices=notices+1 end}
    e.EJ_GetEncounterInfo=function() return "Chefe" end
    e.EJ_GetInstanceInfo=function() return "Raide" end
    e.C_TransmogCollection={GetItemInfo=function(link) if link=="item:2" then return 77,88 end end,
        GetAppearanceSourceInfo=function(id) assert(id==88); return {itemLink="item:2"} end}
    e.EJ_GetNumLoot=function() return 20 end
    e.EJ_GetNumEncountersForLootByIndex=function() return 1 end
    e.C_EncounterJournal={GetSlotFilter=function() return 0 end,ResetSlotFilter=function() end,
        SetSlotFilter=function() end,GetLootInfoByIndex=function(i)
            return {itemID=i,link="item:"..i,encounterID=33}
        end}
    e.C_Item={GetItemInfoInstant=function() return 2,nil,nil,nil,nil,4 end}
    e.C_MountJournal={GetMountFromItem=function(id) if id==1 then return 999 end end}
    J.Start(db)
    table.remove(queue,1)()
    equal(clock,0); combat=false
    e.EncounterJournal.IsShown=function() return true end
    table.remove(queue,1)(); equal(clock,0)
    e.EncounterJournal.IsShown=function() return false end
    local frames=0
    while #queue>0 do
        frames=frames+1; assert(frames<100)
        local before,prior=clock,openings
        table.remove(queue,1)()
        assert(clock-before-(openings-prior)*5<1,"fatia excedeu 1 ms além da seleção indivisível")
        equal(diff,1)
    end
    assert(frames>2)
    assert(openings==1 and backoff and clock<11.16,"retomar sem reabrir ou aumentar o custo da leitura lenta")
    local cache=db.Root().journalLoot
    local keys,items=J.List()
    local routes=items[keys[1]]
    equal(#M.drops[999],2); equal(#routes,2)
    equal(routes[1].encounter,33); equal(M.drops[999][1].boss,55)
    assert(cache.items[1] and cache.items[2] and not cache.items[3])
    for id,value in pairs(cache.items) do
        equal(type(id),"number"); assert(not value:find(":",1,true))
    end
    local bytes=cache.bytes
    J.Put(cache,1,33,44,1999,2^12+2^13); equal(cache.bytes,bytes)
    equal(J.Status().done,true); equal(notices,1)
    J.Start(db); equal(#queue,0)
    local m={id="t:2",routes=routes,drop=routes[1]}
    local c={mounts={locks={{map=66,difficulty=14,dead={[55]=true},reset=300,count=1}}}}
    local state,_,route=M.Status(m,c,100)
    equal(state,"Livre"); equal(route.difficulty,15)
    s.n.AccountInventoryAPI.Info=function() return {name="Manto",appearance="tenho",classID=4} end
    e.ITEM_CLASSES_ALLOWED="Classes: %s"
    e.LOCALIZED_CLASS_NAMES_MALE={HUNTER="Caçador",DEMONHUNTER="Caçador de Demônios"}
    e.C_TooltipInfo={GetHyperlink=function() return {lines={{leftText="Classes: Caçador de Demônios"}}} end}
    local row=J.Read(keys[1],routes,{})
    assert(row.classes.DEMONHUNTER and not row.classes.HUNTER)
    equal(row.kind,"armadura"); assert(row.owned)
    assert(M.Filter("tipo:armadura fonte:chefe",{},0)(row))
    local opened
    e.EncounterJournal_LoadUI=function() return true end
    e.EncounterJournal_OpenJournal=function(_,instance,encounter) opened=instance+encounter end
    J.Open(m); equal(opened,77)
    e.EJ_GetInstanceByIndex=function(i,raid)
        if raid and i<=2 then return 43+i,"Teste" end
    end
    cache.done=nil; cache.cursor=1
    local selected=0
    e.EJ_SelectInstance=function(id) equal(id,45); selected=selected+1 end
    e.C_EncounterJournal.GetLootInfoByIndex=function() return nil end
    t.loadModule("Integration/JournalLoot.lua",s.n,e)
    J=s.n.JournalLoot
    J.Start(db)
    while #queue>0 do table.remove(queue,1)(); assert(selected<100) end
    assert(selected>0); equal(J.Status().failed,1); equal(notices,2)
    assert(s.n.CollectionsUI.ProgressText(J.progress):find("sem resposta"))
    equal(#M.drops[999],2)
    build="2"; J.Start(db); equal(#queue,1)
end)

t.test("transmog: fragmentos, classes, filtros, conta, rastreio e aba",function()
    local s,M,A=scene(1280,720)
    local J=s.n.JournalLoot
    local db=s.n.AccountInventory.Open({})
    db.SetCharacter("eu",{name="Luz"},100)
    db.SetTab("eu","bags",1,{{item="45038",count=7}},100)
    db.SetTab("warband","warband",1,{{item="45038",count=2}},100)
    s.r.env.EJ_GetNumTiers=function() return 1 end
    s.r.env.C_EncounterJournal={}
    s.r.env.GetBuildInfo=function() return "", "1" end
    db.Root().journalLoot={build="1",mounts={},keys={},items={}}
    J.Start(db)
    local counts=J.Fragments()
    equal(counts[45038],9)
    equal(J.quests[49623].need,50)
    s.n.AccountInventoryAPI.Info=function() return {appearance="faltando",classID=2,name="Val'anyr"} end
    local m=J.Read("46017",nil,counts)
    assert(m.sourceText:find("9/30",1,true))
    local c={name="Luz",class="DRUID",mounts={}}
    assert(M.Filter("@luz tipo:arma fonte:missão exp:wotlk -manto",{c},0)(m))
    c.class="WARRIOR"; assert(not M.Filter("@luz",{c},0)(m))
    assert(not M.Filter("tipo:armadura",{},0)(m))
    M.Track(c.mounts,m.id); assert(c.mounts.tracks["t:46017"].active)
    local U=s.n.CollectionsUI
    U.Initialize(s.settings,{Pieces=function() return {} end})
    U.UseFixture(A.Fixture()); U.Toggle(true); U.SetTab(2)
    equal(U.Surface().tab,2); equal(#U.Surface().rows,1)
    U.SetTab(1); equal(#U.Surface().rows,3)
end)

t.test("diário compacto: limite com 53000 rotas, migração e progresso",function()
    local s=scene(1280,720)
    local J=s.n.JournalLoot
    local db={bytes=0,items={},bosses={},format=2,build="71423",cursor=200,failed=0,done=true}
    for n=1,53000 do
        local id=120000+n%16579
        J.Put(db,id,1000+n%2000,1000+n%200,n*2,2^(n%17))
    end
    local bytes=0
    for id,v in pairs(db.items) do bytes=bytes+#('['..id..'] = "'..v..'",\r\n') end
    equal(bytes,db.bytes)
    for i=1,2000 do db.bosses[1000+i]=string.rep("A",10); db.bytes=db.bytes+24 end
    local total=J.Size(db)
    equal(total,937992)
    assert(total<1000000,total)
    local root={journalLoot={incomplete=true},chars={mine=true}}
    local message
    s.n.DiagnosticAPI.Record=function(_,_,v) message=v.message end
    J.Migrate(root,17481391)
    assert(root.chars.mine and not root.journalLoot and message:find("17481391"))
    local label=s.n.CollectionsUI.ProgressText({name="Teste",number=35,total=120,percent=29,eta=20})
    assert(label:find("35 de 120") and label:find("29%%") and label:find("20 s"))
end)
