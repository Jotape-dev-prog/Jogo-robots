---
name: reference-studio-pela-nuvem
description: Como operar o Studio do usuário remotamente sem tropeçar (sync, testes, cliques)
type: reference
---

- **Enviar código:** copiar para `/mnt/user-data/outputs/Jogo/...` e `device_commit_files` com `force: true` para `E:\Jogo\...`. Rojo **não sincroniza durante o Play** → parar o teste antes. Conferir em Edit pelo **conteúdo** (`Source:find(...)`), não só pelo tamanho (já enganou com tamanho igual).
- **Abrir o Studio/Rojo:** se o place não estiver aberto, clicar em "Teste 1" na tela inicial e depois "Connect" do Rojo; aceitar o sync inicial. `computer_open_application` do Studio com o Studio já aberto **abre uma segunda janela** (tela inicial) — evitar; se acontecer, fechar só ela.
- **Acesso:** Roblox Studio em tier full; Explorador/PowerShell/Terminal só clique — **nunca digitar em terminal** nem contornar isso. Liberar o lock (`computer_release_lock`) ao terminar.
- **Testes no Play:** `execute_luau` com `require` cria **cópias novas** dos módulos (ex.: `DataService.Get` volta nil) → checar pelo que o jogo mostra (atributos, HUD, remotes `InvokeServer`). `user_mouse_input` usa coordenadas da GUI **sem** o inset do topo (AbsolutePosition direto).
- **IA de modelos:** `generate_mesh` só em Edit; lotes de ~6 jobs; a malha vem escalada para caber na caixa pedida e em orientação arbitrária → ajustar escala/rotação e salvar atributos.
- **Glifos:** "✔" em `TextScaled` dentro de BillboardGui apagou o texto inteiro → evitar símbolos nesses rótulos.
- **Commits:** terminar a mensagem com as linhas de atribuição que o sistema indicar na sessão.
