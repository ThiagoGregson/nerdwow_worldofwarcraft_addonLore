local _,addon=...
-- Capítulo Cantos (Dev/Cantos.md): quais botões ficam em cada canto e em que ordem. Cada canto tem cinco posições;
-- cada posição escolhe um botão pronto ou "Vazio". Um botão escolhido duas vezes fica só na primeira posição.
-- Os campos das posições são de interface e moram nos perfis; ligar os cantos, não.
local Corners=addon.Corners
addon.CornerOptions={Register=function(r)
    r.RegisterChapter({id="corners",order=7.5,title="Cantos",description="Os botões dos cantos inferiores e o menu do jogo."})
    addon.Settings.Register("cornersEnabled",{type="boolean",default=true})
    r.RegisterOption("corners",{id="cornersEnabled",field="cornersEnabled",kind="switch",title="Cantos do NerdWow",order=1,
        group="Cantos",protected=true,description="Mostra os dois cantos. Fora de combate, a mudança vale na hora; em combate, ao sair dele."})
    r.RegisterAction("inventory.qlog",function(services) return services.Inventory("qlog") end)
    r.RegisterAction("inventory.mounts",function(services) return services.Inventory("mounts") end)
    r.RegisterAction("inventory.economy",function(services) return services.Inventory("economy") end)
    r.RegisterOption("corners",{id="qlogOpen",kind="action",action="inventory.qlog",order=1.7,group="Cantos",
        title="Missões",button="Abrir",icon="icon_i_ck_scroll",protected=true})
    r.RegisterOption("corners",{id="mountsOpen",kind="action",action="inventory.mounts",order=1.6,group="Cantos",
        title="Coleções",button="Abrir",icon="icon_i_ck_horse",protected=true})
    r.RegisterOption("corners",{id="economyOpen",kind="action",action="inventory.economy",order=1.5,group="Cantos",
        title="Personagens e economia",button="Abrir",icon="icon_i_ck_cash",protected=true})
    local order=1
    for _,side in ipairs({"left","right"}) do
        local group=side=="left" and "Canto esquerdo" or "Canto direito"
        for slot=1,Corners.SLOTS do
            local field=Corners.Field(side,slot)
            addon.Settings.Register(field,{type="string",default=Corners.Default(side,slot),values=Corners.Choices(),profile=true})
            order=order+1
            r.RegisterOption("corners",{id=field,field=field,kind="select",title=slot.."º botão",order=order,group=group,protected=true,
                description=slot==1 and (side=="left" and "A partir do canto da tela, da esquerda para a direita."
                    or "A partir do canto da tela, da direita para a esquerda.") or nil})
        end
    end
    local waiting={}
    for _,id in ipairs(Corners.Waiting()) do waiting[#waiting+1]=Corners.Button(id).title end
    r.RegisterOption("corners",{id="cornersWaiting",order=20,group="Aguardando a peça",kind="info",title="Ainda sem botão",fullWidth=true,
        value=table.concat(waiting,", "),description="Entram nos cantos quando a peça que eles abrem chegar ao NerdWow."})
    r.RegisterOption("corners",{id="cornersBlizzard",order=21,group="Interface da Blizzard",kind="info",title="Micro menu e bolsas da Blizzard",
        fullWidth=true,value="Visíveis",description="O Modo de Edição do jogo não tem opção para escondê-los, e escondê-los por addon contamina "
            .."(taint) o Modo de Edição. Para liberar o canto, mova-os ou reduza-os no Modo de Edição da Blizzard (Esc, depois Modo de Edição)."})
end}
