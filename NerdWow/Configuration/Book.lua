local _,addon=...
local Book={}
addon.ConfigurationBook=Book
local roman={{1000,"M"},{900,"CM"},{500,"D"},{400,"CD"},{100,"C"},{90,"XC"},{50,"L"},{40,"XL"},{10,"X"},{9,"IX"},{5,"V"},{4,"IV"},{1,"I"}}
function Book.Roman(number)
    local result={}
    for _,pair in ipairs(roman) do while number>=pair[1] do result[#result+1]=pair[2]; number=number-pair[1] end end
    return table.concat(result)
end
-- Medidas da janela (Configuração-e-Minimapa.md, Componentes-visuais.md): a Tela 2 (tela-2-configuracoes.html,
-- section.cw) pela regra de unidades de Interface/WindowLayout.lua.
-- 0.23.0: Book.Hud(width, height), quando a integração o define, devolve o topo do HUD do jogo (distância do alto,
-- em unidades de UI); a janela fica centrada no espaço acima dele (Integration/Corners.lua mede as barras).
function Book.Layout(width,height)
    local hud=Book.Hud and Book.Hud(width,height) or nil
    return addon.WindowLayout.Window(width,height,hud)
end
-- Busca sem acento e sem caixa (.cw-search do mockup): "configuracoes" acha "Configurações".
local PLAIN={["á"]="a",["à"]="a",["â"]="a",["ã"]="a",["ä"]="a",["é"]="e",["ê"]="e",["è"]="e",["ë"]="e",["í"]="i",["ì"]="i",
    ["î"]="i",["ï"]="i",["ó"]="o",["ò"]="o",["ô"]="o",["õ"]="o",["ö"]="o",["ú"]="u",["ù"]="u",["û"]="u",["ü"]="u",["ç"]="c",
    ["Á"]="a",["À"]="a",["Â"]="a",["Ã"]="a",["É"]="e",["Ê"]="e",["Í"]="i",["Ó"]="o",["Ô"]="o",["Õ"]="o",["Ú"]="u",["Ç"]="c"}
function Book.Plain(text)
    if type(text)~="string" then return "" end
    return (text:gsub("[\195][\128-\191]",function(c) return PLAIN[c] or c end):lower())
end
function Book.New(options)
    local r,settings=options.Registry,options.Settings
    local chapter=r.Chapters()[1]; chapter=chapter and chapter.id
    local book={}
    function book.Select(id)
        for _,spec in ipairs(r.Chapters()) do if spec.id==id then chapter=id; return true end end
        return nil,"unknown_chapter"
    end
    -- 0.55.0: capítulo aberto (estado lembrado da janela).
    function book.Chapter() return chapter end
    function book.Move(delta)
        local chapters=r.Chapters()
        if #chapters==0 then return end
        for index,spec in ipairs(chapters) do
            if spec.id==chapter then chapter=chapters[(index-1+delta)%#chapters+1].id; return chapter end
        end
    end
    local query=""
    -- Termo da busca entre capítulos; vazio volta à página do capítulo.
    function book.Search(text)
        query=type(text)=="string" and text:gsub("^%s+",""):gsub("%s+$","") or ""
        return true
    end
    function book.Query() return query end
    local function enabled(spec)
        if spec.availableKey and not options.ReadInfo(spec.availableKey) then return false end
        return not spec.soon and (not spec.readOnly or spec.writeKey~=nil) and (not spec.protected or options.CanAct())
    end
    local function prepare(spec,chapterID)
        spec.chapter=chapterID
        spec.enabled=enabled(spec)
        spec.definition=spec.field and r.Describe(spec.field) or {min=spec.min,max=spec.max,step=spec.step,values=spec.values}
        if spec.choicesKey then spec.definition={values=options.ReadInfo(spec.choicesKey) or {}} end
        if spec.field=="chatWords" and options.IsTest and options.IsTest() then spec.value=""
        elseif spec.field then spec.value=settings.Read(spec.field)
        elseif spec.valueKey then spec.value=options.ReadInfo(spec.valueKey) end
        if spec.inverted then spec.value=not spec.value end
        return spec
    end
    -- Sem consulta de visibilidade (livro sem integração, como nos testes de núcleo), a opção condicional aparece.
    local function visible(spec) return not spec.visibleWhen or not options.IsVisible or options.IsVisible(spec.visibleWhen) end
    local function matches(spec,needle)
        return Book.Plain(spec.title):find(needle,1,true) or Book.Plain(spec.description):find(needle,1,true)
            or Book.Plain(spec.group):find(needle,1,true)
    end
    local function optionsFor(chapterID)
        local result={}
        for _,spec in ipairs(r.Options(chapterID)) do
            if spec.expandKey then
                local items=options.ReadInfo and options.ReadInfo(spec.expandKey)
                for _,item in ipairs(type(items)=="table" and items or {}) do
                    local row={}
                    for key,value in pairs(spec) do row[key]=value end
                    row.expandKey=nil
                    row.id=spec.id.."."..item.id
                    row.title,row.icon=item.name,item.icon
                    row.valueKey=spec.valueKey.."."..item.id
                    row.writeKey=spec.writeKey.."."..item.id
                    result[#result+1]=row
                end
            else
                result[#result+1]=spec
            end
        end
        return result
    end
    function book.Snapshot()
        local result={chapters=r.Chapters(),chapter=chapter,options={},textSize=settings.Read("textSize"),query=query}
        -- Contador do índice (.cw-nav em): opções com efeito no capítulo (as "em breve" não contam).
        for index,spec in ipairs(result.chapters) do
            spec.roman=Book.Roman(index); spec.page=index
            local count=0
            for _,option in ipairs(optionsFor(spec.id)) do if not option.soon and visible(option) then count=count+1 end end
            spec.count=count
            if spec.id==chapter then result.header=spec end
        end
        if query~="" then
            -- Busca: as opções de todos os capítulos cujo título, descrição ou grupo contêm o termo, cada uma com o
            -- capítulo de origem (Write e Activate recebem o capítulo).
            local needle=Book.Plain(query)
            result.searching=true
            for _,spec in ipairs(result.chapters) do
                for _,option in ipairs(optionsFor(spec.id)) do
                    if visible(option) and matches(option,needle) then
                        option.group=spec.title..(option.group and " · "..option.group or "")
                        result.options[#result.options+1]=prepare(option,spec.id)
                    end
                end
            end
            return result
        end
        for _,spec in ipairs(optionsFor(chapter)) do
            if visible(spec) then result.options[#result.options+1]=prepare(spec,chapter) end
        end
        return result
    end
    function book.Write(id,value,chapterID)
        local spec=r.Option(chapterID or chapter,id)
        if not spec then
            for _,row in ipairs(optionsFor(chapterID or chapter)) do
                if row.id==id then spec=row; break end
            end
        end
        if not spec or spec.expandKey or not (spec.field or spec.writeKey) or not enabled(spec) then return nil,"option_disabled" end
        if spec.field=="chatWords" and options.IsTest and options.IsTest() then return nil,"option_disabled" end
        if spec.writeKey then return options.WriteInfo(spec.writeKey,value) end
        if spec.inverted then if type(value)~="boolean" then return nil,"invalid_setting" end; value=not value end
        local ok,code=settings.Set(spec.field,value)
        if ok and spec.turnsOff then settings.Set(spec.turnsOff,false) end
        return ok,code
    end
    function book.Activate(id,chapterID)
        local spec=r.Option(chapterID or chapter,id)
        if not spec or spec.kind~="action" or not enabled(spec) then return nil,"option_disabled" end
        -- Ação com confirmação (apagar ou restaurar perfil): a composição pergunta antes de executar.
        if spec.confirm and options.ConfirmAction then
            options.ConfirmAction(spec.confirm,function() return options.Action(spec.action) end)
            return true
        end
        return options.Action(spec.action)
    end
    -- Restaurar padrões: campos do livro e, pela composição, as posições das peças do perfil em uso.
    -- Sem confirmação, como no mockup: o aviso do rodapé diz "Tudo voltou ao padrão".
    function book.RequestReset()
        local ok,code=settings.Reset(r.Fields())
        if ok and options.AfterReset then options.AfterReset() end
        return ok,code
    end
    return book
end
