# NerdWow

**Para quem joga World of Warcraft pela história.** O NerdWow transforma as conversas com NPCs em cenas de cinema e guarda num diário tudo o que o seu personagem vive: os lugares por onde passa, as missões que aceita e conclui e as conversas que tem pelo caminho.

> **Status:** em desenvolvimento (alfa). Funciona apenas no **Retail (Midnight)**. A interface e os textos do addon estão em português do Brasil.

## O que ele faz

**Conversas em modo cinema**
- Substitui a janela de conversa da Blizzard: barras de cinema, nome e brasão do NPC, e a fala aparecendo letra a letra.
- Opções numeradas, que podem ser escolhidas pelas teclas **1 a 9**.
- Tema **Nerdistórias** por padrão; com o **Tema automático** ligado, o visual muda conforme o lugar e o NPC: **Aliança**, **Horda**, **Quel'Thalas** ou **Neutro**.
- A câmera aproxima o interlocutor e os controles do jogo se recolhem durante o diálogo, conforme as Configurações.

**Missões em pergaminho**
- Oferta, progresso e conclusão aparecem num pergaminho à direita, com a legenda do NPC à esquerda.
- Papel envelhecido, selo do tema, textos completos, objetivos, itens exigidos e recompensas com tooltip nativo.
- O texto rola dentro do papel; os botões ficam sempre acessíveis no rodapé.

**Comércio em pergaminho**
- A janela de vendedor da Blizzard dá lugar a um pergaminho à direita da cena, no tema e no tamanho de texto escolhidos, ao lado da sua bolsa (a aba Bolsas do NerdWow ou a bolsa da Blizzard).
- Busca pelo nome, categorias, "Só o que posso usar", aba de recompra, custos em ouro e moedas especiais, estoque e itens que você não pode usar marcados como no jogo.
- Clique compra; **Shift+clique** escolhe a quantidade. **Reparar tudo** aparece nos vendedores que reparam, com a opção dos fundos da guilda.
- Para vender, use o botão direito num item da bolsa. Com o vendedor aberto, **Vender lixo** aparece no resumo da aba Bolsas; o lixo só é vendido quando você clica. Cada venda vai para a aba Recompra e para o diário.

**Bolsas e profissões**
- Uma janela só, no kit das janelas da conta, com as abas **Bolsas**, **Itens** e **Profissões**. Profissões registra as receitas de cada personagem quando você abre seu livro no jogo, mostra os reagentes na conta, as quantidades criáveis e a lista de compras das receitas rastreadas.
- **B**, os botões de bolsa da barra e as aberturas do jogo (vendedor, banco, correio e troca) abrem a aba Bolsas no lugar das bolsas da Blizzard, que ficam escondidas.
- As casas das bolsas do personagem atual são botões seguros do jogo: botão direito usa, equipa ou vende; arrastar move; **Shift+clique** faz o link e **Ctrl+clique** abre o provador. Abrir, fechar, usar e equipar funcionam em combate.
- Uma mudança de arrumação que chega em combate espera o fim dele, com um aviso discreto na janela.
- Exibições: **Por bolsa**, **Bolsa única**, **Por categoria** e **Por expansão**. O resumo mostra a ocupação por tipo e por expansão, o lixo e quanto ele renderia.
- Bolsas de outros personagens, do banco e do Bando de Guerra fora da visita vêm da última foto: só consulta, com aviso.
- Na aba Itens, em **Reunir e guardar**, **Trazer do banco**, **Trazer do Bando** e **Guardar no Bando** movem uma pilha por clique, só com o banco aberto. Os filtros Para receitas e Em falta usam os registros de profissões. O correio, o QR code, projetos e meta de estoque continuam "Em breve".
- Para voltar à bolsa padrão da Blizzard: **Configurações → Bolsa → Substituir a bolsa do jogo**, desligada.

**Coleções**
- Abra pelo cavalo no canto direito, por **Menu › Coleções**, com `/nerdwow colecoes` ou atribua uma tecla em **Opções › Atalhos › NerdWow**. O clique direito, a entrada **Coleções da Blizzard** e a tecla do jogo continuam abrindo o diário original.
- Em **Montarias** e **Transmog**, use **/** para buscar, **?** para consultar os filtros e clique no nome de cada personagem para rastrear. As tentativas contam vitórias observadas a partir do rastreio. Apenas taxas com fonte registrada podem ser exibidas. O Diário de Aventuras é indexado em etapas fora de combate.

- Em **Conquistas**, use `@nome` para pendências individuais e `cat:montarias` para filtrar a categoria. Selecione o personagem nos detalhes para consultar critérios e rastrear. **Abrir no jogo** leva à conquista da Blizzard.

**Personagens e economia**
- Abra pelo ícone de moedas no canto inferior direito, por **Menu › Personagens e economia**, ou com `/nerdwow economia` (`/nerdwow eco`). Em **Opções › Atalhos › NerdWow**, você pode atribuir uma tecla à ação **Personagens e economia**.
- **Personagem** reúne ouro dos últimos sete dias, moedas, reputações próximas do próximo nível, nível de item equipado e tempo jogado.
- **Conta** mostra os saldos dos personagens visitados e do Bando de Guerra, com comparação por ouro, moedas ou reputação.

**Diário do personagem**
- Registra automaticamente:
  - os **locais** por onde você passa;
  - as **missões** oferecidas, aceitas e concluídas, com os textos, os objetivos e a recompensa escolhida;
  - as **conversas** com NPCs e as opções que você escolhe;
  - as **compras**, **vendas**, **recompras** e **reparos** em vendedores, com item, quantidade e valor, depois de o jogo confirmar a transação.
- Tudo é guardado no seu computador. Nada é enviado pela internet.

**Botão no minimapa**
- Mostra o status do diário ao passar o mouse.
- O clique esquerdo **sincroniza**, ou seja, grava o diário em disco. O botão direito abre as **Configurações**.
- Dá para arrastar o botão para qualquer ponto da borda do minimapa.

### Em breve

- Narração das falas por voz (TTS).
- Registro das falas de NPCs no chat.

## Requisitos

- World of Warcraft **Retail**, patch **12.1.7** (Midnight).
- Desative outros addons que substituem a janela de conversa (por exemplo, DialogueUI ou Immersion). Dois addons tentando controlar a mesma janela entram em conflito.

## Instalação

1. Baixe o repositório [nerdwow_worldofwarcraft_addonLore](https://github.com/ThiagoGregson/nerdwow_worldofwarcraft_addonLore) em **Code → Download ZIP** e extraia o arquivo.
2. Copie **apenas a pasta `NerdWow`** para:
   `World of Warcraft\_retail_\Interface\AddOns\`
3. Feche e abra o jogo de novo. Na tela de personagens, em **AddOns**, confira se o NerdWow está ativado.

Para atualizar, substitua a pasta `NerdWow` pela versão nova e reinicie o jogo. O seu diário não é apagado.

## Como usar

### Registro de missões

Abra **Missões** no canto direito, no menu, com `/nerdwow missoes` ou atribua uma tecla em **Opções › Atalhos › NerdWow**. O clique direito e **Missões da Blizzard** mantêm o registro original. Busque com **/**, `@nome`, `zona:vale`, `tipo:campanha` ou `-palavra`. Selecione o nome nos detalhes para alternar o personagem.

### Na conversa com um NPC

| Ação | Como fazer |
| --- | --- |
| Escolher uma opção | Clique nela ou use as teclas **1** a **9** |
| Mostrar a fala inteira de uma vez | **Espaço** |
| Fechar a conversa | **Esc** ou o **×** no canto superior direito |
| Ler uma fala longa | Role o mouse sobre o texto |

Ao escolher uma missão, o pergaminho abre à direita e mantém a legenda do NPC visível.

As opções permanecem na barra inferior; quando necessário, a fala e as opções têm rolagens independentes, com indicação para continuar a leitura. A dica de teclas acompanha as ações disponíveis.

### Na missão

| Momento | Como usar |
| --- | --- |
| Oferta | **Aceitar** ou **Recusar**; nas missões já aceitas automaticamente, apenas **Confirmar** |
| Progresso | **Continuar** fica disponível quando a missão puder ser entregue; **Voltar depois** fecha a leitura |
| Conclusão | Clique numa recompensa ou use **1–9**, depois **Concluir**; uma única opção já vem selecionada |
| Ler e comparar | Role o mouse sobre o papel e passe sobre os itens para ver o tooltip |
| Completar a fala ou agir | O primeiro **Espaço** completa a legenda; com a fala completa, aciona **Aceitar**, a confirmação, **Continuar** ou **Concluir**, quando o botão estiver habilitado |
| Fechar a missão | **Esc** ou **×** |

O pergaminho ajusta a altura ao conteúdo e rola quando chega ao limite. Nos itens exigidos, mostra a quantidade necessária e a quantidade em posse quando disponível.

A nota no rodapé aparece quando a oferta ou o progresso foi registrado no diário. A conclusão é registrada após a entrega confirmada pelo jogo. O arquivo em disco continua sendo gravado ao sincronizar, usar `/reload` ou sair do jogo.

### No vendedor

| Ação | Como usar |
| --- | --- |
| Comprar | Clique no item (um lote do vendedor) |
| Escolher a quantidade | **Shift+clique**, ajuste com **−**/**+** ou a roda do mouse e confirme com **Comprar** ou **Enter** |
| Moeda especial ou compra cara | A própria janela pede confirmação com o total |
| Ver o item | Passe o mouse: aparece o tooltip do jogo |
| Vender | Botão direito no item da bolsa |
| Vender lixo | Botão **Vender lixo** no resumo da aba Bolsas, só com o vendedor aberto |
| Procurar na bolsa | Digite na busca da aba Bolsas: o que não combina escurece |
| Arrastar, link e provador | Como no jogo: arraste, **Shift+clique** ou **Ctrl+clique** no item |
| Recomprar | Aba **Recompra** |
| Fechar | **Esc** fecha a escolha de quantidade ou a confirmação e, depois, a janela; afastar-se do vendedor também fecha |

Durante o comércio, os controles e as bolsas do jogo ficam recolhidos como nas conversas e voltam ao fechar o vendedor; bolsas que você já tinha abertas continuam abertas. Um aviso curto no rodapé confirma cada compra, venda, recompra ou reparo registrado no diário. A janela pode ser desligada em **Configurações → Diálogo → Janela de comércio**.

`/nerdwow dialogo` também liga e desliga o pergaminho e os efeitos de câmera/interface. Uma conversa já aberta continua utilizável ao entrar em combate, com a câmera e os controles restaurados. Uma nova conversa iniciada em combate, uma falha ou uma missão que exija confirmação especial da Blizzard (como PvP ou custo de entrega) mantém a interface nativa disponível.

### Botão do minimapa

- **Clique esquerdo:** sincroniza o diário (pede confirmação e recarrega a interface).
- **Botão direito:** abre o livro de Configurações.
- **Arrastar:** move o botão pela borda do minimapa.
- **Passar o mouse:** mostra a versão, o total de eventos e quantos ainda não foram gravados.

### Configurações

Abra as Configurações com `/nerdwow config`, pelo botão direito no minimapa ou em **Opções → AddOns → NerdWow**. Desde a 0.21.0 elas ficam numa janela no visual da Identidade. No alto, **Buscar opção…** procura em todos os capítulos, sem precisar de acento. À esquerda, o índice em grupos (Interface, História, Aparência e Conta) conta as opções de cada capítulo. Clique em um capítulo ou use as setas para cima e para baixo. **Tab** percorre os controles da página e do rodapé, as setas para os lados ajustam o controle escolhido, **Enter** aciona e **Esc** fecha. O rodapé mostra "Configurações salvas automaticamente", o perfil em uso e os botões **Modo de edição**, **Restaurar padrões** e **Concluir**.

Nas Configurações, você pode mostrar ou ocultar o botão. No capítulo **Temas**, escolha um dos sete temas em cartões (Nerdistórias, Neutro, Quel'Thalas, Aliança, Horda, Druida e Caçador; escolher um desliga o automático) ou ligue o **Tema automático** (pela zona e, fora dela, pela facção do NPC). O padrão é o **Nerdistórias**, com o automático desligado; **Restaurar padrões** volta a ele. O **Nerdistórias** é o tema de vidro, com aro que muda de cor, estrelas e **Pó de fada**. O jogo não desfoca o que fica atrás da janela. **Geral → Animações** desliga todos os movimentos. Você também pode ligar o cinema, ajustar a velocidade da fala, desligar os atalhos **1–9** e ligar ou desligar a **janela de comércio**. **Espaço**, **Esc** e os cliques continuam funcionando. As mudanças valem na hora, inclusive na conversa e no pergaminho já abertos.

Em **Geral → Tamanho do texto**, ajuste de **85% a 130%**, em passos de 5%. A escala comum mantém a leitura proporcional entre conversa, pergaminho e livro, considerando a altura física da tela e a escala de interface. O padrão é **100%** e faz parte de **Restaurar padrões**.

Em **Câmera e interface**, ligue ou desligue **Aproximar a câmera do NPC** e **Ocultar a interface do jogo**, e ajuste a **Intensidade do zoom** de **1 a 5**. Os padrões são ligados e intensidade **3**. Essas opções valem na próxima abertura de diálogo. Câmera e controles voltam ao terminar; as trocas entre conversa e missão preservam o enquadramento. Nomes no mundo, alertas e janelas do NerdWow continuam visíveis. Sem modelo confiável, em veículo, táxi ou combate, a câmera fica como estava. A aproximação usa recursos experimentais da câmera do jogo: com a opção ligada, o aviso de câmera experimental do jogo não se repete a cada conversa. Desligada, nada muda e o jogo mostra seus avisos normalmente.

O addon guarda a recuperação da câmera antes de alterá-la. Ela só vale para uma conversa que ficou aberta numa queda ou recarga: é aplicada uma única vez ao entrar no mundo e logo apagada. O registro some ao fechar a conversa normalmente, e um registro de outra versão, de outro personagem ou mais antigo que a sessão anterior é descartado sem mexer na câmera. O WoW só grava SavedVariables em reload/logout: uma queda abrupta antes dessa gravação pode perder a recuperação ainda em memória.

O capítulo **Diário** mostra os eventos e permite sincronizar com a confirmação existente. **Avançado** mostra os diagnósticos e o teste de fontes; **Sobre** traz a versão e um endereço selecionável do GitHub para copiar com **Ctrl+C**. As opções marcadas **em breve** ficam desativadas.

### Peças, modo de edição e perfis

O pergaminho de missão, o comércio e a janela Bolsas e profissões podem mudar de lugar e de tamanho. Abra o **Modo de edição** pelo rodapé do livro, em **Geral → Modo de edição → Abrir** ou com `/nerdwow editar`:

- Cada peça aparece com um contorno e o nome dela. Arraste para mover.
- Dê dois cliques num contorno para devolver a peça ao lugar original.
- **Esc** ou **Concluir** saem. Tudo fica salvo na hora, sem `/reload`.
- Só abre fora de combate. Se o combate começar, o modo fecha e guarda o que você já moveu.

Em **Geral**, você também ajusta:
- **Escala da interface** (80% a 120%) e **Opacidade das peças** (40% a 100%). A opacidade vale para o fundo, nunca para o texto.
- **Encaixar na grade** e **Mover em par**: com ele ligado, o pergaminho de missão e o comércio andam juntos.
- **Voltar posições**, que devolve todas as peças ao lugar original.

O capítulo **Perfis** guarda tamanho do texto, tema, escala, opacidade, grade, par, preferências da bolsa e posições:
- Os perfis ficam na conta. Cada personagem usa um **perfil próprio** ou o **Padrão da conta**.
- Você pode criar, copiar, renomear (com **Enter**), restaurar e apagar perfis.
- Os perfis prontos **Compacto** e **Tela limpa** já funcionam; **Curandeiro em grupo** chega com as próximas peças.
- Para levar o layout a outro personagem, use **Copiar meu layout** e **Ctrl+C**. No outro personagem, cole o código e use **Usar o código**.
- O código é conferido antes de ser aplicado e nada do texto colado é executado. Código errado, cortado ou de versão mais nova mostra uma mensagem clara e não muda nada.

**Restaurar padrões** pede confirmação, volta também as posições das peças e preserva o diário e a posição do botão. As preferências são salvas automaticamente pelo addon em memória; o jogo grava o arquivo ao sincronizar, usar `/reload` ou sair normalmente.

### Comandos

| Comando | O que faz |
| --- | --- |
| `/nerdwow` | Mostra o status do diário |
| `/nerdwow ajuda` | Lista os comandos |
| `/nerdwow config` | Abre o livro de Configurações |
| `/nerdwow editar` | Abre o modo de edição para mover as peças (fora de combate) |
| `/nerdwow sincronizar` | Grava o diário em disco (recarrega a interface) |
| `/nerdwow botao` | Oculta ou mostra o botão do minimapa |
| `/nerdwow dialogo` | Liga ou desliga o cinema e o pergaminho de missão |
| `/nerdwow diagnostico` | Mostra os últimos erros registrados |
| `/nerdwow fontes` | Testa as fontes do addon (para relatar problemas) |
| `/nerdwow autoteste` | Confere as janelas do addon na sua tela (veja abaixo) |
| `/nerdwow autoteste limpar` | Apaga o relatório do autoteste |

### Autoteste das janelas

`/nerdwow autoteste` abre, uma de cada vez, a conversa, as três telas de missão, o vendedor, as abas Bolsas (nas quatro exibições) e Itens, o livro de Configurações e o modo de edição com **dados de exemplo** (os nomes terminam em "(exemplo)"), nos tamanhos de texto 80%, 100% e 140%. Ele mede se algum texto foi cortado, saiu do papel ou da tela, ou ficou por cima de outro, e confere se os controles e as bolsas do jogo somem e voltam como deveriam. Leva cerca de um a dois minutos.

- Use fora de combate, num lugar seguro e sem interação real com NPC. O próprio teste abre as bolsas nativas para medir o comércio com a bolsa da Blizzard e confere a troca da bolsa (tecla **B**, bolsas padrão escondidas, botões seguros e abrir e fechar em combate simulado). As bolsas mostradas nos prints são fictícias: nenhum item real é usado nem vendido.
- **Não mexa no mouse nem no teclado** até o resultado aparecer no chat. Qualquer clique, rolagem ou tecla interrompe o teste; isso impede que um clique sem querer compre ou use um item de verdade.
- Combate, uma conversa real ou troca de mapa também interrompem. Suas configurações voltam como estavam e nada é gravado no diário.
- O arrasto do modo de edição é simulado pelo próprio addon, sem usar o seu mouse ou teclado.
- O autoteste mede também o desempenho no cliente, com 3 segundos por situação após 0,75 segundo de estabilização. A base é o Organizador fechado. O relatório compara as cinco abas, Categorias com animações suspensas e sem fosco, Missões, Coleções e Economia. Informa FPS médio e mínimo, CPU média e pico dos quadros observados pelo `C_AddOnProfiler`, regiões visíveis, animações e redesenhos. Os limites de aprovação são queda de até 15% no FPS médio em relação à base, CPU média de até 0,2 ms e pico de até 2 ms por quadro, com zero grupos de animação em repetição. A etapa não roda em combate nem altera opções de vídeo. Se a métrica de CPU não estiver disponível, o relatório informa a ausência.
- O relatório é gravado no próximo `/reload`, logout ou fechamento do jogo. O leitor `Tools\Read-NerdWowSelfTest.ps1` verifica o autoteste, os logs e os prints. A comparação visual usa a referência do jogo aprovada para a mesma cena, tema e tamanho de texto, com SSIM mínimo de 85 por região. Cenas sem referência ficam aguardando aprovação. Após revisar um print, registre-o com `Tools\Approve-NerdWowScene.ps1 -Cena <nome>`. O mockup continua no relatório como medida informativa. Para acompanhar taint no jogo normal, mantenha `/console taintLog 1` ativo.

## O seu diário e a sua privacidade

- O diário fica no seu computador, em:
  `World of Warcraft\_retail_\WTF\Account\<sua conta>\SavedVariables\NerdWow.lua`
- O jogo só grava esse arquivo quando você **sincroniza**, usa `/reload`, sai do personagem ou fecha o jogo. Se o jogo travar ou cair, os eventos ainda não gravados podem se perder.
- Addons de WoW não têm acesso à internet: nenhuma informação sai do seu computador.
- O diário guarda os **5000 eventos mais recentes**. Os mais antigos são descartados automaticamente.
- O mesmo arquivo guarda, em partes separadas do diário, as suas Configurações, os erros registrados (`/nerdwow diagnostico`) e o relatório do autoteste. Os erros e o relatório têm tamanho limitado e não contêm falas nem nomes de NPCs reais.
- O **sentinela passivo** observa, no jogo normal, alguns casos que só acontecem jogando (por exemplo, combate com o pergaminho aberto, bolsa em combate, recompra) e grava se deram certo, só em texto. Ele não tira print, porque a tela do jogo normal pode mostrar nomes e falas de outros jogadores; também não grava nomes de jogadores nem chat, e pode ser desligado em **Sentinela passivo**, no capítulo Avançado das Configurações.
- Para apagar o diário, feche o jogo e exclua o arquivo `NerdWow.lua` dessa pasta.
- A sincronização não funciona durante o combate. Saia do combate e tente de novo.

## Problemas comuns

**A conversa em modo cinema não aparece**
1. Confira se ela está ligada com `/nerdwow dialogo`.
2. Desative outros addons de conversa, como o DialogueUI.
3. Use `/nerdwow diagnostico` para ver o erro registrado e inclua essa informação ao [relatar o problema](https://github.com/ThiagoGregson/nerdwow_worldofwarcraft_addonLore/issues).

Se algo der errado, o NerdWow devolve a conversa para a janela da Blizzard, então você nunca fica preso numa conversa.

**O jogo diz que o addon está desatualizado**
Isso acontece logo depois de uma atualização do jogo. Na lista de AddOns, marque **Carregar addons desatualizados** até sair uma versão nova do NerdWow.

## Créditos

- Fonte **Noto Sans** (regular, itálico, seminegrito e negrito), do Google e dos autores do projeto Noto, distribuída sob a SIL Open Font License, incluída na pasta `NerdWow/Fonts`.
- Inspirado na experiência do addon DialogueUI, de Peterodox. Nenhum código ou arte dele foi usado.

## Direitos

© [gregson.com.br](https://gregson.com.br). Todos os direitos reservados.

O código está disponível para leitura, como exige a política de addons da Blizzard, mas não é distribuído sob nenhuma licença de uso, modificação ou redistribuição. Para qualquer uso além de instalar e jogar, entre em contato pelo [gregson.com.br](https://gregson.com.br). As fontes incluídas mantêm a própria licença (OFL).

O NerdWow não é afiliado nem endossado pela Blizzard Entertainment. World of Warcraft é marca registrada da Blizzard Entertainment, Inc.
