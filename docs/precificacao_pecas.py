"""Precificação das peças e armas (valor de venda), por tier.

Preço do tier t = Base × Crescimento^(t-1), arredondado para 2 algarismos.
Restrições conferidas aqui:
  1. Girar não pode dar lucro: o valor médio de um giro (vendendo tudo) fica abaixo do custo do
     giro mesmo com a sorte máxima de hoje (×4 do upgrade × 1,15 da vitória no PvP ≈ ×4,6) e
     ainda abaixo com um evento global de sorte ×2 em cima disso (≈ ×9,2).
  2. Fundir vale a pena: 3 peças de um tier valem menos que 1 do tier seguinte (Crescimento > 3).
Rode: python3 docs/precificacao_pecas.py
"""

BASE, GROWTH, ROLL_COST = 4, 3.5, 100
WEIGHTS = [60, 25, 10, 3.5, 1.1, 0.3, 0.08, 0.015, 0.005]
NAMES = ["Comum", "Incomum", "Raro", "Ultrarraro", "Épico", "Lendário", "Mítico", "Primordial", "Galáctico"]
OLD = [20 * 2.5**i for i in range(9)]


def nice(x):
    if x < 100:
        return round(x)
    digits = len(str(int(x))) - 2
    return round(x / 10**digits) * 10**digits


PRICES = [nice(BASE * GROWTH**i) for i in range(9)]


def odds(luck):
    w = [WEIGHTS[0]] + [x * luck for x in WEIGHTS[1:]]
    total = sum(w)
    return [x / total for x in w]


def ev(prices, luck):
    return sum(p * v for p, v in zip(odds(luck), prices))


if __name__ == "__main__":
    print(f"{'Tier':<11}{'Preço':>9}{'Antes':>9}{'Chance (sorte 1)':>18}{'Fundir 3→1':>13}")
    for i, name in enumerate(NAMES):
        chance = odds(1)[i]
        fuse = f"+{PRICES[i+1] / (3 * PRICES[i]) * 100 - 100:.0f}%" if i < 8 else "—"
        print(f"{name:<11}{'$'+format(PRICES[i], ','):>9}{'$'+format(round(OLD[i]), ','):>9}{'1 em '+format(round(1/chance), ','):>18}{fuse:>13}")
    print(f"\nValor médio de um giro de ${ROLL_COST} (vendendo tudo):")
    for luck in [1, 1.6, 2, 3, 4, 4.6, 6, 9.2, 25]:
        print(f"  sorte ×{luck:<4}  novo ${ev(PRICES, luck):6.1f}   antes ${ev(OLD, luck):6.1f}")
