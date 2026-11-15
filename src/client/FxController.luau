--!strict
-- Desenha os efeitos de combate:
--   Espada (Cone): rastro na lâmina + onda em meia-lua que corre até o fim do alcance
--   Martelo (Circle): pancada no chão (clarão, rachaduras, pedras, poeira) + onda de impacto
--   Rifle (Line): clarão, projétil, rastro, fumaça e cápsula
--   Zumbis: garras rasgando / pancada dos grandes, no instante que a animação acerta
--   Acertos: faíscas, estrela de impacto e o corpo de quem apanhou pisca
-- Os golpes dos robôs e dos outros jogadores chegam pelo FxEvent; o impacto espera a arma
-- chegar (AnimationController.ImpactDelay). Efeitos longe da câmera são ignorados, e há um limite
-- por lote para não pesar no celular.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local Sound = require(script.Parent.SoundController)
local AnimationController = require(script.Parent.AnimationController)

local MAX_DISTANCE = 160
local MAX_PER_BATCH = 25
local COLORS = {
	Cone = Color3.fromRGB(255, 230, 150),
	Circle = Color3.fromRGB(255, 170, 60),
	Line = Color3.fromRGB(120, 210, 255),
}

local FxController = {}

local folder: Folder
local sparkPart: Part
local sparkEmitter: ParticleEmitter
local flashes: { Highlight } = {}
local flashIndex = 0
local lastClawSound = 0

local function neon(size: Vector3, cframe: CFrame, color: Color3, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = size
	if shape then
		p.Shape = shape
	end
	p.CFrame = cframe
	p.Transparency = 0.25
	p.Parent = folder
	return p
end

local function fadeOut(p: BasePart, seconds: number, goal: { [string]: any }?)
	local props: { [string]: any } = goal or {}
	props.Transparency = 1
	local tween =
		TweenService:Create(p, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	tween:Play()
	tween.Completed:Once(function()
		p:Destroy()
	end)
end

-- Faíscas. As posições de acerto vêm no chão: sem `exact`, sobem para a altura do corpo.
local function sparks(position: Vector3, color: Color3, amount: number, exact: boolean?)
	sparkPart.CFrame = CFrame.new(if exact then position else position + Vector3.new(0, 2.5, 0))
	sparkEmitter.Color = ColorSequence.new(color)
	sparkEmitter:Emit(amount)
end

-- Estrela de impacto: lâminas cruzadas que abrem e somem num instante.
local function impactStar(position: Vector3, color: Color3, size: number)
	local spin = math.random() * math.pi
	for i = 0, 2 do
		local blade = neon(
			Vector3.new(size * 0.9, 0.14, 0.14),
			CFrame.new(position) * CFrame.Angles(0, spin, spin + i * math.pi / 3),
			color
		)
		blade.Transparency = 0.05
		fadeOut(blade, 0.16, { Size = Vector3.new(size * 2.6, 0.04, 0.04) })
	end
	local core =
		neon(Vector3.new(0.5, 0.5, 0.5) * size, CFrame.new(position), Color3.new(1, 1, 1), Enum.PartType.Ball)
	core.Transparency = 0.1
	fadeOut(core, 0.12, { Size = Vector3.new(1.3, 1.3, 1.3) * size })
end

-- Pedaços voando (pedra do chão, gosma de zumbi): partes soltas que caem com a gravidade.
local function debris(position: Vector3, count: number, color: Color3, material: Enum.Material, force: number)
	for _ = 1, count do
		local size = 0.2 + math.random() * 0.3
		local p = Instance.new("Part")
		p.Size = Vector3.new(size, size, size)
		p.Color = color
		p.Material = material
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.CFrame = CFrame.new(position + Vector3.new(math.random() - 0.5, 0.3, math.random() - 0.5))
			* CFrame.Angles(math.random() * 6, math.random() * 6, 0)
		p.Parent = folder
		local angle = math.random() * math.pi * 2
		local out = 4 + math.random() * 9
		p.AssemblyLinearVelocity =
			Vector3.new(math.cos(angle) * out, force * (0.7 + math.random() * 0.6), math.sin(angle) * out)
		p.AssemblyAngularVelocity = Vector3.new(math.random() * 12, math.random() * 12, math.random() * 12)
		Debris:AddItem(p, 0.75)
	end
end

-- O corpo de quem levou o golpe pisca (contorno cheio que some rápido).
local function flash(adornee: Instance)
	if #flashes == 0 then
		return
	end
	flashIndex = flashIndex % #flashes + 1
	local h = flashes[flashIndex]
	h.Adornee = adornee
	h.FillTransparency = 0.35
	local tween = TweenService:Create(h, TweenInfo.new(0.16), { FillTransparency = 1 })
	tween:Play()
	tween.Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed and h.Adornee == adornee then
			h.Adornee = nil
		end
	end)
end

local function stunMark(position: Vector3, seconds: number)
	local ring = neon(
		Vector3.new(0.2, 3, 3),
		CFrame.new(position + Vector3.new(0, 6, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color3.fromRGB(255, 230, 70),
		Enum.PartType.Cylinder
	)
	ring.Transparency = 0.4
	-- Gira enquanto o zumbi está atordoado.
	TweenService:Create(
		ring,
		TweenInfo.new(seconds, Enum.EasingStyle.Linear),
		{ CFrame = ring.CFrame * CFrame.Angles(math.rad(720), 0, 0) }
	):Play()
	task.delay(math.max(0, seconds - 0.25), function()
		fadeOut(ring, 0.25)
	end)
end

-- Nuvem de poeira/fumaça (partes neon desbotando para cima).
local function puff(position: Vector3, color: Color3, count: number, spread: number, rise: number)
	for _ = 1, count do
		local offset = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * spread
		local size = 0.6 + math.random() * 1.2
		local p =
			neon(Vector3.new(size, size, size), CFrame.new(position + offset), color, Enum.PartType.Ball)
		p.Material = Enum.Material.SmoothPlastic
		p.Transparency = 0.3
		fadeOut(p, 0.6 + math.random() * 0.4, {
			Size = Vector3.new(size, size, size) * 2.2,
			CFrame = CFrame.new(
				position + offset * 1.6 + Vector3.new(0, rise * (0.6 + math.random() * 0.6), 0)
			),
		})
	end
end

local function shake(intensity: number, seconds: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local started = os.clock()
	local connection
	connection = game:GetService("RunService").RenderStepped:Connect(function()
		local t = os.clock() - started
		if t > seconds then
			connection:Disconnect()
			return
		end
		local k = intensity * (1 - t / seconds)
		camera.CFrame = camera.CFrame
			* CFrame.Angles(math.rad((math.random() - 0.5) * k), math.rad((math.random() - 0.5) * k), 0)
	end)
end

-- Explosão de cor (raridade da roleta, rebirth, vitória): anel + faíscas + brilho.
function FxController.Burst(position: Vector3, color: Color3, scale: number?)
	local s = scale or 1
	local ring = neon(
		Vector3.new(0.3, 2, 2),
		CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90)),
		color,
		Enum.PartType.Cylinder
	)
	fadeOut(ring, 0.6, { Size = Vector3.new(0.3, 18 * s, 18 * s) })
	local ball =
		neon(Vector3.new(2, 2, 2), CFrame.new(position + Vector3.new(0, 2, 0)), color, Enum.PartType.Ball)
	fadeOut(ball, 0.45, { Size = Vector3.new(8, 8, 8) * s })
	sparks(position, color, math.floor(30 * s))
end

-- Explosão de cor em volta do próprio personagem.
function FxController.BurstAtPlayer(color: Color3, scale: number?)
	local character = localPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") :: BasePart? else nil
	if root and folder then
		FxController.Burst(root.Position - Vector3.new(0, 2.5, 0), color, scale)
	end
end

local function event(entry: any)
	local position: Vector3 = entry.o
	if entry.t == "k" then
		-- Zumbi derrotado: poeira + gosma verde
		puff(position + Vector3.new(0, 1, 0), Color3.fromRGB(120, 110, 95), 4, 2 * entry.z, 3)
		sparks(position, Color3.fromRGB(120, 230, 90), 10)
		debris(
			position + Vector3.new(0, 2 * entry.z, 0),
			math.min(8, 3 + math.floor(entry.z * 2)),
			Color3.fromRGB(95, 150, 70),
			Enum.Material.SmoothPlastic,
			16
		)
	elseif entry.t == "i" then
		-- Núcleo invadido: onda vermelha e tremor para o dono da base
		local ring = neon(
			Vector3.new(0.4, 4, 4),
			CFrame.new(position + Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90)),
			Color3.fromRGB(255, 60, 40),
			Enum.PartType.Cylinder
		)
		fadeOut(ring, 0.7, { Size = Vector3.new(0.4, 40, 40) })
		sparks(position + Vector3.new(0, 4, 0), Color3.fromRGB(255, 90, 40), 25)
		if entry.u == localPlayer.UserId then
			shake(1.6, 0.5)
		end
	elseif entry.t == "b" then
		-- Robô quebrado: estouro de faíscas e fumaça escura
		sparks(position + Vector3.new(0, 2, 0), Color3.fromRGB(255, 160, 60), 25)
		puff(position + Vector3.new(0, 2.5, 0), Color3.fromRGB(50, 48, 45), 6, 3, 6)
	end
end

-- Tiro de rifle: clarão em estrela e luz na boca do cano, projétil riscando até o fim do alcance,
-- rastro que some, fumaça e a cápsula saltando para o lado.
-- `shoulder` + `dir` × `reach` = boca do cano (rifle no ombro, apontado para o alvo).
function FxController.Shot(
	shoulder: Vector3,
	reach: number,
	direction: Vector3,
	range: number,
	color: Color3?
)
	if not folder then
		return
	end
	local flatDir = Vector3.new(direction.X, 0, direction.Z)
	local dir = if flatDir.Magnitude > 0.01 then flatDir.Unit else Vector3.zAxis
	local tint = color or COLORS.Line
	local muzzle = shoulder + dir * reach
	local aim = CFrame.lookAt(muzzle, muzzle + dir)
	local length = math.max(4, range - reach)

	-- Clarão: bola + duas lâminas cruzadas + luz rápida
	local flash = neon(Vector3.new(0.9, 0.9, 0.9), aim, Color3.fromRGB(255, 240, 190), Enum.PartType.Ball)
	fadeOut(flash, 0.09, { Size = Vector3.new(2.2, 2.2, 2.2) })
	for i = 0, 1 do
		local blade = neon(
			Vector3.new(2.6, 0.12, 0.5),
			aim * CFrame.new(0, 0, -0.4) * CFrame.Angles(0, 0, math.rad(45 + i * 90)),
			Color3.fromRGB(255, 220, 140)
		)
		fadeOut(blade, 0.08)
	end
	local cone = neon(Vector3.new(0.5, 0.5, 2.4), aim * CFrame.new(0, 0, -1.4), Color3.fromRGB(255, 230, 160))
	fadeOut(cone, 0.08, { Size = Vector3.new(0.1, 0.1, 3.4) })
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 220, 150)
	light.Range = 14
	light.Brightness = 4
	light.Parent = flash

	-- Rastro fino que fica um instante + projétil brilhante que corre até o fim
	local trail = neon(Vector3.new(0.08, 0.08, length), aim * CFrame.new(0, 0, -length / 2), tint)
	trail.Transparency = 0.55
	fadeOut(trail, 0.22)
	local bullet = neon(Vector3.new(0.22, 0.22, 5), aim * CFrame.new(0, 0, -2.5), Color3.new(1, 1, 1))
	bullet.Transparency = 0
	local fly = TweenService:Create(
		bullet,
		TweenInfo.new(math.clamp(length / 380, 0.05, 0.16), Enum.EasingStyle.Linear),
		{ CFrame = aim * CFrame.new(0, 0, -(length - 2.5)) }
	)
	fly:Play()
	fly.Completed:Once(function()
		bullet:Destroy()
	end)

	-- Fumaça na boca do cano: dois fiapos pequenos que sobem
	for _ = 1, 2 do
		local size = 0.25 + math.random() * 0.2
		local wisp = neon(
			Vector3.new(size, size, size),
			CFrame.new(muzzle + dir * 0.3),
			Color3.fromRGB(205, 205, 210),
			Enum.PartType.Ball
		)
		wisp.Material = Enum.Material.SmoothPlastic
		wisp.Transparency = 0.45
		fadeOut(wisp, 0.35 + math.random() * 0.2, {
			Size = Vector3.new(size, size, size) * 2.4,
			CFrame = CFrame.new(
				muzzle + dir * (0.6 + math.random() * 0.5) + Vector3.new(0, 0.5 + math.random() * 0.5, 0)
			),
		})
	end

	-- Cápsula saltando para a direita e caindo
	local shell = neon(
		Vector3.new(0.14, 0.14, 0.4),
		aim * CFrame.new(0.3, 0.1, reach * 0.6),
		Color3.fromRGB(230, 180, 70)
	)
	shell.Material = Enum.Material.Metal
	shell.Transparency = 0
	local side = aim.RightVector * (1.6 + math.random()) + Vector3.new(0, 1.2, 0)
	local up = TweenService:Create(
		shell,
		TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ CFrame = (shell.CFrame + side) * CFrame.Angles(2, 1, 0) }
	)
	up:Play()
	up.Completed:Once(function()
		local fall =
			TweenService:Create(shell, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				CFrame = (shell.CFrame + side * 0.5 - Vector3.new(0, 3.4, 0)) * CFrame.Angles(3, 2, 1),
				Transparency = 1,
			})
		fall:Play()
		fall.Completed:Once(function()
			shell:Destroy()
		end)
	end)
end

-- Distância do personagem local até um ponto (para o tremor da câmera).
local function distanceToPlayer(position: Vector3): number
	local character = localPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then (root.Position - position).Magnitude else math.huge
end

-- Corte da espada: onda em meia-lua que nasce na lâmina e corre até o fim do alcance.
-- variant: 0 = direita→esquerda, 1 = esquerda→direita, 2 = de cima para baixo.
local function slash(
	center: Vector3,
	dir: Vector3,
	range: number,
	angle: number,
	variant: number,
	color: Color3
)
	local base = CFrame.lookAt(center, center + dir)
	local r1 = range * 0.92
	if variant == 2 then
		-- golpe de cima: meia-lua em pé que voa para a frente rente ao chão
		local count = 7
		local r0 = 3.4
		local from, to = 0.85, -0.55
		local length = 2 * r0 * math.tan(math.abs(to - from) / (count - 1) / 2) * 1.1
		local travel = CFrame.new(0, 0, -(r1 - r0))
		for i = 0, count - 1 do
			local a = from + (to - from) * (i / (count - 1))
			task.delay(i * 0.012, function()
				local at = CFrame.Angles(a, 0, 0) * CFrame.new(0, 0, -r0)
				local seg = neon(Vector3.new(0.1, length, 0.6), base * at, color)
				seg.Transparency = 0.15
				fadeOut(seg, 0.24, { CFrame = base * travel * at, Size = Vector3.new(0.05, length, 0.15) })
			end)
		end
		return
	end
	local count = 9
	local r0 = math.min(5.5, range * 0.45)
	local half = math.rad((if angle > 0 then angle else 90) / 2)
	local from, to = -half, half
	if variant == 1 then
		from, to = half, -half
	end
	local length = 2 * r0 * math.tan(math.abs(to - from) / (count - 1) / 2) * 1.1
	local grow = r1 / r0
	for i = 0, count - 1 do
		local a = from + (to - from) * (i / (count - 1))
		task.delay(i * 0.011, function()
			local turn = CFrame.Angles(0, -a, 0)
			local seg = neon(Vector3.new(length, 0.1, 0.6), base * turn * CFrame.new(0, 0, -r0), color)
			seg.Transparency = 0.15
			fadeOut(seg, 0.24, {
				CFrame = base * turn * CFrame.new(0, 0, -r1),
				Size = Vector3.new(length * grow, 0.05, 0.15),
			})
		end)
	end
end

-- Onda de choque: anel (vazado) de segmentos que abre no chão.
local function shockwave(center: Vector3, r0: number, r1: number, color: Color3, seconds: number)
	local count = 16
	local chord = 2 * math.tan(math.pi / count) * 1.05
	local base = CFrame.new(center)
	for i = 1, count do
		local turn = CFrame.Angles(0, (i / count) * math.pi * 2, 0)
		local seg = neon(Vector3.new(r0 * chord, 0.5, 0.45), base * turn * CFrame.new(0, 0, -r0), color)
		seg.Transparency = 0.15
		fadeOut(seg, seconds, {
			CFrame = base * turn * CFrame.new(0, -0.15, -r1),
			Size = Vector3.new(r1 * chord, 0.12, 0.2),
		})
	end
end

-- Pancada do martelo: clarão e rachaduras onde a cabeça bate, pedras e poeira subindo, e a
-- onda de impacto abrindo em volta de quem bateu (é a área que acerta).
local function slam(center: Vector3, contact: Vector3, range: number, color: Color3)
	local flat = CFrame.new(contact) * CFrame.Angles(0, 0, math.rad(90))
	local disc = neon(Vector3.new(0.25, 3, 3), flat, Color3.fromRGB(255, 240, 200), Enum.PartType.Cylinder)
	disc.Transparency = 0.1
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 13
	light.Brightness = 2.2
	light.Parent = disc
	fadeOut(disc, 0.18, { Size = Vector3.new(0.1, 6.5, 6.5) })
	for i = 1, 6 do
		local a = (i / 6) * math.pi * 2 + math.random() * 0.6
		local len = 2.5 + math.random() * 2.5
		local crack = neon(
			Vector3.new(0.14, 0.06, len),
			CFrame.new(contact) * CFrame.Angles(0, a, 0) * CFrame.new(0, 0.05, -len / 2 - 0.4),
			color
		)
		crack.Transparency = 0.1
		fadeOut(crack, 0.5)
	end
	-- a onda mostra a área do golpe: anel abrindo + um disco bem fraco por baixo
	shockwave(center, 1.5, range, color, 0.36)
	local area = neon(
		Vector3.new(0.1, 3, 3),
		CFrame.new(center) * CFrame.Angles(0, 0, math.rad(90)),
		color,
		Enum.PartType.Cylinder
	)
	area.Transparency = 0.8
	fadeOut(area, 0.3, { Size = Vector3.new(0.05, range * 2, range * 2) })
	puff(contact + Vector3.new(0, 0.6, 0), Color3.fromRGB(150, 135, 110), 6, 5, 2.5)
	debris(contact, 7, Color3.fromRGB(110, 100, 90), Enum.Material.Slate, 24)
	sparks(contact + Vector3.new(0, 0.5, 0), color, 14, true)
	local d = distanceToPlayer(contact)
	if d < 45 then
		shake(0.9 * (1 - d / 45), 0.25)
	end
end

-- Efeito do golpe de uma arma (sem os acertos). `avatar`: a origem é o meio do corpo do jogador;
-- nos robôs a origem é o chão. shoulder/reach: boca do cano do rifle.
function FxController.Swing(
	pattern: string,
	origin: Vector3,
	direction: Vector3,
	range: number,
	angle: number,
	variant: number,
	avatar: boolean,
	shoulder: Vector3?,
	reach: number
)
	if not folder then
		return
	end
	local flatDir = Vector3.new(direction.X, 0, direction.Z)
	local dir = if flatDir.Magnitude > 0.01 then flatDir.Unit else Vector3.zAxis
	local color = COLORS[pattern] or COLORS.Cone
	local delay = AnimationController.ImpactDelay[pattern] or 0
	if pattern == "Line" then
		FxController.Shot(shoulder or (origin + Vector3.new(0, 2.6, 0)), reach, dir, range, color)
	elseif pattern == "Circle" then
		local ground = if avatar then origin - Vector3.new(0, 2.8, 0) else origin + Vector3.new(0, 0.3, 0)
		task.delay(delay, slam, ground, ground + dir * (if avatar then 3.4 else 5.2), range, color)
	else
		local center = origin + Vector3.new(0, if avatar then 0.5 else 4.2, 0)
		task.delay(math.max(0, delay - 0.06), slash, center, dir, range, angle, variant, color)
	end
end

-- O golpe chegou em alguém: faíscas, estrela, o zumbi dá um tranco e pisca.
local function impact(hit: Vector3, color: Color3, heavy: boolean, stun: number?)
	sparks(hit, color, 8)
	impactStar(hit + Vector3.new(0, 2.6, 0), color, if heavy then 2.1 else 1.4)
	local root = AnimationController.HitZombie(hit)
	if root then
		flash(root)
	end
	if stun then
		stunMark(hit, stun)
	end
end

-- Zumbi acertou o robô (o instante vem da animação, no cliente).
local function zombieStrike(_root: BasePart, kind: string, hit: Vector3, facing: CFrame, scale: number)
	local now = os.clock()
	if kind == "Tank" or kind == "Boss" then
		-- pancada dos grandes: poeira, pedras e uma onda curta no chão
		local ground = Vector3.new(hit.X, hit.Y - 0.62 * 5 * scale + 0.4, hit.Z)
		shockwave(ground, 1, 3.6 * scale, Color3.fromRGB(230, 90, 60), 0.3)
		puff(ground + Vector3.new(0, 0.5, 0), Color3.fromRGB(140, 125, 105), 3, 2.5 * scale, 2)
		debris(ground, 4, Color3.fromRGB(110, 100, 90), Enum.Material.Slate, 18)
		impactStar(hit, Color3.fromRGB(255, 190, 120), 1.5 * scale)
		sparks(hit, Color3.fromRGB(255, 170, 80), 12, true)
		if now - lastClawSound > 0.2 then
			lastClawSound = now
			Sound.PlayAt("HeavyHit", hit)
		end
		if kind == "Boss" then
			local d = distanceToPlayer(hit)
			if d < 50 then
				shake(1.1 * (1 - d / 50), 0.3)
			end
		end
		return
	end
	-- garras: três riscos paralelos rasgando na diagonal + faíscas do metal
	local tilt = (if math.random() < 0.5 then -1 else 1) * (0.5 + math.random() * 0.3)
	local length = 2.3 * scale
	for i = -1, 1 do
		local at = facing * CFrame.Angles(0, 0, tilt) * CFrame.new(i * 0.38 * scale, 0.35 * length, 0)
		local streak = neon(Vector3.new(0.1, length * 0.5, 0.1), at, Color3.fromRGB(255, 245, 225))
		streak.Transparency = 0.05
		fadeOut(streak, 0.2, {
			CFrame = at * CFrame.new(0, -0.6 * length, 0),
			Size = Vector3.new(0.04, length * 1.25, 0.04),
		})
	end
	sparks(hit, Color3.fromRGB(255, 180, 90), 6, true)
	if now - lastClawSound > 0.22 then
		lastClawSound = now
		Sound.PlayAt("Swing", hit)
	end
end

local function draw(entry: any)
	if entry.t then
		event(entry)
		return
	end
	local origin: Vector3 = entry.o
	local dir: Vector3 = if entry.d.Magnitude > 0.01 then entry.d.Unit else Vector3.zAxis
	local color = COLORS[entry.p] or COLORS.Cone
	local own = entry.u == localPlayer.UserId -- o próprio golpe já foi desenhado na hora pelo CombatController

	-- Animação do golpe: robô que está na origem, ou o avatar de outro jogador.
	-- Para o rifle, a animação devolve o ombro e o alcance do cano (de onde sai o tiro).
	local shoulder: Vector3?, reach, variant = nil, 0, 0
	if entry.u == 0 then
		shoulder, reach, variant = AnimationController.RobotAttack(origin, entry.p)
	elseif not own then
		local attacker = Players:GetPlayerByUserId(entry.u)
		if attacker then
			variant = AnimationController.AvatarAttack(attacker, entry.p, dir)
			shoulder, reach = AnimationController.AvatarMuzzle(attacker)
		end
	end

	local delay = AnimationController.ImpactDelay[entry.p] or 0
	if not own then
		-- Som 3D (robôs e outros jogadores): o zunido sai com o golpe, a pancada no impacto.
		if entry.p == "Circle" then
			task.delay(delay, Sound.PlayAt, "HeavyHit", origin)
		else
			Sound.PlayAt(if entry.p == "Line" then "Shot" else "Swing", origin)
		end
		FxController.Swing(
			entry.p,
			origin,
			dir,
			entry.r,
			entry.a or 90,
			variant,
			entry.u ~= 0,
			shoulder,
			reach
		)
	end

	-- Acertos: esperam a arma chegar.
	local hits: { Vector3 } = entry.h
	if #hits > 0 then
		local heavy, stun = entry.p == "Circle", entry.s
		task.delay(delay, function()
			for _, hit in hits do
				impact(hit, color, heavy, stun)
			end
		end)
	end
end

function FxController.Start()
	folder = Instance.new("Folder")
	folder.Name = "CombatFx"
	folder.Parent = Workspace

	sparkPart = Instance.new("Part")
	sparkPart.Anchored = true
	sparkPart.CanCollide = false
	sparkPart.CanQuery = false
	sparkPart.Transparency = 1
	sparkPart.Size = Vector3.new(0.2, 0.2, 0.2)
	sparkPart.Parent = folder
	sparkEmitter = Instance.new("ParticleEmitter")
	sparkEmitter.Enabled = false
	sparkEmitter.LightEmission = 1
	sparkEmitter.Lifetime = NumberRange.new(0.2, 0.4)
	sparkEmitter.Speed = NumberRange.new(8, 16)
	sparkEmitter.SpreadAngle = Vector2.new(180, 180)
	sparkEmitter.Drag = 4
	sparkEmitter.Size =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	sparkEmitter.Parent = sparkPart

	-- Contornos reutilizados para piscar quem levou golpe (o Roblox limita quantos existem).
	for _ = 1, 6 do
		local h = Instance.new("Highlight")
		h.FillColor = Color3.new(1, 1, 1)
		h.FillTransparency = 1
		h.OutlineTransparency = 1
		h.DepthMode = Enum.HighlightDepthMode.Occluded
		h.Parent = folder
		table.insert(flashes, h)
	end
	AnimationController.OnZombieStrike = zombieStrike

	local remote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("FxEvent") :: RemoteEvent
	remote.OnClientEvent:Connect(function(batch: { any })
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local eye = camera.CFrame.Position
		local drawn = 0
		for _, entry in batch do
			if drawn >= MAX_PER_BATCH then
				break
			end
			if
				typeof(entry) == "table"
				and typeof(entry.o) == "Vector3"
				and (entry.o - eye).Magnitude < MAX_DISTANCE
			then
				drawn += 1
				draw(entry)
			end
		end
	end)
end

return FxController
