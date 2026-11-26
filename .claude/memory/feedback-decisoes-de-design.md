---
name: feedback-decisoes-de-design
description: Regras de jogo decididas pelo usuário que não devem ser revertidas
type: feedback
---

Decisões do usuário (não mudar sem ele pedir):
- Robôs quebrados **não voltam** na próxima horda ("essa é a dificuldade do jogo"); só são consertados na derrota. Sem botão de consertar.
- Zumbis caçam primeiro os robôs e só depois vão para o núcleo (nada de andar aleatório). Há botão de pausar hordas para focar no tycoon.
- Grid hexagonal 4 fileiras × 2 colunas no início (expande até 7); robôs começam na posição escolhida com a vida da horda anterior; posicionar por janela e arrastando no 3D.
- Mapa em estrela: arena no centro, 5 bases em volta, caminho de cada base até a arena; **PvP é opcional**; robôs vivos acompanham o dono no PvP.
- Montagem de robôs só no **Estande de Montagem** ("juntar as peças" = montar; fundir fica na forja/inventário).
- Corrida só segurando Shift.
- Roleta: **giro grátis, sem recarga** (gira de novo 0,5 s depois que os itens aparecem); itens ficam nos pedestais com **preço de compra por tier** até o próximo giro; **venda = 60% do preço de compra**.
- Visual da roleta e dos upgrades segue as referências dele (pedestais escuros com luz azul, painéis cinza com quadradinhos, cartões coloridos com ícone e botão verde de preço).

**Why:** cada item veio de pedido explícito dele. Quando a pergunta foi ambígua (ex.: "precificação" era compra, não venda), ele corrigiu.

**How to apply:** em mudanças que alteram o core loop ou a economia e têm mais de uma leitura, perguntar antes (AskUserQuestion) — ele responde rápido e com especificações claras.
