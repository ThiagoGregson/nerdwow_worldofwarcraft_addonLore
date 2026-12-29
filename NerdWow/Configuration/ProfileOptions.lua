local _,addon=...
-- Capítulo Perfis do livro. Os dados vêm do gerenciador de perfis pela composição (ReadInfo/WriteInfo
-- com chaves "profiles.*" e as ações registradas aqui); este provedor só declara o capítulo.
addon.ProfileOptions={Register=function(r)
    for _,id in ipairs({"create","copy","restore","delete","export","import"}) do
        r.RegisterAction("profiles."..id,function(services) return services.Profile(id) end)
    end
    r.RegisterChapter({id="profiles",order=13,part="Conta",title="Perfis",description="Perfis prontos e o código para levar o seu layout."})
    local order=0
    local function option(spec) order=order+1; spec.order=order; r.RegisterOption("profiles",spec) end
    option({id="auto",group="Especialização",kind="switch",title="Trocar com a especialização",
        valueKey="profiles.auto",writeKey="profiles.auto",availableKey="profiles.bound",protected=true,
        description="Cada especialização pode usar um perfil. Em combate, a troca espera o fim da luta."})
    option({id="specialization",group="Especialização",kind="select",title="Especialização",
        expandKey="profiles.specs",valueKey="profiles.link",writeKey="profiles.link",choicesKey="profiles.links",
        availableKey="profiles.auto",protected=true,description="Sem associação, mantém o perfil em uso."})
    option({id="notice",group="Especialização",kind="switch",title="Avisar ao trocar de perfil",
        valueKey="profiles.notice",writeKey="profiles.notice",availableKey="profiles.auto",protected=true})
    option({id="active",group="Perfil em uso",kind="select",title="Perfil em uso",valueKey="profiles.active",choicesKey="profiles.list",
        writeKey="profiles.use",availableKey="profiles.manual",protected=true,
        description="Para escolher manualmente, desligue Trocar com a especialização."})
    option({id="owner",group="Perfil em uso",kind="select",title="Este personagem usa",valueKey="profiles.owner",choicesKey="profiles.owners",
        writeKey="profiles.owner",availableKey="profiles.manual",protected=true,description="Um perfil próprio, com o nome do personagem, ou o Padrão compartilhado da conta."})
    option({id="name",group="Perfil em uso",kind="text",title="Nome do perfil",valueKey="profiles.name",writeKey="profiles.rename",commit=true,
        availableKey="profiles.renamable",description="Escreva o nome novo e tecle Enter. O Padrão não muda de nome."})
    option({id="create",group="Perfil em uso",kind="action",action="profiles.create",availableKey="profiles.manual",protected=true,title="Novo perfil",button="Criar",
        description="Começa do jeito que o NerdWow vem."})
    option({id="copy",group="Perfil em uso",kind="action",action="profiles.copy",availableKey="profiles.manual",protected=true,title="Copiar perfil",button="Copiar",
        description="Duplica o perfil em uso para experimentar sem perder o original."})
    option({id="restore",group="Perfil em uso",kind="action",action="profiles.restore",title="Restaurar perfil",button="Restaurar",
        confirm="profileRestore",description="Volta o perfil em uso aos padrões, posições das peças incluídas."})
    option({id="delete",group="Perfil em uso",kind="action",action="profiles.delete",title="Apagar perfil",button="Apagar",
        confirm="profileDelete",protected=true,availableKey="profiles.deletable",description="Quem usava este perfil volta ao Padrão. O Padrão não pode ser apagado."})
    -- Perfis prontos do mockup: só as chaves que já existem; sem nenhuma, o cartão fica em breve.
    for _,preset in ipairs(addon.Profiles.PRESETS) do
        local known=preset.id=="default"
        for key in pairs(preset.values) do if addon.Settings.Describe(key) then known=true end end
        r.RegisterAction("profiles.preset."..preset.id,function(services) return services.Profile("preset",preset.id) end)
        option({id="preset_"..preset.id,group="Perfis prontos",kind="action",style="card",action="profiles.preset."..preset.id,
            title=preset.title,description=preset.description,soon=not known or nil,
            stamp="configStampPreset",stampArg=preset.title})
    end
    option({id="code",group="Levar para outro personagem",kind="text",multiline=true,fullWidth=true,title="Código do layout",
        valueKey="profiles.code",writeKey="profiles.code",placeholder="Cole aqui um código do NerdWow…",
        description="Copie para guardar ou mandar para alguém; cole um código para usar o layout de outra pessoa."})
    option({id="export",group="Levar para outro personagem",kind="action",action="profiles.export",primary=true,title="Copiar meu layout",
        button="Copiar meu layout",description="Escreve o código no campo acima, já selecionado: use Ctrl+C."})
    option({id="import",group="Levar para outro personagem",kind="action",action="profiles.import",title="Usar o código colado",
        button="Usar o código",description="Confere o código antes de aplicar. Nada do texto colado é executado."})
    option({id="status",group="Levar para outro personagem",kind="info",title="Resultado",valueKey="profiles.status",visibleWhen="profileStatus",fullWidth=true})
end}
