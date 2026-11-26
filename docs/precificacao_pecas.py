"""Precificação das peças e armas (preço de COMPRA nos pedestais da roleta), por tier.

Como funciona a roleta: o giro é grátis (recarga curta) e põe itens nos pedestais, cada um com o
preço do seu tier; o jogador compra os que quiser e eles ficam lá até o próximo giro.
Venda = 60% do preço de compra.

Preço do tier t = Base × Crescimento^(t-1), arredondado para 2 algarismos.

Referência para não mudar o ritmo do jogo: antes, cada giro custava $100 e dava um item; em média
isso dava 6,05 "Comuns equivalentes" (1 Comum = 1, 1 Incomum = 3 Comuns pela forja...) por giro,
ou seja ~$16,5 por Comum equivalente. Os preços novos ficam nessa faixa.

Crescimento < 3: os tiers altos custam menos por Comum equivalente que fundir Comuns, então ver
um item raro no pedestal é uma boa oportunidade (a sorte continua valendo). Fundir continua sendo
o caminho principal porque os raros quase não aparecem.

Sem lucro infinito: comprar e vender perde 40%; comprar 3, fundir e vender também perde.
Rode: python3 docs/precificacao_pecas.py
"""

BASE, GROWTH, SELL_RATIO = 25, 2.8, 0.6
WEIGHTS = [60, 25, 10, 3.5, 1.1, 0.3, 0.08, 0.015, 0.005]
NAMES = ["Comum", "Incomum", "Raro", "Ultrarraro", "Épico", "Lendário", "Mítico", "Primordial", "Galáctico"]
OLD_ROLL_COST = 100


def nice(x):
    if x < 100:
        return round(x)
    digits = len(str(int(x))) - 2
    return round(x / 10**digits) * 10**digits


PRICES = [nice(BASE * GROWTH**i) for i in range(9)]
SELL = [nice(p * SELL_RATIO) for p in PRICES]


def odds(luck):
    w = [WEIGHTS[0]] + [x * luck for x in WEIGHTS[1:]]
    total = sum(w)
    return [x / total for x in w]


if __name__ == "__main__":
    o = odds(1)
    old_ce = OLD_ROLL_COST / sum(p * 3**i for i, p in enumerate(o))
    print(f"Antes: ~${old_ce:.1f} por Comum equivalente (giro de ${OLD_ROLL_COST} + forja)\n")
    print(f"{'Tier':<11}{'Compra':>9}{'Venda':>9}{'$/Comum eq.':>13}{'Aparece':>16}{'Fundir 3 sai':>14}")
    for i, name in enumerate(NAMES):
        per_ce = PRICES[i] / 3**i
        fuse = f"${3 * PRICES[i - 1]:,}" if i else "—"
        print(f"{name:<11}{'$'+format(PRICES[i], ','):>9}{'$'+format(SELL[i], ','):>9}{per_ce:>13.1f}{'1 em '+format(round(1/o[i]), ','):>16}{fuse:>14}")
    print("\nArbitragem (deve ser sempre prejuízo):")
    for i in range(8):
        cost = 3 * PRICES[i]
        back = SELL[i + 1]
        print(f"  comprar 3 {NAMES[i]:<10} ${cost:>8,} → fundir e vender ${back:>8,}  ({back / cost * 100 - 100:+.0f}%)")
