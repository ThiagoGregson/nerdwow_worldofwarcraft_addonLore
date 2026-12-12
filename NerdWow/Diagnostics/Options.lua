local _,addon=...
addon.DiagnosticOptions={Register=function(r)
    r.RegisterAction("diagnostics",function(services) return services.Diagnostics() end)
    r.RegisterAction("fonts",function(services) return services.Fonts() end)
    r.RegisterChapter({id="advanced",order=14,title="Avançado",description="Ferramentas para relatar problemas."})
    r.RegisterOption("advanced",{id="diagnostics",order=1,group="Diagnóstico",kind="action",action="diagnostics",title="Últimos registros do diagnóstico",button="Ver registros",
        description="Exibe neste livro os cinco registros mais recentes, sem alterar o histórico."})
    r.RegisterOption("advanced",{id="records",order=2,group="Diagnóstico",kind="info",title="Registros recentes",valueKey="diagnostics.records",visibleWhen="records",fullWidth=true})
    r.RegisterOption("advanced",{id="fonts",order=3,group="Diagnóstico",kind="action",action="fonts",title="Teste de fontes",button="Testar",
        description="Confere o retorno imediato e o estado depois do carregamento."})
    r.RegisterOption("advanced",{id="report",order=4,group="Diagnóstico",kind="info",title="Resultado do teste",valueKey="fonts.report",visibleWhen="fonts",fullWidth=true})
    -- Liga a CVar taintLog (valor 1) a cada entrada no mundo, fora de combate, por C_CVar.SetCVar.
    addon.Settings.Register("taintLogAlways",{type="boolean",default=false})
    r.RegisterOption("advanced",{id="taintLog",order=5,group="Diagnóstico",kind="switch",field="taintLogAlways",title="Manter o registro de taint",
        description="Liga o registro de taint do jogo (Logs\\taint.log) em toda sessão, para a observação passiva do autoteste. Desligar não altera a sessão atual."})
    -- Sentinela passivo (0.20.0): observa combate, comércio, cartaz, instância e Organizar e grava no relatório do autoteste.
    addon.Settings.Register("sentinelEnabled",{type="boolean",default=true})
    r.RegisterOption("advanced",{id="sentinel",order=6,group="Diagnóstico",kind="switch",field="sentinelEnabled",title="Sentinela passivo",
        description="Observa no jogo os casos que o autoteste não alcança (combate com diálogo, bolsa, Sincronizar, recompra, cartaz, instância, Organizar) e grava o resultado no relatório do autoteste. Não grava nomes nem chat."})
end}
