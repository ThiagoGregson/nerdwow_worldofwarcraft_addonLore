local _,addon=...
-- Papéis tipográficos e escala única (Fase 3.0a, Tipografia.md). Lua puro: recebe a altura
-- física da tela, os pixels por unidade UI e o percentual do controle "Tamanho do texto".
-- Os renderizadores escolhem só o papel; face (peso da Noto Sans) e tamanho saem daqui.
local Typography={MINIMUM=13}
addon.Typography=Typography
-- Escala de quatro tamanhos do mockup, mais a abertura (títulos de cinema e nomes de local)
-- e a capitular, que ocupa duas linhas do corpo.
local STEPS={small=.85,normal=1,medium=1.15,large=1.3,opening=1.6,initial=2}
-- face: regular, italic, semibold ou bold. step: um dos degraus acima.
local ROLES={
    title={face="bold",step="large"},        -- títulos: missão, capítulo, bolsa, NPC no pergaminho
    opening={face="semibold",step="opening"},-- nome do local no cinema
    name={face="semibold",step="medium"},    -- nomes: interlocutor, item em destaque
    heading={face="semibold",step="normal"}, -- seções, abas e botões
    body={face="regular",step="normal"},     -- texto corrido, listas e campos
    speech={face="regular",step="normal"},   -- fala da legenda
    italic={face="italic",step="normal"},    -- texto corrido em itálico (sabor, espera)
    note={face="regular",step="small"},      -- notas, descrições e dicas
    caption={face="italic",step="small"},    -- chamadas e subtítulos em itálico
    number={face="semibold",step="small"},   -- teclas, tempos, contagens e números em barras
    initial={face="bold",step="initial"},    -- capitular
}
-- Janela da Identidade (Componentes-visuais.md; .cw e .cw-in de Identidade/nerdwow.css): razão de cada tamanho do mockup
-- sobre o título da linha (.cw-row .t, .48u), que é o corpo. Seguem o "Tamanho do texto" e o piso de 13 px físicos como os
-- demais papéis.
local WINDOW={
    winTitle={face="bold",ratio=.86/.48},         -- .cw-title h2
    winSubtitle={face="italic",ratio=.42/.48},    -- .cw-title p
    winClose={face="regular",ratio=.86/.48},      -- "×" de fechar (mesma altura do título)
    winSearch={face="regular",ratio=.44/.48},     -- .cw-search input
    winSearchHint={face="italic",ratio=.44/.48},  -- .cw-search input::placeholder
    winNavGroup={face="semibold",ratio=.32/.48},  -- .cw-nav small (caixa alta)
    winNav={face="medium",ratio=.47/.48},         -- .cw-nav button (peso 500)
    winNavCurrent={face="semibold",ratio=.47/.48},-- .cw-nav button[aria-current]
    winCount={face="semibold",ratio=.32/.48},     -- .cw-nav em
    winPage={face="bold",ratio=.8/.48},           -- .cw-page > header h3
    winLead={face="regular",ratio=.42/.48},       -- .cw-page > header p
    winGroup={face="semibold",ratio=.34/.48},     -- .cw-group h4 (caixa alta)
    winRow={face="semibold",ratio=1},             -- .cw-row .t
    winRowNote={face="regular",ratio=.38/.48},    -- .cw-row .d
    winBadge={face="bold",ratio=.28/.48},         -- .live (caixa alta): selo "em breve"
    winSegment={face="semibold",ratio=.4/.48},    -- .cw-seg button
    winButton={face="semibold",ratio=.42/.48},    -- .cw-btn
    winValue={face="semibold",ratio=.42/.48},     -- .cw-range output
    winStatic={face="semibold",ratio=.42/.48},    -- valor de informação (como o .cw-range output)
    winCode={face="medium",ratio=.36/.48},        -- .cw-code
    winCardTitle={face="semibold",ratio=.46/.48}, -- .tcard b
    winCardNote={face="regular",ratio=.34/.48},   -- .tcard small
    winStat={face="semibold",ratio=.8/.48},       -- indicador (número grande, na altura do h3)
    winEconomyGold={face="bold",ratio=.94/.48},   -- saldo em destaque na aba Personagem
    winStatNote={face="regular",ratio=.38/.48},   -- legenda do indicador
    winSaved={face="italic",ratio=.4/.48},        -- .cw-saved
    winProfile={face="regular",ratio=.38/.48},    -- .cw-prof
    winProfileName={face="semibold",ratio=.38/.48}, -- .cw-prof b
    winEmpty={face="italic",ratio=.46/.48},       -- .cw-empty
    -- Carimbo do modo de edição (.nb-saved do livro da 0.19.0) e etiqueta do modo de edição (.cfg-edit ::after).
    bookStamp={face="bold",ratio=12/17},
    editLabel={face="bold",ratio=11/17},
}
local ORDER={"title","opening","name","heading","body","speech","italic","note","caption","number","initial"}
for _,role in ipairs({"winTitle","winSubtitle","winClose","winSearch","winSearchHint","winNavGroup","winNav","winNavCurrent",
    "winCount","winPage","winLead","winGroup","winRow","winRowNote","winBadge","winSegment","winButton","winValue","winStatic",
    "winCode","winCardTitle","winCardNote","winStat","winEconomyGold","winStatNote","winSaved","winProfile","winProfileName","winEmpty",
    "bookStamp","editLabel"}) do ROLES[role]=WINDOW[role]; ORDER[#ORDER+1]=role end
Typography.STEPS=STEPS
local function positive(value)
    return type(value)=="number" and value>0 and value<math.huge
end
-- Lista dos papéis, em ordem estável, com face e degrau ou razão sobre o corpo (cópia).
function Typography.Roles()
    local result={}
    for _,role in ipairs(ORDER) do result[#result+1]={role=role,face=ROLES[role].face,step=ROLES[role].step,ratio=ROLES[role].ratio} end
    return result
end
-- Face do papel, ou nil quando o papel não existe (o adaptador recusa).
function Typography.Face(role)
    local spec=ROLES[role]
    return spec and spec.face or nil
end
-- All dimensions here are plain numbers. The adapter supplies the client's
-- physical height and pixels per UI unit, including its 768-unit conversion.
function Typography.Build(physicalHeight,pixelsPerUIUnit,percent)
    if percent==nil then percent=100 end
    if not positive(physicalHeight) or not positive(pixelsPerUIUnit)
        or type(percent)~="number" or percent<80 or percent>140 or percent%5~=0 then
        return nil,"invalid_typography"
    end
    local physicalBody=math.max(Typography.MINIMUM,(3+physicalHeight/72)*percent/100)
    local result={minimum=Typography.MINIMUM/pixelsPerUIUnit,pixelsPerUIUnit=pixelsPerUIUnit,
        physicalHeight=physicalHeight,percent=percent}
    for step,ratio in pairs(STEPS) do
        result[step]=math.max(Typography.MINIMUM,physicalBody*ratio)/pixelsPerUIUnit
    end
    -- Cada papel recebe o tamanho do seu degrau: t.title, t.body, t.note...
    for role,spec in pairs(ROLES) do
        result[role]=spec.ratio and math.max(Typography.MINIMUM,physicalBody*spec.ratio)/pixelsPerUIUnit or result[spec.step]
    end
    result.unit=result.body/18
    result.line=result.body*1.45
    result.gap=result.body*.15
    return result
end
