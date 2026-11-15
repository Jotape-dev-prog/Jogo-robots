--!strict
-- Animações procedurais (só no cliente, sem custo de rede):
--   • Robôs (tag "RobotRig"): o servidor monta tronco, braços, pernas e cabeça em juntas Motor6D
--     (raiz → tronco → braços/cabeça; pernas na raiz) e só move a raiz. Aqui cada cliente anima:
--     andar com o corpo balançando, respirar parado, golpes em três tempos (antecipação, golpe,
--     recuperação) com o tronco girando junto, mira e coice do rifle, e o tranco ao levar dano.
--   • Zumbis (tag "ZombieRig"): mesmas juntas. Andam arrastando a perna; quando o servidor marca
--     "Atk" entram num ciclo de bote (recua, avança e crava as garras) — o instante do golpe é
--     decidido aqui e avisa o FxController. Também: tonto ("Stun"), tombo da morte ("Dead"),
--     tranco ao levar golpe e a saída do chão ao nascer.
--   • Avatares: golpe do braço direito e giro da cintura por cima da animação padrão.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MAX_DISTANCE = 170
local ATTACK_SECONDS = { Cone = 0.6, Circle = 0.9, Line = 1.5 }
-- Quanto tempo depois do começo do golpe a arma acerta (os efeitos de impacto esperam isto).
local IMPACT_DELAY = { Cone = 0.2, Circle = 0.38, Line = 0 }
local AIM_HOLD = 1.5 -- o robô fica com o rifle no ombro por este tempo depois de cada tiro
local AVATAR_AIM = 1.45 -- braço quase na horizontal: a mira do rifle fica na altura dos olhos
local FLINCH_SECONDS = 0.32
local SPAWN_SECONDS = 0.55
local DEATH_FALL = 0.5
local DEATH_FADE = 0.35

type Rig = {
	Root: BasePart,
	Joints: { [string]: Motor6D },
	Last: Vector3,
	Speed: number,
	Move: number, -- 0 = parado, 1 = andando (mistura suave entre os dois)
	Phase: number,
	Seed: number,
	Worker: boolean,
	Zombie: boolean,
	Kind: string, -- tipo do zumbi (Normal, Fast, Tank, Boss)
	Height: number,
	AttackStart: number,
	AttackPattern: string,
	Combo: number, -- golpes seguidos da espada alternam: corte, revés, golpe de cima
	Weapon: Motor6D?, -- junta braço → arma
	Rifle: boolean,
	Melee: string, -- "Sword" | "Hammer" | ""
	WeaponLength: number, -- da empunhadura até a ponta
	Trail: Trail?, -- rastro da lâmina / do martelo
	Aim: number, -- 0 = rifle em porte baixo, 1 = no ombro, mirando
	AimUntil: number,
	AimAngle: number, -- quanto o braço sobe para a mira ficar na altura dos olhos
	HandDown: number, -- do ombro até a mão, com o braço solto
	HandForward: number, -- quanto a mão fica à frente do eixo do braço
	BoreUp: number, -- altura do cano acima da mão
	FlinchAt: number,
	-- zumbis
	Atk: boolean,
	AtkWeight: number,
	Cycle: number, -- tempo dentro do ciclo de bote
	Struck: number, -- índice do último bote que já acertou
	Stun: boolean,
	StunWeight: number,
	DeadAt: number,
	BornAt: number,
	Fade: number,
}

-- (raiz do zumbi, tipo, ponto do golpe, para onde ele olha, escala)
type ZombieStrike = (BasePart, string, Vector3, CFrame, number) -> ()

local AnimationController = {}
AnimationController.ImpactDelay = IMPACT_DELAY
-- O FxController liga aqui para desenhar as garras/pancada no instante em que o zumbi acerta.
AnimationController.OnZombieStrike = nil :: ZombieStrike?

local rigs: { [Instance]: Rig } = {}
-- Só no Studio, para conferir poses: com o atributo "AnimScrub" (segundos) no Workspace, todos os
-- golpes ficam congelados nesse instante; "AnimCombo" escolhe a variação do golpe da espada.
local IS_STUDIO = RunService:IsStudio()
local scrub: number? = nil
local scrubCombo: number? = nil
-- Avatares novos usam AnimationConstraint nas juntas; os antigos, Motor6D. Os dois têm Transform.
type Joint = Motor6D | AnimationConstraint
type AvatarAttack = { Start: number, Pattern: string, Dir: Vector3?, Held: boolean, Combo: number }
local avatarAttacks: { [Model]: AvatarAttack } = {}
local avatarCombos: { [Player]: number } = {}

local function jointOf(parent: Instance?, name: string): Joint?
	local found = if parent then parent:FindFirstChild(name) else nil
	if found and (found:IsA("Motor6D") or found:IsA("AnimationConstraint")) then
		return (found :: any) :: Joint
	end
	return nil
end

local function smooth(x: number): number
	local c = math.clamp(x, 0, 1)
	return c * c * (3 - 2 * c)
end

local function easeOut(x: number): number
	local c = 1 - math.clamp(x, 0, 1)
	return 1 - c * c * c
end

--------------------------------------------------------------------------------
-- Golpes corpo a corpo: poses-chave (robôs e avatares usam as mesmas)
--------------------------------------------------------------------------------
-- Cada pose: { braço sobe, braço gira (+ = para a esquerda), lâmina (+ = ponta para cima),
--              giro do tronco, inclinar para a frente, passo (1 = avança), outro braço, subir }
type Pose = { number }
type Move = { W: Pose, S: Pose, F: Pose } -- antecipação, golpe, final do movimento

local SWORD: { Move } = {
	{ -- corte da direita para a esquerda
		W = { 1.3, -0.95, -1.0, -0.45, -0.05, -0.25, 0.3, 0.03 },
		S = { 1.2, 0.75, -1.3, 0.45, 0.2, 1, -0.5, -0.12 },
		F = { 1.05, 0.95, -1.25, 0.55, 0.22, 0.9, -0.4, -0.1 },
	},
	{ -- revés, da esquerda para a direita
		W = { 1.25, 0.85, -1.15, 0.45, -0.03, -0.2, -0.2, 0.03 },
		S = { 1.2, -0.9, -1.25, -0.45, 0.2, 1, 0.5, -0.12 },
		F = { 1.05, -1.1, -1.2, -0.55, 0.22, 0.9, 0.4, -0.1 },
	},
	{ -- golpe de cima para baixo
		W = { 2.75, -0.1, 0.35, -0.1, -0.2, -0.25, 0.4, 0.1 },
		S = { 0.75, 0.05, -0.95, 0.1, 0.27, 1, -0.4, -0.16 },
		F = { 0.55, 0.05, -0.9, 0.1, 0.3, 0.9, -0.3, -0.14 },
	},
}
-- Martelo: ergue acima da cabeça, o corpo estica para trás e desce com tudo até o chão.
local HAMMER: Move = {
	W = { 2.7, -0.1, 0.45, 0, -0.28, -0.3, 1.0, 0.12 },
	S = { 1.35, 0, -1.5, 0, 0.46, 1, 0.35, -0.3 },
	F = { 1.3, 0, -1.45, 0, 0.42, 1, 0.4, -0.24 },
}
-- { fim da antecipação, impacto, fim da pausa do impacto, fim do golpe }
local SWORD_TIMES = { 0.13, 0.24, 0.36, ATTACK_SECONDS.Cone }
local HAMMER_TIMES = { 0.26, 0.38, 0.52, ATTACK_SECONDS.Circle }

local pose: Pose = table.create(8, 0)
local rest: Pose = table.create(8, 0)

-- Preenche `pose` com o golpe no instante `tau` (segundos), partindo e voltando para `rest`.
-- Devolve se o rastro da arma deve estar ligado.
local function meleePose(hammer: boolean, combo: number, tau: number): boolean
	local move = if hammer then HAMMER else SWORD[combo % #SWORD + 1]
	local times = if hammer then HAMMER_TIMES else SWORD_TIMES
	local a: Pose, b: Pose, k: number
	if tau < times[1] then
		a, b, k = rest, move.W, easeOut(tau / times[1])
	elseif tau < times[2] then
		local x = (tau - times[1]) / (times[2] - times[1])
		a, b, k = move.W, move.S, x * x -- acelera até o impacto
	elseif tau < times[3] then
		a, b, k = move.S, move.F, easeOut((tau - times[2]) / (times[3] - times[2]))
	else
		a, b, k = move.F, rest, smooth((tau - times[3]) / (times[4] - times[3]))
	end
	for i = 1, 8 do
		pose[i] = a[i] + (b[i] - a[i]) * k
	end
	return tau >= times[1] - 0.03 and tau < times[3]
end

local function makeTrail(grip: BasePart, length: number, hammer: boolean): Trail
	local light = grip:FindFirstChild("RarityGlow")
	local color = if light and light:IsA("PointLight")
		then light.Color
		elseif hammer then Color3.fromRGB(255, 170, 70)
		else Color3.fromRGB(255, 235, 170)
	-- só a ponta deixa rastro (um rastro da lâmina inteira vira um lençol branco na tela)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0, -length * (if hammer then 0.72 else 0.5))
	a0.Parent = grip
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, 0, -length)
	a1.Parent = grip
	local trail = Instance.new("Trail")
	trail.Name = "SwingTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.13
	trail.MinLength = 0.05
	trail.LightEmission = 0.6
	trail.LightInfluence = 0
	trail.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	trail.Transparency =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) })
	trail.WidthScale =
		NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.15) })
	trail.Enabled = false
	trail.Parent = grip
	return trail
end

--------------------------------------------------------------------------------
-- Registro dos bonecos
--------------------------------------------------------------------------------

local function track(model: Instance)
	-- Robô: Model com a raiz "Root". Zumbi: a própria peça marcada é a raiz.
	local root: Instance? = model
	if model:IsA("Model") then
		root = model.PrimaryPart or model:WaitForChild("Root", 5)
	end
	if not root or not root:IsA("BasePart") then
		return
	end
	-- As juntas chegam um instante depois da raiz pela rede. Nos zumbis a peça e a junta têm o
	-- mesmo nome e o mesmo pai, então procura pela classe e não só pelo nome.
	local joints: { [string]: Motor6D } = {}
	local wanted = { "Torso", "ArmL", "ArmR", "LegL", "LegR", "Head" }
	local deadline = os.clock() + 2
	repeat
		local found = 0
		for _, child in root:GetChildren() do
			if child:IsA("Motor6D") and table.find(wanted, child.Name) then
				joints[child.Name] = child
				found += 1
			end
		end
		if found >= #wanted then
			break
		end
		task.wait(0.1)
	until os.clock() > deadline or not root.Parent
	local weaponJoint: Motor6D? = nil
	local rifle, weaponLength = false, 3
	local aimAngle, handDown, handForward, boreUp, melee = 1.38, 2, 0, 0.2, ""
	local trail: Trail? = nil
	local weaponModel = model:FindFirstChild("Weapon")
	if weaponModel then
		local joint = root:WaitForChild("Weapon", 3)
		local gripPart = weaponModel:WaitForChild("Grip", 3)
		if joint and joint:IsA("Motor6D") then
			weaponJoint = joint
		end
		if gripPart and gripPart:IsA("BasePart") then
			local weaponType = gripPart:GetAttribute("Type")
			rifle = weaponType == "Rifle"
			melee = if rifle or typeof(weaponType) ~= "string" then "" else weaponType
			local length = gripPart:GetAttribute("Length")
			weaponLength = if typeof(length) == "number" then length else 3
			if melee ~= "" then
				trail = makeTrail(gripPart, weaponLength, melee == "Hammer")
			end
			local bore, sight = gripPart:GetAttribute("BoreUp"), gripPart:GetAttribute("SightUp")
			boreUp = if typeof(bore) == "number" then bore else 0.2
			-- Mira na altura dos olhos: o braço sobe só o bastante para a luneta alinhar com a
			-- cabeça (robôs de ombro alto levantam menos, senão o rifle passa por cima da cabeça).
			local arm, head = joints.ArmR, joints.Head
			if rifle and weaponJoint and arm and head and head.Part1 then
				-- mão em relação ao ombro com o braço solto: handDown para baixo, handForward à frente
				local offset = arm.C1.Position - weaponJoint.C0.Position
				handDown, handForward = math.max(0.5, offset.Y), offset.Z
				local reach = math.sqrt(handDown * handDown + handForward * handForward)
				local eyes = head.C0.Position.Y + head.Part1.Size.Y * 0.5
				local sightUp = if typeof(sight) == "number" then sight else 0.45
				-- altura da mão com o braço em θ: -handDown·cos θ + handForward·sin θ
				local target = math.clamp((eyes - sightUp - arm.C0.Position.Y) / reach, -1, 1)
				aimAngle = math.clamp(math.atan2(handDown, handForward) + math.asin(target), 0.8, 1.6)
			end
		end
	end
	local zombie = model:HasTag("ZombieRig")
	local now = os.clock()
	local rig: Rig = {
		Root = root,
		Joints = joints,
		Last = root.Position,
		Speed = 0,
		Move = 0,
		Phase = 0,
		Seed = math.random() * 10,
		Worker = model:GetAttribute("Worker") == true,
		Zombie = zombie,
		Kind = root.Name,
		Height = root.Size.Y,
		AttackStart = -10,
		AttackPattern = "Cone",
		Combo = math.random(0, 2),
		Weapon = weaponJoint,
		Rifle = rifle,
		Melee = melee,
		WeaponLength = weaponLength,
		Trail = trail,
		Aim = 0,
		AimUntil = 0,
		AimAngle = aimAngle,
		HandDown = handDown,
		HandForward = handForward,
		BoreUp = boreUp,
		FlinchAt = -10,
		Atk = root:GetAttribute("Atk") == true,
		AtkWeight = 0,
		Cycle = 0,
		Struck = -1,
		Stun = root:GetAttribute("Stun") == true,
		StunWeight = 0,
		DeadAt = if root:GetAttribute("Dead") == true then now else -1,
		BornAt = now,
		Fade = 0,
	}
	if zombie then
		-- O servidor só troca estes atributos quando o estado muda.
		root:GetAttributeChangedSignal("Atk"):Connect(function()
			rig.Atk = root:GetAttribute("Atk") == true
		end)
		root:GetAttributeChangedSignal("Stun"):Connect(function()
			rig.Stun = root:GetAttribute("Stun") == true
		end)
		root:GetAttributeChangedSignal("Dead"):Connect(function()
			if root:GetAttribute("Dead") == true and rig.DeadAt < 0 then
				rig.DeadAt = os.clock()
			end
		end)
	end
	rigs[model] = rig
end

--------------------------------------------------------------------------------
-- Aplicar poses nas juntas
--------------------------------------------------------------------------------

local function set(joints: { [string]: Motor6D }, name: string, transform: CFrame)
	local joint = joints[name]
	if joint then
		joint.Transform = transform
	end
end

-- Juntas presas na raiz (tronco e pernas): `whole` desloca/gira o corpo inteiro no espaço da raiz.
local function setRooted(joints: { [string]: Motor6D }, name: string, whole: CFrame?, transform: CFrame)
	local joint = joints[name]
	if joint then
		joint.Transform = if whole then joint.C0:Inverse() * whole * joint.C0 * transform else transform
	end
end

-- Tranco de quem levou um golpe: 1 no instante do golpe, cai rápido para 0.
local function flinchOf(rig: Rig, now: number): number
	local since = now - rig.FlinchAt
	if since < 0 or since > FLINCH_SECONDS then
		return 0
	end
	local x = 1 - since / FLINCH_SECONDS
	return x * x * math.min(1, since / 0.04)
end

-- Braço de zumbi: `lift` levanta/abaixa (positivo = para cima), `spread` abre para o lado.
-- O braço pode ter sido gerado em "T" (deitado) ou caído; nos dois casos ele fica para a frente.
local function zombieArm(joint: Motor6D?, lift: number, spread: number)
	if not joint then
		return
	end
	local side = joint:GetAttribute("Side")
	local s = if side == -1 then -1 else 1
	if joint:GetAttribute("TPose") == true then
		joint.Transform = CFrame.Angles(lift, 0, 0) * CFrame.Angles(0, s * (math.pi / 2 - spread), 0)
	else
		joint.Transform = CFrame.Angles(math.pi / 2 + lift, 0, 0) * CFrame.Angles(0, 0, s * spread)
	end
end

--------------------------------------------------------------------------------
-- Zumbis
--------------------------------------------------------------------------------

-- { duração do ciclo, fim da antecipação, instante do golpe, golpe com os dois braços }
local ZOMBIE_ATTACKS: { [string]: { Cycle: number, Windup: number, Hit: number, Smash: boolean } } = {
	Normal = { Cycle = 0.95, Windup = 0.36, Hit = 0.47, Smash = false },
	Fast = { Cycle = 0.6, Windup = 0.32, Hit = 0.46, Smash = false },
	Tank = { Cycle = 1.5, Windup = 0.45, Hit = 0.55, Smash = true },
	Boss = { Cycle = 1.75, Windup = 0.46, Hit = 0.55, Smash = true },
}

local function stepDeadZombie(rig: Rig, now: number)
	local joints = rig.Joints
	local t = now - rig.DeadAt
	local k = math.min(t / DEATH_FALL, 1)
	local fall = k * k -- tomba acelerando
	local h = rig.Height
	local side = if rig.Seed % 2 < 1 then 1 else -1
	-- gira em volta dos pés: cai de costas, um pouco de lado, e afunda no chão
	local whole = CFrame.new(0, -h / 2 - 0.12 * h * fall, 0)
		* CFrame.Angles(fall * 1.5, 0, fall * 0.35 * side)
		* CFrame.new(0, h / 2, 0)
	setRooted(joints, "Torso", whole, CFrame.Angles(0.25 * k, 0, 0))
	setRooted(joints, "LegL", whole, CFrame.Angles(0.5 * k, 0, 0))
	setRooted(joints, "LegR", whole, CFrame.Angles(-0.25 * k, 0, 0))
	zombieArm(joints.ArmL, 0.3 + 0.9 * k, 0.1 + 0.5 * k)
	zombieArm(joints.ArmR, 0.2 + 0.7 * k, 0.1 + 0.6 * k)
	set(joints, "Head", CFrame.Angles(0.5 * k, 0, 0.3 * k * side))
	-- depois de cair, o corpo some
	local fade = math.clamp((t - DEATH_FALL) / DEATH_FADE, 0, 1)
	if fade - rig.Fade > 0.08 or (fade == 1 and rig.Fade < 1) then
		rig.Fade = fade
		for _, p in rig.Root:GetChildren() do
			if p:IsA("BasePart") then
				p.Transparency = fade
			end
		end
	end
end

local function stepZombie(rig: Rig, now: number, dt: number)
	if rig.DeadAt >= 0 then
		stepDeadZombie(rig, now)
		return
	end
	local root = rig.Root
	local position = root.Position
	local delta = position - rig.Last
	rig.Last = position
	local speed = Vector3.new(delta.X, 0, delta.Z).Magnitude / math.max(dt, 1 / 240)
	rig.Speed += (math.min(speed, 30) - rig.Speed) * math.min(1, dt * 6)
	local joints = rig.Joints
	local seed = rig.Seed
	local scale = rig.Height / 5

	-- Andar: arrasta uma perna, tronco caído para a frente gingando, braços esticados tremendo.
	rig.Phase += dt * (2.5 + rig.Speed * 0.9)
	local phase = rig.Phase
	local moving = math.clamp(rig.Speed / 4, 0, 1)
	local swing = math.sin(phase) * 0.55 * moving
	local legL, legR = swing, -swing * 0.65 - 0.12 * moving
	local lean = 0.08 + 0.16 * moving
	local twist = -math.sin(phase) * 0.14 * moving
	local roll = math.sin(phase * 0.5 + seed) * 0.07
	local rise = 0
	local liftL = -0.05 + math.sin(phase + seed) * 0.12
	local liftR = -0.12 + math.sin(phase + seed + 2) * 0.14
	local spreadL = 0.1 + math.sin(now * 1.3 + seed) * 0.06
	local spreadR = 0.1 + math.cos(now * 1.1 + seed) * 0.06
	local headPitch, headYaw, headRoll =
		0.12, math.sin(now * 0.9 + seed) * 0.15, 0.2 * math.sin(now * 1.7 + seed)
	local slide = 0 -- deslocamento do corpo inteiro para a frente (negativo) ou para trás

	-- Bote: recua erguendo a garra, avança com o corpo todo e crava; os braços alternam.
	rig.AtkWeight += ((if rig.Atk and not rig.Stun then 1 else 0) - rig.AtkWeight) * math.min(1, dt * 9)
	local w = rig.AtkWeight
	if w > 0.01 then
		local attack = ZOMBIE_ATTACKS[rig.Kind] or ZOMBIE_ATTACKS.Normal
		if scrub then
			rig.Cycle = scrub
		elseif rig.Atk then
			rig.Cycle += dt
		end
		local index = math.floor(rig.Cycle / attack.Cycle)
		local u = rig.Cycle / attack.Cycle - index
		-- back: corpo recuado (antecipação) • fwd: corpo lançado para a frente (golpe)
		local back, fwd = 0, 0
		if u < attack.Windup then
			back = easeOut(u / attack.Windup)
		elseif u < attack.Hit then
			local x = (u - attack.Windup) / (attack.Hit - attack.Windup)
			back, fwd = 1 - x * x, x * x
		else
			fwd = 1 - smooth((u - attack.Hit) / (1 - attack.Hit))
		end
		local aLean = -0.28 * back + 0.45 * fwd
		local aSlide = (0.35 * back - 0.85 * fwd) * scale
		local aRise = 0.1 * back - 0.22 * fwd
		local aTwist, aLiftL, aLiftR, aSpreadL, aSpreadR = 0, 0, 0, 0.1, 0.1
		if attack.Smash then
			-- pancada com os dois braços vindo de cima
			aLean = -0.34 * back + 0.6 * fwd
			aRise = 0.18 * back - 0.32 * fwd
			aLiftL = 0.1 + 1.55 * back - 1.05 * fwd
			aLiftR = aLiftL
			aSpreadL, aSpreadR = 0.12 + 0.25 * back, 0.12 + 0.25 * back
		else
			local right = index % 2 == 0
			local strike = 0.15 + 1.05 * back - 0.8 * fwd
			local other = -0.25 * back + 0.1 * fwd
			local sweep = 0.05 + 0.4 * back - 0.3 * fwd -- abre na antecipação, fecha rasgando
			aLiftR, aLiftL = if right then strike else other, if right then other else strike
			aSpreadR, aSpreadL = if right then sweep else 0.1, if right then 0.1 else sweep
			aTwist = (if right then -1 else 1) * (0.4 * back - 0.45 * fwd)
		end
		lean += (aLean - lean) * w
		twist += (aTwist - twist) * w
		rise += aRise * w
		slide = aSlide * w
		liftL += (aLiftL - liftL) * w
		liftR += (aLiftR - liftR) * w
		spreadL += (aSpreadL - spreadL) * w
		spreadR += (aSpreadR - spreadR) * w
		legL += (0.34 * fwd - 0.12 * back - legL) * w
		legR += (-0.3 * fwd + 0.05 * back - legR) * w
		headPitch += (0.3 * back - 0.3 * fwd - headPitch) * w -- dá o bote com a cabeça
		headRoll *= 1 - w

		-- O instante em que a garra chega: avisa os efeitos e dá o tranco no robô da frente.
		if rig.Atk and u >= attack.Hit and rig.Struck ~= index then
			rig.Struck = index
			local look = root.CFrame.LookVector
			local flatLook = Vector3.new(look.X, 0, look.Z)
			if flatLook.Magnitude > 0.01 then
				flatLook = flatLook.Unit
				local hit = position
					+ flatLook * (root.Size.Z / 2 + 1.7 * scale)
					+ Vector3.new(0, 0.12 * rig.Height, 0)
				local reach = 3.2 + root.Size.X
				for _, other in rigs do
					if not other.Zombie and not other.Worker then
						local d = other.Root.Position - hit
						if d.X * d.X + d.Z * d.Z < reach * reach then
							other.FlinchAt = now
						end
					end
				end
				local callback = AnimationController.OnZombieStrike
				if callback then
					callback(root, rig.Kind, hit, CFrame.lookAt(hit, hit + flatLook), scale)
				end
			end
		end
	else
		-- fora do combate o próximo bote começa do início (com um desencontro entre os zumbis)
		rig.Cycle = (seed % 1) * 0.25
		rig.Struck = -1
	end

	-- Atordoado: braços caídos, corpo e cabeça rodando tontos.
	rig.StunWeight += ((if rig.Stun then 1 else 0) - rig.StunWeight) * math.min(1, dt * 8)
	local sw = rig.StunWeight
	if sw > 0.01 then
		local spin = now * 5 + seed
		lean += (0.12 + math.cos(spin) * 0.12 - lean) * sw
		roll += (math.sin(spin) * 0.2 - roll) * sw
		twist *= 1 - sw
		liftL += (-1.25 - liftL) * sw
		liftR += (-1.25 - liftR) * sw
		legL *= 1 - sw
		legR *= 1 - sw
		headPitch += (0.25 - headPitch) * sw
		headRoll += (math.sin(spin + 1) * 0.4 - headRoll) * sw
	end

	-- Levou um golpe: o corpo dá um tranco para trás.
	local flinch = flinchOf(rig, now)
	if flinch > 0 then
		lean -= 0.42 * flinch
		slide += 0.45 * flinch * scale
		headPitch += 0.35 * flinch
		liftL += 0.35 * flinch
		liftR += 0.35 * flinch
	end

	-- Nascendo: sai de dentro do chão.
	local sink = 0
	local age = now - rig.BornAt
	if age < SPAWN_SECONDS then
		local k = 1 - easeOut(age / SPAWN_SECONDS)
		sink = -rig.Height * 0.9 * k
		liftL += 0.9 * k
		liftR += 0.7 * k
		lean -= 0.2 * k
	end

	local whole: CFrame? = if slide ~= 0 or sink ~= 0 then CFrame.new(0, sink, slide) else nil
	setRooted(joints, "Torso", whole, CFrame.new(0, rise * scale, 0) * CFrame.Angles(-lean, twist, roll))
	setRooted(joints, "LegL", whole, CFrame.Angles(legL, 0, 0))
	setRooted(joints, "LegR", whole, CFrame.Angles(legR, 0, 0))
	zombieArm(joints.ArmL, liftL, spreadL)
	zombieArm(joints.ArmR, liftR, spreadR)
	set(joints, "Head", CFrame.Angles(headPitch, headYaw, headRoll))
end

--------------------------------------------------------------------------------
-- Robôs
--------------------------------------------------------------------------------

local function setTrail(rig: Rig, on: boolean)
	local trail = rig.Trail
	if trail and trail.Enabled ~= on then
		trail.Enabled = on
	end
end

local function stepRig(rig: Rig, now: number, dt: number)
	if rig.Zombie then
		stepZombie(rig, now, dt)
		return
	end
	local position = rig.Root.Position
	local delta = position - rig.Last
	rig.Last = position
	local speed = Vector3.new(delta.X, 0, delta.Z).Magnitude / math.max(dt, 1 / 240)
	if speed > 60 then
		speed = 0 -- teleporte (voltar ao hexágono, ir para a arena)
	end
	rig.Speed += (speed - rig.Speed) * math.min(1, dt * 8)
	-- parado ↔ andando sem corte seco
	rig.Move += ((if rig.Speed > 0.8 then 1 else 0) - rig.Move) * math.min(1, dt * 7)
	local move = rig.Move
	local idle = 1 - move
	local seed = rig.Seed

	local joints = rig.Joints
	local armLPitch, armRPitch, armLYaw, armRYaw = 0, 0, 0, 0
	local legL, legR = 0, 0
	local lean, twist, roll, rise = 0, 0, 0, 0 -- tronco: para a frente, giro, tombo de lado, subir
	local headPitch, headYaw, headRoll = 0, 0, 0
	local slide = 0 -- corpo inteiro para a frente (negativo) ou para trás
	local blade = 0

	if rig.Worker then
		-- Fábrica: os dois braços martelando na esteira, o corpo acompanhando o ritmo
		local beat = now * 6 + seed
		armLPitch = 0.9 + math.sin(beat) * 0.45
		armRPitch = 0.9 + math.sin(beat + math.pi) * 0.45
		lean = 0.16 + math.sin(beat * 2) * 0.02
		twist = math.sin(beat) * 0.08
		rise = math.cos(beat * 2) * 0.03
		headPitch = -0.15
		headYaw = math.sin(now * 1.5 + seed) * 0.2
	else
		-- Andando: pernas e braços alternados, tronco gira contra as pernas, inclina e sobe e
		-- desce a cada passo; passo mais rápido quanto mais rápido anda.
		if move > 0.02 then
			rig.Phase += dt * (3 + rig.Speed * 0.75)
		end
		local amount = math.clamp(rig.Speed / 7, 0.35, 1) * move
		local swing = math.sin(rig.Phase) * 0.75 * amount
		legL, legR = swing, -swing
		armLPitch, armRPitch = -swing * 0.7, swing * 0.7
		twist = -math.sin(rig.Phase) * 0.11 * amount
		roll = math.sin(rig.Phase) * 0.035 * amount
		lean = 0.07 * move
		rise = math.cos(rig.Phase * 2) * 0.07 * amount
		headPitch = math.sin(rig.Phase * 2) * 0.03 * move
		headYaw = -twist * 0.8
		-- Parado: respira (o tronco sobe e desce), troca o peso de perna e olha em volta.
		local breathe = math.sin(now * 1.9 + seed)
		rise += breathe * 0.04 * idle
		lean += breathe * 0.012 * idle
		roll += math.sin(now * 0.6 + seed) * 0.02 * idle
		armLPitch += breathe * 0.05 * idle
		armRPitch -= breathe * 0.05 * idle
		headYaw += math.sin(now * 0.8 + seed) * 0.25 * idle
		headRoll = math.sin(now * 0.47 + seed * 2) * 0.05 * idle
	end

	local armLFrame: CFrame? = nil
	local weapon = rig.Weapon
	if rig.Rifle and not rig.Worker then
		-- Rifle: porte baixo andando/parado; ao atirar sobe para o ombro, o cano fica na horizontal,
		-- a mão esquerda apoia o cano e a cabeça inclina para a mira. Cada tiro dá um coice:
		-- a arma recua, o cano sobe, o braço absorve e o corpo vai um pouco para trás.
		rig.Aim += ((if now < rig.AimUntil then 1 else 0) - rig.Aim) * math.min(1, dt * 14)
		local aim = rig.Aim
		local since = now - rig.AttackStart
		local kick = if since >= 0 and since < 0.6 then math.exp(-since * 13) else 0
		local carry = 0.4 + armRPitch * 0.25 -- balança um pouco com o passo
		-- o tronco não gira nem inclina enquanto mira (o cano precisa ficar no alvo)
		twist *= 1 - aim
		roll *= 1 - aim
		lean *= 1 - aim
		armRPitch = carry + (rig.AimAngle - carry) * aim + kick * 0.12
		local pitch = -0.3 * (1 - aim) + kick * 0.2 -- inclinação do cano em relação ao chão
		if weapon then
			weapon.Transform = CFrame.Angles(pitch - armRPitch, 0, 0) * CFrame.new(0, 0, kick * 0.45)
		end
		armLFrame = CFrame.Angles(0, -0.25 - 0.3 * aim, 0)
			* CFrame.Angles(0.55 + (rig.AimAngle - 0.2 - 0.55) * aim + kick * 0.08, 0, 0)
		headPitch = headPitch * (1 - aim) + (0.06 - kick * 0.1) * aim
		headYaw *= 1 - aim
		headRoll = headRoll * (1 - aim) - 0.14 * aim
		slide = kick * 0.18
		-- Base de tiro: um pé à frente, outro atrás; o coice empurra o corpo um instante
		legL += (0.24 - kick * 0.06) * aim * idle
		legR -= (0.2 + kick * 0.06) * aim * idle
	elseif not rig.Worker then
		-- Em guarda: espada apontada para cima; martelo meio erguido com o escudo à frente.
		local hammer = rig.Melee == "Hammer"
		blade = if rig.Melee == "Sword" then 0.6 elseif hammer then 0.3 else 0
		if hammer then
			armLPitch = 0.5 + armLPitch * 0.3
		end
		local tau = now - rig.AttackStart
		local pattern, combo = rig.AttackPattern, rig.Combo
		if scrub and rig.Melee ~= "" then
			tau, pattern, combo = scrub, if hammer then "Circle" else "Cone", scrubCombo or combo
		end
		local duration = ATTACK_SECONDS[pattern] or 0.45
		if tau >= 0 and tau < duration and pattern ~= "Line" then
			rest[1], rest[2], rest[3], rest[4] = armRPitch, 0, blade, 0
			rest[5], rest[6], rest[7], rest[8] = 0, 0, armLPitch, 0
			setTrail(rig, meleePose(pattern == "Circle", combo, tau))
			armRPitch, armRYaw, blade = pose[1], pose[2], pose[3]
			twist += pose[4]
			lean += pose[5]
			armLPitch = pose[7]
			rise += pose[8]
			local step = pose[6]
			slide = if step > 0 then -0.5 * step else -0.6 * step
			-- passo do golpe: uma perna avança, a outra firma atrás (some se o robô está andando)
			legL += 0.42 * step * (1 - move * 0.7)
			legR -= 0.3 * step * (1 - move * 0.7)
			headYaw = headYaw * 0.3 - pose[4] * 0.5 -- os olhos ficam no alvo enquanto o tronco gira
			headPitch += pose[5] * 0.4
		else
			setTrail(rig, false)
		end
		if weapon then
			weapon.Transform = CFrame.Angles(blade, 0, 0)
		end
	end

	-- Levou um golpe de zumbi: tranco para trás.
	local flinch = flinchOf(rig, now)
	if flinch > 0 then
		lean -= 0.22 * flinch
		slide += 0.3 * flinch
		headPitch += 0.25 * flinch
		roll += 0.06 * flinch * (if seed % 2 < 1 then 1 else -1)
	end

	local whole: CFrame? = if slide ~= 0 then CFrame.new(0, 0, slide) else nil
	setRooted(joints, "Torso", whole, CFrame.new(0, rise, 0) * CFrame.Angles(-lean, twist, roll))
	setRooted(joints, "LegL", whole, CFrame.Angles(legL, 0, 0))
	setRooted(joints, "LegR", whole, CFrame.Angles(legR, 0, 0))
	set(joints, "ArmL", armLFrame or (CFrame.Angles(0, armLYaw, 0) * CFrame.Angles(armLPitch, 0, 0)))
	set(joints, "ArmR", CFrame.Angles(0, armRYaw, 0) * CFrame.Angles(armRPitch, 0, 0))
	set(joints, "Head", CFrame.Angles(headPitch, headYaw, headRoll))
end

--------------------------------------------------------------------------------
-- Chamadas do FxController / CombatController
--------------------------------------------------------------------------------

-- Golpe de um robô: o FxEvent traz a posição de onde saiu; anima o robô que está ali.
-- Devolve o ombro e o alcance do cano (rifle) e qual variação do golpe foi usada (espada).
function AnimationController.RobotAttack(origin: Vector3, pattern: string): (Vector3?, number, number)
	local best: Rig? = nil
	local bestDistance = 3
	for _, rig in rigs do
		local d = (rig.Root.Position - origin).Magnitude
		if not rig.Zombie and d < bestDistance then
			best, bestDistance = rig, d
		end
	end
	if best then
		best.AttackStart = os.clock()
		best.AttackPattern = pattern
		best.Combo += 1
		if pattern == "Line" then
			best.AimUntil = os.clock() + AIM_HOLD
			-- Boca do cano com o rifle no ombro (de onde saem o clarão e o rastro do tiro)
			local arm = best.Joints.ArmR
			local holder = if arm then arm.Part0 else nil
			if arm and holder then
				-- ponto na altura do cano, acima do ombro; alcance = braço estendido + cano
				local shoulder = (holder.CFrame * arm.C0).Position
				local sin, cos = math.sin(best.AimAngle), math.cos(best.AimAngle)
				local up = best.BoreUp - best.HandDown * cos + best.HandForward * sin
				return shoulder + Vector3.new(0, up, 0),
					best.HandDown * sin + best.HandForward * cos + best.WeaponLength,
					0
			end
		end
		return nil, 0, best.Combo % #SWORD
	end
	return nil, 0, 0
end

-- Um golpe acertou perto de `position`: o zumbi mais próximo dá um tranco. Devolve a raiz dele
-- (o FxController pisca o corpo).
function AnimationController.HitZombie(position: Vector3): BasePart?
	local best: Rig? = nil
	local bestDistance = 16 -- 4 studs
	for _, rig in rigs do
		if rig.Zombie and rig.DeadAt < 0 then
			local d = rig.Root.Position - position
			local flat = d.X * d.X + d.Z * d.Z
			if flat < bestDistance then
				best, bestDistance = rig, flat
			end
		end
	end
	if best then
		best.FlinchAt = os.clock()
		return best.Root
	end
	return nil
end

-- Ponto na altura do cano e alcance até a boca do rifle do avatar já em posição de tiro
-- (de onde saem o clarão e o rastro do tiro do jogador).
function AnimationController.AvatarMuzzle(player: Player): (Vector3?, number)
	local character = player.Character
	local torso = if character
		then (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso"))
		else nil
	if not character or not torso or not torso:IsA("BasePart") then
		return nil, 0
	end
	local weaponModel = character:FindFirstChild("AvatarWeapon")
	local gripPart = if weaponModel then weaponModel:FindFirstChild("Grip") else nil
	local length = if gripPart then gripPart:GetAttribute("Length") else nil
	local bore = if gripPart then gripPart:GetAttribute("BoreUp") else nil
	local arm = 1.9 * character:GetScale()
	local shoulder = torso.Position
		+ torso.CFrame.RightVector * (torso.Size.X * 0.5 + 0.3)
		+ Vector3.new(0, torso.Size.Y * 0.25, 0)
	local up = (if typeof(bore) == "number" then bore else 0.2) - arm * math.cos(AVATAR_AIM)
	return shoulder + Vector3.new(0, up, 0),
		arm * math.sin(AVATAR_AIM) + (if typeof(length) == "number" then length else 2.4)
end

-- Golpe do avatar de qualquer jogador (o próprio chama na hora; os outros chegam pelo FxEvent).
-- dir: para onde o golpe foi (o rifle aponta para lá). Devolve a variação do golpe da espada.
function AnimationController.AvatarAttack(player: Player, pattern: string, dir: Vector3?): number
	local character = player.Character
	if not character then
		return 0
	end
	local previous = avatarAttacks[character]
	local combo = (avatarCombos[player] or 0) + 1
	avatarCombos[player] = combo
	avatarAttacks[character] = {
		Start = os.clock(),
		Pattern = pattern,
		Dir = dir,
		-- tiros em sequência: o rifle já está no ombro, não desce e sobe de novo
		Held = previous ~= nil and previous.Pattern == "Line" and pattern == "Line",
		Combo = combo,
	}
	return combo % #SWORD
end

local function rightShoulder(character: Model): (Joint?, boolean)
	local r15 = jointOf(character:FindFirstChild("RightUpperArm"), "RightShoulder")
	if r15 then
		return r15, false
	end
	local r6 = jointOf(character:FindFirstChild("Torso"), "Right Shoulder")
	if r6 then
		return r6, true
	end
	return nil, false
end

-- Leva uma junta do avatar para uma pose fixa, com peso (0 = animação do Roblox, 1 = pose).
local function poseJoint(character: Model, part: string, name: string, target: CFrame, weight: number)
	local joint = jointOf(character:FindFirstChild(part), name)
	if joint then
		joint.Transform = joint.Transform:Lerp(target, weight)
	end
end

-- Rastro da arma do avatar (criado na primeira vez que ele golpeia com ela).
local function avatarTrail(gripPart: Instance?): Trail?
	if not gripPart or not gripPart:IsA("BasePart") then
		return nil
	end
	local existing = gripPart:FindFirstChild("SwingTrail")
	if existing and existing:IsA("Trail") then
		return existing
	end
	local weaponType = gripPart:GetAttribute("Type")
	if weaponType ~= "Sword" and weaponType ~= "Hammer" then
		return nil
	end
	local length = gripPart:GetAttribute("Length")
	return makeTrail(gripPart, if typeof(length) == "number" then length else 3, weaponType == "Hammer")
end

function AnimationController.Start()
	for _, model in CollectionService:GetTagged("RobotRig") do
		task.spawn(track, model)
	end
	CollectionService:GetInstanceAddedSignal("RobotRig"):Connect(function(model)
		task.spawn(track, model)
	end)
	CollectionService:GetInstanceRemovedSignal("RobotRig"):Connect(function(model)
		rigs[model] = nil
	end)
	for _, zombie in CollectionService:GetTagged("ZombieRig") do
		task.spawn(track, zombie)
	end
	CollectionService:GetInstanceAddedSignal("ZombieRig"):Connect(function(zombie)
		task.spawn(track, zombie)
	end)
	CollectionService:GetInstanceRemovedSignal("ZombieRig"):Connect(function(zombie)
		rigs[zombie] = nil
	end)

	RunService.RenderStepped:Connect(function(dt)
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local eye = camera.CFrame.Position
		local now = os.clock()
		if IS_STUDIO then
			local value, variant = Workspace:GetAttribute("AnimScrub"), Workspace:GetAttribute("AnimCombo")
			scrub = if typeof(value) == "number" then value else nil
			scrubCombo = if typeof(variant) == "number" then variant else nil
		end
		for model, rig in rigs do
			if not rig.Root.Parent then
				rigs[model] = nil
			elseif (rig.Root.Position - eye).Magnitude < MAX_DISTANCE then
				stepRig(rig, now, dt)
			end
		end
	end)

	-- Depois que a animação padrão do Roblox é aplicada, o golpe entra por cima dela: o braço
	-- direito vai para uma pose própria (não depende da animação de parado/andar do avatar) e a
	-- cintura gira e inclina junto.
	RunService.Stepped:Connect(function()
		local now = os.clock()
		for character, attack in avatarAttacks do
			local duration = ATTACK_SECONDS[attack.Pattern] or 0.45
			local tau = now - attack.Start
			local t = tau / duration
			local shoulder, isR6 = rightShoulder(character)
			local weaponModel = character:FindFirstChild("AvatarWeapon")
			local gripPart = if weaponModel then weaponModel:FindFirstChild("Grip") else nil
			local found = if gripPart then gripPart:FindFirstChild("Weapon") else nil
			local weapon: Motor6D? = if found and found:IsA("Motor6D") then found else nil
			local trail = avatarTrail(gripPart)
			if t >= 1 or not shoulder or not character.Parent then
				avatarAttacks[character] = nil
				if weapon then
					weapon.Transform = CFrame.identity
				end
				if trail then
					trail.Enabled = false
				end
				continue
			end
			local enter = if attack.Held then 1 else smooth(t / 0.1)
			local weight = enter * (1 - smooth((t - 0.88) / 0.12))
			local armPitch, armYaw = 0, 0
			if attack.Pattern == "Line" then
				-- Rifle: sobe rápido para o ombro, atira com coice, segura a mira e abaixa.
				local kick = math.exp(-tau * 12)
				armPitch = AVATAR_AIM + kick * 0.1
				local hand = if weapon then weapon.Part0 else nil
				if weapon and hand then
					-- o cano fica na horizontal apontando para o alvo, não importa a pose da mão
					local root = character:FindFirstChild("HumanoidRootPart")
					local dir = attack.Dir
					if (not dir or dir.Magnitude < 0.01) and root and root:IsA("BasePart") then
						dir = root.CFrame.LookVector
					end
					local flat = if dir then Vector3.new(dir.X, 0, dir.Z) else Vector3.zAxis
					local target = CFrame.lookAt(Vector3.zero, flat).Rotation
						* CFrame.Angles(kick * 0.22, 0, 0)
					local base = (hand.CFrame * weapon.C0).Rotation
					weapon.Transform = CFrame.identity:Lerp(base:Inverse() * target, weight)
						* CFrame.new(0, 0, kick * 0.35)
				end
				-- mão esquerda apoiando o cano (R15)
				poseJoint(
					character,
					"LeftUpperArm",
					"LeftShoulder",
					CFrame.Angles(0, -0.6, 0) * CFrame.Angles(1.25 + kick * 0.06, 0, 0),
					weight
				)
				poseJoint(character, "LeftLowerArm", "LeftElbow", CFrame.identity, weight)
			else
				-- Espada/martelo: as mesmas poses dos robôs (antecipação, golpe, recuperação)
				local hammer = attack.Pattern == "Circle"
				for i = 1, 8 do
					rest[i] = 0
				end
				local trailOn = meleePose(hammer, attack.Combo, tau)
				armPitch, armYaw = pose[1], pose[2]
				if weapon then
					weapon.Transform = CFrame.Angles(pose[3], 0, 0)
				end
				if trail and trail.Enabled ~= trailOn then
					trail.Enabled = trailOn
				end
				-- cintura: gira e inclina com o golpe (soma à animação do avatar)
				local waist = jointOf(character:FindFirstChild("UpperTorso"), "Waist")
				if waist then
					waist.Transform = waist.Transform
						* CFrame.identity:Lerp(CFrame.Angles(-pose[5] * 0.8, pose[4] * 0.8, 0), weight)
				end
				if hammer then
					-- martelo com as duas mãos
					poseJoint(
						character,
						"LeftUpperArm",
						"LeftShoulder",
						CFrame.Angles(0, -0.45, 0) * CFrame.Angles(armPitch * 0.92, 0, 0),
						weight
					)
					poseJoint(character, "LeftLowerArm", "LeftElbow", CFrame.identity, weight)
				end
			end
			if isR6 then
				shoulder.Transform = shoulder.Transform * CFrame.Angles(0, 0, armPitch * weight)
			else
				shoulder.Transform = shoulder.Transform:Lerp(
					CFrame.Angles(0, armYaw, 0) * CFrame.Angles(armPitch, 0, 0),
					weight
				)
				poseJoint(character, "RightLowerArm", "RightElbow", CFrame.identity, weight)
				poseJoint(character, "RightHand", "RightWrist", CFrame.identity, weight)
			end
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		if player.Character then
			avatarAttacks[player.Character] = nil
		end
		avatarCombos[player] = nil
	end)
end

return AnimationController
