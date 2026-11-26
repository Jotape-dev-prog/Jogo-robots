---
name: project-economia
description: Números atuais da economia (roleta, preços, upgrades, rebirth, fábrica) e por quê
type: project
---

Tudo em `src/shared/Config/Economy.luau` (contas em `docs/precificacao_pecas.py`).

- **Roleta:** giro grátis; `RollSpinSeconds = 1.15` + `RollAgainAfter = 0.5`. Itens por giro = upgrade "Giros por Vez" (1 → 5). 80% peças / 20% armas. Sorte multiplica os tiers acima de Comum (limite ×25).
- **Preço de compra** do tier t = $25 × 2,8^(t−1), arredondado: $25, $70, $200, $550, $1.5K, $4.3K, $12K, $34K, $94K. **Venda = 60%**.
- **Por quê:** fica perto do custo antigo (giro de $100 + forja ≈ $16,5 por Comum equivalente); crescimento < 3 faz um raro no pedestal valer mais que fundir comuns; comprar e revender (ou comprar 3, fundir e vender) sempre perde ~40% → sem dinheiro infinito.
- **Forja:** 3 iguais → 1 do tier acima, grátis; Auto-Fundir age após cada compra. Auto-Vender não é mais usado pela roleta.
- **Upgrades:** Valor por Abate (+10%/nível, 50 níveis), Sorte (+0,1/nível, 30), Vagas de Robô (colunas 2→7), Giros por Vez (1→5). Custo = Base × Growth^nível.
- **Rebirth:** horda 20 (+10 por rebirth) e $20K (×4); dá dinheiro ×(1 + 0,5 × rebirths) e giros grátis com sorte ×3 (itens direto, sem comprar).
- **Fábrica:** linha n custa 500 × 3^(n−1); andares ×1/×4/×16; pesos do trabalhador Torso 0,3 / Braços 0,25 / Pernas 0,15 / Cabeça 0,1.
- **Atributos** (HP/dano) usam outra escala: `Rarity.Multiplier` = 2,5^(t−1) — separada do preço.

**How to apply:** ao mexer em economia, rodar o script de docs, conferir que giro/compra não geram lucro infinito e atualizar a página "Balanceamento da Economia" no Notion.
