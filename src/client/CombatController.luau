--!strict
-- Ataque do avatar: clique esquerdo / tecla F / botão na tela (celular) / R2 (controle).
-- O cliente só manda a direção da mira; dano e acertos são calculados no servidor.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Items = require(ReplicatedStorage.Shared.Config.Items)
local Net = require(ReplicatedStorage.Shared.Net)
local State = require(script.Parent.State)
local Sound = require(script.Parent.SoundController)
local GridController = require(script.Parent.GridController)
local AnimationController = require(script.Parent.AnimationController)
local FxController = require(script.Parent.FxController)

local player = Players.LocalPlayer
local mouse = player:GetMouse()

local CombatController = {}

local busy = false
local localCooldownUntil = 0

local function rootPart(): BasePart?
	local character = player.Character
	return if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
end

local function aimDirection(root: BasePart): Vector3
	if UserInputService.MouseEnabled and not UserInputService.TouchEnabled then
		local target = mouse.Hit.Position
		local flat = Vector3.new(target.X - root.Position.X, 0, target.Z - root.Position.Z)
		if flat.Magnitude > 0.5 then
			return flat.Unit
		end
	end
	return root.CFrame.LookVector
end

-- Arma que o avatar está usando, pelo estado replicado (para o golpe aparecer na hora do clique,
-- sem esperar a resposta do servidor).
local function equippedWeapon(): Items.WeaponStats?
	local data = State.Data
	local parsed = if data then Items.Parse(data.AvatarWeapon) else nil
	return if parsed and parsed.Kind == "Weapon" then Items.Weapons[parsed.Type] else nil
end

-- Animação e efeito do golpe no próprio cliente.
local function playSwing(root: BasePart, dir: Vector3, pattern: string, range: number, angle: number)
	local variant = AnimationController.AvatarAttack(player, pattern, dir)
	local shoulder, reach = AnimationController.AvatarMuzzle(player)
	FxController.Swing(pattern, root.Position, dir, range, angle, variant, true, shoulder, reach)
end

local function attack()
	if busy or os.clock() < localCooldownUntil then
		return
	end
	local root = rootPart()
	if not root then
		return
	end
	busy = true
	local dir = aimDirection(root)
	-- o avatar vira para onde o golpe vai (o rifle e a espada apontam para o alvo)
	root.CFrame = CFrame.lookAt(root.Position, root.Position + dir)
	-- O golpe começa já; o servidor decide o dano e quem foi acertado.
	local weapon = equippedWeapon()
	if weapon then
		localCooldownUntil = os.clock() + weapon.Cooldown * 0.9
		playSwing(root, dir, weapon.Pattern, weapon.Range, weapon.Angle or 90)
		Sound.PlayAttack(weapon.Pattern, 0)
	end
	local ok, result = pcall(function()
		return Net.Function("Attack"):InvokeServer(dir)
	end)
	busy = false
	if ok and result and result.Ok then
		localCooldownUntil = math.max(localCooldownUntil, os.clock() + (result.Cooldown or 0.5) * 0.5)
		if not weapon then
			playSwing(root, dir, result.Pattern, result.Range, result.Angle or 90)
			Sound.PlayAttack(result.Pattern, result.Hits)
		elseif result.Hits > 0 and result.Pattern == "Circle" then
			Sound.Play("HeavyHit")
		end
	end
end

function CombatController.Start()
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then
			return
		end
		if input.KeyCode == Enum.KeyCode.F then
			task.spawn(attack)
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
			-- Clique sobre o grid/robôs da base é para posicionar, não para atacar.
			if not GridController.HitCell(input.Position) then
				task.spawn(attack)
			end
		end
	end)
	-- Botão na tela para celular e gatilho do controle.
	ContextActionService:BindAction("Atacar", function(_, state)
		if state == Enum.UserInputState.Begin then
			task.spawn(attack)
		end
		return Enum.ContextActionResult.Sink
	end, true, Enum.KeyCode.ButtonR2)
	ContextActionService:SetTitle("Atacar", "Atacar")
	ContextActionService:SetPosition("Atacar", UDim2.new(1, -110, 1, -170))
end

return CombatController
