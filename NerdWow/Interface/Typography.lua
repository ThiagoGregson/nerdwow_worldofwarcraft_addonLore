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
-- Livro de Configurações (livro aprovado na 0.19.0, regras .cfg e .nb-*): razão de cada tamanho do mockup sobre o
-- corpo de 17 px. Seguem o "Tamanho do texto" e o piso de 13 px físicos como os demais papéis.
local BOOK={
    bookTitle={face="bold",ratio=27/17},          -- .nb-hd h3
    bookBrand={face="bold",ratio=21/17},          -- .nb-brand h2
    bookBrandNote={face="italic",ratio=14.5/17},  -- .nb-brand p
    bookPart={face="semibold",ratio=11/17},       -- .nb-chapters .part
    bookNumeral={face="regular",ratio=12.5/17},   -- .nb-chapters .num
    bookIndex={face="regular",ratio=16.5/17},     -- capítulo no índice
    bookIndexCurrent={face="semibold",ratio=16.5/17}, -- capítulo atual
    bookPage={face="regular",ratio=12/17},        -- .nb-chapters .pg
    bookSoon={face="italic",ratio=13/17},         -- .nb-chapters .soon
    bookFoot={face="italic",ratio=13.5/17},       -- .nb-index-foot
    bookFootStrong={face="semibold",ratio=13.5/17}, -- .nb-index-foot b
    bookKicker={face="italic",ratio=14.5/17},     -- .nb-hd .kicker
    bookLead={face="regular",ratio=16.5/17},      -- .nb-hd .lead
    bookGroup={face="semibold",ratio=14/17},      -- .nb-group h4
    bookRowNote={face="regular",ratio=14.5/17},   -- .nb-row .d
    bookBadge={face="italic",ratio=12/17},        -- .nb-row .badge
    bookButton={face="semibold",ratio=13/17},     -- .cfg .cfg-btn
    bookSegment={face="medium",ratio=15/17},      -- .cfg .c-seg button (peso 500)
    bookValue={face="semibold",ratio=14/17},      -- .cfg .c-range output
    bookStatic={face="semibold",ratio=15/17},     -- .c-static
    bookPresetTitle={face="semibold",ratio=14/17},-- .cfg .c-presets b
    bookPresetNote={face="regular",ratio=14.5/17},-- .cfg .c-presets span
    bookStat={face="semibold",ratio=23/17},       -- .nb-stat b
    bookStatNote={face="regular",ratio=14/17},    -- .nb-stat span
    bookFooter={face="italic",ratio=14/17},       -- .nb-foot p
    bookCode={face="regular",ratio=12/17},        -- .c-code
    bookStamp={face="bold",ratio=12/17},          -- .nb-saved
    -- Etiqueta do modo de edição (.cfg-edit ::after, --t-xs, peso 700): o tamanho vem da unidade da tela.
    editLabel={face="bold",ratio=11/17},
}
local ORDER={"title","opening","name","heading","body","speech","italic","note","caption","number","initial"}
for _,role in ipairs({"bookTitle","bookBrand","bookBrandNote","bookPart","bookNumeral","bookIndex","bookIndexCurrent",
    "bookPage","bookSoon","bookFoot","bookFootStrong","bookKicker","bookLead","bookGroup","bookRowNote","bookBadge",
    "bookButton","bookSegment","bookValue","bookStatic","bookPresetTitle","bookPresetNote","bookStat","bookStatNote",
    "bookFooter","bookCode","bookStamp","editLabel"}) do ROLES[role]=BOOK[role]; ORDER[#ORDER+1]=role end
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
