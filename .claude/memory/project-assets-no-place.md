---
name: project-assets-no-place
description: Quais modelos/ícones vivem no place (fora do Rojo) e o que exige salvar o place
type: project
---

Rojo só sincroniza código. Ficam **dentro do place** (precisam de "Salvar no Roblox" depois de mudar):
- `ServerStorage.Assets`: `Robot_<Scrap|Industrial|Future>_<Head|Torso|ArmL|ArmR|LegL|LegR>` (atributo Offset); `Zombie_<Normal|Fast|Tank|Boss>_<Parte>` (Offset, Height); `Weapon_<Sword|Hammer|Rifle|Shield>_<Scrap|Industrial|Future>` (Rot, Length, GripFrac, GripUp, Bore); `Prop_*` (Core, ForgeBench, AssemblyStand, Tower, Car, Scrap...), `Tree_Pine`, `Tree_Oak`.
- `ReplicatedStorage.UiIcons`: ícones 3D dos cartões (KillValue, Luck, Grid, Rolls, Rebirth, Arrow).
- `ReplicatedStorage.ItemModels` é criado pelo servidor ao iniciar (cópia das malhas para os pedestais).
- Material generation do Assistente foi testada e descartada (os "quadradinhos" usam superfícies clássicas Inlet/Studs com material Plastic).

**Why:** perder o place sem salvar apaga modelos gerados por IA que não estão no GitHub.

**How to apply:** sempre que gerar/editar malhas ou ícones, salvar o place e citar no relatório. O código sempre tem fallback de blocos se um asset faltar.
