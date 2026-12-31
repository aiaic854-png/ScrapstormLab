-- GameServer (Script in ServerScriptService)
-- Builds the map, runs the rounds, checks every block placement,
-- runs the disasters and saves coins.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Lighting = game:GetService("Lighting")

local Config = require(ReplicatedStorage:WaitForChild("Config"))
local rng = Random.new()

local SURFACE_Y = 100 -- top of the platforms
local ACID_LOW_Y = 50 -- where the acid rests between disasters
local LOBBY_POS = Vector3.new(0, 130, -140)
local DIRECTIONS = {
	Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0),
	Vector3.new(0, 0, 1), Vector3.new(0, 0, -1),
}
local NEIGHBOURS = {
	Vector3.new(1, 0, 0), Vector3.new(0, 1, 0), Vector3.new(0, 0, 1),
	Vector3.new(-1, 0, 0), Vector3.new(0, -1, 0), Vector3.new(0, 0, -1),
}

---------------------------------------------------------------- Shared objects

local remotes = Instance.new("Folder")
remotes.Name = "Remotes"
local buildRemote = Instance.new("RemoteEvent")
buildRemote.Name = "Build"
buildRemote.Parent = remotes
local upgradeRemote = Instance.new("RemoteEvent")
upgradeRemote.Name = "BuyScrap"
upgradeRemote.Parent = remotes
remotes.Parent = ReplicatedStorage

-- The screen display reads these attributes
local state = Instance.new("Folder")
state.Name = "State"
state:SetAttribute("Phase", "Lobby")
state:SetAttribute("TimeLeft", 0)
state:SetAttribute("Message", "Welcome to Scrapstorm Lab, test subject.")
state.Parent = ReplicatedStorage

local function announce(text)
	state:SetAttribute("Message", text)
end

---------------------------------------------------------------- Map

local function makePart(props)
	local part = Instance.new("Part")
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	for key, value in pairs(props) do
		if key ~= "Parent" then
			part[key] = value
		end
	end
	part.Parent = props.Parent
	return part
end

local map = Instance.new("Folder")
map.Name = "Map"
map.Parent = workspace

local platformFolder = Instance.new("Folder")
platformFolder.Name = "Platforms"
platformFolder.Parent = map

local blocksFolder = Instance.new("Folder")
blocksFolder.Name = "Blocks"
blocksFolder.Parent = map

local platformSize = (Config.CELLS_FROM_CENTRE * 2 + 1) * Config.CELL
local spacing = platformSize + Config.PLATFORM_GAP
local platforms = {}
local blockFolders = {}

for i = 1, Config.PLATFORM_COUNT do
	local column = (i - 1) % 3 - 1
	local row = math.floor((i - 1) / 3)
	platforms[i] = makePart({
		Name = tostring(i),
		Size = Vector3.new(platformSize, 2, platformSize),
		Position = Vector3.new(column * spacing, SURFACE_Y - 1, row * spacing),
		Material = Enum.Material.Concrete,
		Color = Color3.fromHSV((i - 1) / Config.PLATFORM_COUNT, 0.35, 0.75),
		Parent = platformFolder,
	})
	local folder = Instance.new("Folder")
	folder.Name = tostring(i)
	folder.Parent = blocksFolder
	blockFolders[i] = folder
end

makePart({
	Name = "LobbyFloor",
	Size = Vector3.new(80, 2, 40),
	Position = LOBBY_POS,
	Material = Enum.Material.Metal,
	Color = Color3.fromRGB(70, 75, 90),
	Parent = map,
})
-- Glass wall, so eliminated players can watch without falling off
makePart({
	Name = "LobbyWindow",
	Size = Vector3.new(80, 14, 1),
	Position = LOBBY_POS + Vector3.new(0, 8, 19.5),
	Material = Enum.Material.Glass,
	Transparency = 0.7,
	Color = Color3.fromRGB(150, 220, 255),
	Parent = map,
})

local spawnPad = Instance.new("SpawnLocation")
spawnPad.Name = "LobbySpawn"
spawnPad.Anchored = true
spawnPad.Size = Vector3.new(16, 1, 16)
spawnPad.Position = LOBBY_POS + Vector3.new(0, 1.5, 0)
spawnPad.Neutral = true
spawnPad.Duration = 0
spawnPad.Color = Color3.fromRGB(255, 200, 60)
spawnPad.Parent = map

local acid = makePart({
	Name = "Acid",
	Size = Vector3.new(700, 4, 700),
	Position = Vector3.new(0, ACID_LOW_Y - 2, 0),
	Material = Enum.Material.Neon,
	Color = Color3.fromRGB(110, 255, 60),
	Transparency = 0.35,
	CanCollide = false,
	CanQuery = false,
	CanTouch = false,
	Parent = map,
})
local acidTop = ACID_LOW_Y

local function setAcid(topY)
	acidTop = topY
	acid.Position = Vector3.new(0, topY - 2, 0)
end

Lighting.ClockTime = 15

-- Raycasts that only see platforms and blocks, never characters
local solidParams = RaycastParams.new()
solidParams.FilterType = Enum.RaycastFilterType.Include
solidParams.FilterDescendantsInstances = { platformFolder, blocksFolder }

---------------------------------------------------------------- Round state

local phase = "Lobby"
local roundId = 0
local seats = {} -- player -> platform number
local alive = {} -- player -> true while still in the disaster
local grids = {} -- platform number -> { cell key -> block }
local spent = {} -- player -> scrap used this round
local welds = {} -- block -> list of welds holding it

local function setPhase(name)
	phase = name
	state:SetAttribute("Phase", name)
end

local function cellKey(cell)
	return cell.X .. "," .. cell.Y .. "," .. cell.Z
end

local function getLiving(player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid and root and humanoid.Health > 0 then
		return character, humanoid, root
	end
	return nil
end

local function countAlive()
	local count = 0
	for _ in pairs(alive) do
		count = count + 1
	end
	return count
end

local function sendToLobby(player)
	local character = getLiving(player)
	if character then
		character:PivotTo(CFrame.new(LOBBY_POS + Vector3.new(rng:NextNumber(-6, 6), 6, rng:NextNumber(-6, 6))))
	end
end

local function sendToPlatform(player)
	local character = getLiving(player)
	local seat = seats[player]
	if not character or not seat then
		return
	end
	-- Land on top of whatever is already built in the middle
	local top = platforms[seat].Position + Vector3.new(0, 60, 0)
	local hit = workspace:Raycast(top, Vector3.new(0, -80, 0), solidParams)
	local y = hit and hit.Position.Y or SURFACE_Y
	character:PivotTo(CFrame.new(top.X, y + 4, top.Z))
end

local function updateScrap(player)
	local maxScrap = player:GetAttribute("MaxScrap") or Config.START_SCRAP
	player:SetAttribute("Scrap", maxScrap - (spent[player] or 0))
end

---------------------------------------------------------------- Coins and saving

local store
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore("ScrapstormLab_v1")
	end)
	if ok then
		store = result
	else
		warn("Coins will not save (normal until the game is published): " .. tostring(result))
	end
end
local loaded = {} -- only save players whose data loaded, so we never wipe anyone

local function addCoins(player, amount)
	local stats = player:FindFirstChild("leaderstats")
	local coins = stats and stats:FindFirstChild("Coins")
	if coins then
		coins.Value = coins.Value + amount
	end
end

local function savePlayer(player)
	if not store or not loaded[player] then
		return
	end
	local data = {
		coins = player.leaderstats.Coins.Value,
		maxScrap = player:GetAttribute("MaxScrap"),
	}
	local ok, err = pcall(function()
		store:SetAsync("player_" .. player.UserId, data)
	end)
	if not ok then
		warn("Could not save " .. player.Name .. ": " .. tostring(err))
	end
end

local function onCharacter(player, character)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not humanoid or not root then
		return
	end
	humanoid.Died:Connect(function()
		player:SetAttribute("Wind", Vector3.new(0, 0, 0))
		if alive[player] then
			alive[player] = nil
			player:SetAttribute("Alive", false)
			announce(player.DisplayName .. " has been recycled.")
		end
	end)
	task.wait(0.2)
	-- Anyone still in the round goes back to their platform. Sending them to the
	-- lobby would let them sit out the disaster there and still win coins.
	if seats[player] and (phase == "Build" or phase == "Reveal" or alive[player]) then
		sendToPlatform(player)
	else
		sendToLobby(player)
	end
end

local function onPlayer(player)
	if player:FindFirstChild("leaderstats") then
		return
	end
	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Parent = stats
	stats.Parent = player

	player:SetAttribute("MaxScrap", Config.START_SCRAP)
	player:SetAttribute("Scrap", Config.START_SCRAP)
	player:SetAttribute("Seat", 0)
	player:SetAttribute("Alive", false)
	player:SetAttribute("Wind", Vector3.new(0, 0, 0))

	player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	if player.Character then
		task.spawn(onCharacter, player, player.Character)
	end

	if store then
		local ok, data = pcall(function()
			return store:GetAsync("player_" .. player.UserId)
		end)
		if ok then
			if type(data) == "table" then
				coins.Value = coins.Value + (data.coins or 0)
				player:SetAttribute("MaxScrap", math.clamp(
					math.max(data.maxScrap or 0, player:GetAttribute("MaxScrap")),
					Config.START_SCRAP, Config.MAX_SCRAP))
				updateScrap(player)
			end
			loaded[player] = true
		else
			warn("Could not load coins for " .. player.Name .. ": " .. tostring(data))
		end
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, player in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayer, player)
end

Players.PlayerRemoving:Connect(function(player)
	seats[player] = nil
	alive[player] = nil
	spent[player] = nil
	savePlayer(player) -- can take a few seconds, so it goes last
	loaded[player] = nil
end)

game:BindToClose(function()
	if RunService:IsStudio() then
		return
	end
	local waiting = 0
	for _, player in ipairs(Players:GetPlayers()) do
		waiting = waiting + 1
		task.spawn(function()
			savePlayer(player)
			waiting = waiting - 1
		end)
	end
	local deadline = os.clock() + 20
	while waiting > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
end)

upgradeRemote.OnServerEvent:Connect(function(player)
	local maxScrap = player:GetAttribute("MaxScrap")
	local stats = player:FindFirstChild("leaderstats")
	if not maxScrap or not stats or maxScrap >= Config.MAX_SCRAP then
		return
	end
	local cost = Config.upgradeCost(maxScrap)
	if stats.Coins.Value < cost then
		return
	end
	stats.Coins.Value = stats.Coins.Value - cost
	player:SetAttribute("MaxScrap", math.min(maxScrap + Config.SCRAP_PER_UPGRADE, Config.MAX_SCRAP))
	updateScrap(player)
end)

---------------------------------------------------------------- Building

local function createBlock(seat, cell, typeName)
	local info = Config.BLOCKS[typeName]
	local size = Config.CELL
	local block = makePart({
		Name = typeName,
		Size = Vector3.new(size, size, size),
		Position = Config.cellToWorld(platforms[seat], cell),
		Color = info.color,
		Material = info.material,
	})
	if typeName == "Balloon" then
		block.Shape = Enum.PartType.Ball
	end
	block.CustomPhysicalProperties = PhysicalProperties.new(info.density, 0.6, info.bounce)
	block:SetAttribute("BlockType", typeName)
	block:SetAttribute("HP", info.hp)
	block:SetAttribute("Cell", cell)
	block.Parent = blockFolders[seat]
	return block
end

local function placeBlock(player, seat, cell, typeName)
	local info = Config.BLOCKS[typeName]
	local grid = grids[seat]
	if not info or not grid or grid[cellKey(cell)] then
		return
	end
	local maxScrap = player:GetAttribute("MaxScrap") or Config.START_SCRAP
	if (spent[player] or 0) + info.cost > maxScrap then
		return
	end

	-- Must sit on the platform or touch another block
	local supported = cell.Y == 0
	for _, offset in ipairs(NEIGHBOURS) do
		if grid[cellKey(cell + offset)] then
			supported = true
		end
	end
	if not supported then
		return
	end

	-- Don't build a block inside somebody
	local centre = Config.cellToWorld(platforms[seat], cell)
	for _, other in ipairs(Players:GetPlayers()) do
		local _, _, root = getLiving(other)
		if root then
			local gap = root.Position - centre
			if math.abs(gap.X) < 2.8 and math.abs(gap.Z) < 2.8 and math.abs(gap.Y) < 4.4 then
				return
			end
		end
	end

	spent[player] = (spent[player] or 0) + info.cost
	grid[cellKey(cell)] = createBlock(seat, cell, typeName)
	updateScrap(player)
end

local function removeBlock(player, seat, cell)
	local grid = grids[seat]
	local block = grid and grid[cellKey(cell)]
	if not block then
		return
	end
	local info = Config.BLOCKS[block:GetAttribute("BlockType")]
	grid[cellKey(cell)] = nil
	block:Destroy()
	spent[player] = math.max(0, (spent[player] or 0) - info.cost)
	updateScrap(player)
end

local lastBuild = {}
buildRemote.OnServerEvent:Connect(function(player, action, cell, typeName)
	-- Never trust what a client sends: check everything
	local seat = seats[player]
	if phase ~= "Build" or not seat or typeof(cell) ~= "Vector3" then
		return
	end
	if cell.X % 1 ~= 0 or cell.Y % 1 ~= 0 or cell.Z % 1 ~= 0 or not Config.cellInRange(cell) then
		return
	end
	local now = os.clock()
	if now - (lastBuild[player] or 0) < 0.05 then
		return
	end
	lastBuild[player] = now
	-- Rebuild the numbers so "-0" and "0" always give the same key
	cell = Vector3.new(cell.X + 0, cell.Y + 0, cell.Z + 0)

	if action == "Place" and type(typeName) == "string" then
		placeBlock(player, seat, cell, typeName)
	elseif action == "Remove" then
		removeBlock(player, seat, cell)
	end
end)
Players.PlayerRemoving:Connect(function(player)
	lastBuild[player] = nil
end)

---------------------------------------------------------------- Block physics and damage

local function addWeld(a, b)
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = a
	weld.Part1 = b
	weld.Parent = a
	for _, part in ipairs({ a, b }) do
		if welds[part] then
			table.insert(welds[part], weld)
		end
	end
end

-- Stick neighbouring blocks together, then let physics take over
local function activateBlocks()
	welds = {}
	for _, grid in pairs(grids) do
		for _, block in pairs(grid) do
			welds[block] = {}
		end
	end
	for seat, grid in pairs(grids) do
		for _, block in pairs(grid) do
			local cell = block:GetAttribute("Cell")
			if cell.Y == 0 then
				addWeld(block, platforms[seat])
			end
			for i = 1, 3 do -- three directions, so each pair is welded once
				local other = grid[cellKey(cell + NEIGHBOURS[i])]
				if other then
					addWeld(block, other)
				end
			end
			if block:GetAttribute("BlockType") == "Balloon" then
				local attachment = Instance.new("Attachment")
				attachment.Parent = block
				local lift = Instance.new("VectorForce")
				lift.Name = "Lift"
				lift.Attachment0 = attachment
				lift.RelativeTo = Enum.ActuatorRelativeTo.World
				lift.ApplyAtCenterOfMass = true
				lift.Force = Vector3.new(0, 0, 0) -- updateBalloons sets this once it breaks loose
				lift.Parent = block
			end
		end
	end
	for block in pairs(welds) do
		block.Anchored = false
	end
end

-- Balloons only pull on junk that has broken loose. The pull is limited by the
-- weight they carry, so a lone balloon drifts up instead of taking off like a rocket.
local function updateBalloons()
	local lifts, sharing = {}, {}
	for block in pairs(welds) do
		local lift = block:FindFirstChild("Lift")
		local root = lift and block.AssemblyRootPart
		if root then
			lifts[block] = lift
			sharing[root] = (sharing[root] or 0) + 1
		end
	end
	for block, lift in pairs(lifts) do
		local mass = block.AssemblyMass -- infinite while still attached to a platform
		local pull = 0
		if mass < math.huge and block.Position.Y < SURFACE_Y + 45 then
			pull = math.min(Config.BALLOON_LIFT, mass * 1.5 / sharing[block.AssemblyRootPart])
		end
		lift.Force = Vector3.new(0, pull * workspace.Gravity, 0)
	end
end

local function breakBlock(block, flingVelocity)
	local list = welds[block]
	if not list then
		return
	end
	welds[block] = nil
	for _, weld in ipairs(list) do
		weld:Destroy()
	end
	if flingVelocity then
		-- Torn off in one piece: flying junk for the neighbours
		local lift = block:FindFirstChild("Lift")
		if lift then
			lift:Destroy()
		end
		block.AssemblyLinearVelocity = flingVelocity
		block.AssemblyAngularVelocity = Vector3.new(
			rng:NextNumber(-8, 8), rng:NextNumber(-8, 8), rng:NextNumber(-8, 8))
		Debris:AddItem(block, 8)
	else
		block:Destroy()
	end
end

local function damageBlock(block, amount, kind, flingVelocity)
	if not welds[block] then
		return
	end
	local info = Config.BLOCKS[block:GetAttribute("BlockType")]
	local hp = block:GetAttribute("HP") - amount * info[kind]
	block:SetAttribute("HP", hp)
	if hp <= 0 then
		breakBlock(block, flingVelocity)
	else
		-- Darker means closer to breaking
		block.Color = info.color:Lerp(Color3.fromRGB(35, 25, 25), (1 - hp / info.hp) * 0.7)
	end
end

local function listBlocks()
	local list = {}
	for block in pairs(welds) do
		if block.Parent then
			table.insert(list, block)
		end
	end
	return list
end

---------------------------------------------------------------- Disasters
-- Each one returns step(elapsed), called ten times a second,
-- and an optional cleanup function.

local disasters = {}

disasters.Wind = function()
	local direction = DIRECTIONS[rng:NextInteger(1, #DIRECTIONS)]
	local nextDamage = 0
	announce("WIND TUNNEL TEST! Hide behind something solid.")

	local function step(elapsed)
		-- 3 seconds of gust, then 2 seconds of calm
		local gust = elapsed > 2 and (elapsed - 2) % 5 < 3
		local push = gust and 21 or 7

		for player in pairs(alive) do
			local _, _, root = getLiving(player)
			if root then
				local cover = workspace:Raycast(root.Position, -direction * 16, solidParams)
				player:SetAttribute("Wind", cover and Vector3.new(0, 0, 0) or direction * push)
			end
		end

		if elapsed >= nextDamage then
			nextDamage = elapsed + 0.5
			for _, block in ipairs(listBlocks()) do
				-- Only blocks facing the wind get hurt
				local params = RaycastParams.new()
				params.FilterType = Enum.RaycastFilterType.Exclude
				params.FilterDescendantsInstances = { block }
				local cover = workspace:Raycast(block.Position, -direction * 16, params)
				if not cover then
					damageBlock(block, gust and 5 or 1, "wind", direction * 55 + Vector3.new(0, 25, 0))
				end
			end
		end
	end

	local function cleanup()
		for _, player in ipairs(Players:GetPlayers()) do
			player:SetAttribute("Wind", Vector3.new(0, 0, 0))
		end
	end
	return step, cleanup
end

local function dropMeteor(seat, target)
	local thisRound = roundId
	local warningTime = Config.METEOR_WARNING
	local sky = Vector3.new(target.X, SURFACE_Y + 90, target.Z)
	local down = Vector3.new(0, -110, 0)
	local hit = workspace:Raycast(sky, down, solidParams)
	if not hit then
		return
	end

	local marker = makePart({
		Name = "Warning",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.2, 10, 10),
		CFrame = CFrame.new(hit.Position + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(255, 40, 40),
		Material = Enum.Material.Neon,
		Transparency = 0.5,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Parent = map,
	})
	local meteor = makePart({
		Name = "Meteor",
		Shape = Enum.PartType.Ball,
		Size = Vector3.new(5, 5, 5),
		Position = sky,
		Color = Color3.fromRGB(255, 120, 30),
		Material = Enum.Material.Neon,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Parent = map,
	})
	local fire = Instance.new("Fire")
	fire.Size = 10
	fire.Parent = meteor
	Debris:AddItem(marker, warningTime)
	Debris:AddItem(meteor, warningTime + 0.1)
	TweenService:Create(meteor, TweenInfo.new(warningTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Position = hit.Position }):Play()

	task.delay(warningTime, function()
		if roundId ~= thisRound or phase ~= "Disaster" then
			return
		end
		-- Look again: the roof may have gone since the warning appeared
		local landing = workspace:Raycast(sky, down, solidParams)
		if not landing then
			return
		end
		local impact = landing.Position + Vector3.new(0, 1, 0)

		local boom = Instance.new("Explosion")
		boom.BlastPressure = 0 -- just for looks, we do our own damage
		boom.DestroyJointRadiusPercent = 0
		boom.BlastRadius = 8
		boom.Position = impact
		boom.Parent = workspace

		-- Work out who is covered before any blocks break
		for player in pairs(alive) do
			local _, humanoid, root = getLiving(player)
			if root then
				local gap = root.Position - impact
				if gap.Magnitude < 8 and not workspace:Raycast(impact, gap, solidParams) then
					humanoid:TakeDamage(Config.METEOR_PLAYER_DAMAGE)
				end
			end
		end
		for _, block in ipairs(listBlocks()) do
			if (block.Position - impact).Magnitude < 5 then
				damageBlock(block, Config.METEOR_BLOCK_DAMAGE, "meteor")
			end
		end
	end)
end

disasters.Meteors = function()
	local nextDrop = 1.5
	announce("METEOR TEST! They chase anyone without a roof.")

	local function step(elapsed)
		if elapsed < nextDrop or elapsed > Config.DISASTER_TIME - 1.5 then
			return
		end
		nextDrop = elapsed + Config.METEOR_INTERVAL
		local edge = platformSize / 2 - 1
		for player in pairs(alive) do
			local seat = seats[player]
			local _, _, root = getLiving(player)
			if seat and root then
				local centre = platforms[seat].Position
				local x = rng:NextNumber(-edge, edge)
				local z = rng:NextNumber(-edge, edge)
				local roof = workspace:Raycast(root.Position, Vector3.new(0, 60, 0), solidParams)
				if rng:NextNumber() < (roof and Config.METEOR_AIM_ROOF or Config.METEOR_AIM_OPEN) then
					local aim = root.Position - centre
					if not roof then -- lead the target, so running in a line won't save you
						aim = aim + root.AssemblyLinearVelocity * Config.METEOR_WARNING * rng:NextNumber(0, 1)
					end
					x = math.clamp(aim.X + rng:NextNumber(-4, 4), -edge, edge)
					z = math.clamp(aim.Z + rng:NextNumber(-4, 4), -edge, edge)
				end
				dropMeteor(seat, centre + Vector3.new(x, 0, z))
			end
		end
	end
	return step
end

disasters.Acid = function()
	local nextDamage = 0
	local low = SURFACE_Y - 25
	local high = SURFACE_Y + 10 -- two and a half blocks up
	announce("ACID TEST! Climb. Climb now.")

	local function step(elapsed)
		local progress = math.clamp(elapsed / (Config.DISASTER_TIME - 5), 0, 1)
		setAcid(low + (high - low) * progress)
		if elapsed >= nextDamage then
			nextDamage = elapsed + 0.5
			for _, block in ipairs(listBlocks()) do
				if block.Position.Y < acidTop then
					damageBlock(block, 4, "acid")
				end
			end
		end
	end
	return step
end

local DISASTER_NAMES = { "Wind", "Meteors", "Acid" }
local lastDisaster

local function pickDisaster()
	local options = {}
	for _, name in ipairs(DISASTER_NAMES) do
		if name ~= lastDisaster then -- never the same one twice in a row
			table.insert(options, name)
		end
	end
	lastDisaster = options[rng:NextInteger(1, #options)]
	return lastDisaster
end

---------------------------------------------------------------- Always-on safety loop

-- Acid hurts anyone in it. Falling off before the disaster just puts you back.
task.spawn(function()
	while true do
		task.wait(0.2)
		for _, player in ipairs(Players:GetPlayers()) do
			local _, humanoid, root = getLiving(player)
			if root then
				local waiting = phase == "Build" or phase == "Reveal"
				if waiting and seats[player] and root.Position.Y < SURFACE_Y - 15 then
					root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
					sendToPlatform(player)
				elseif root.Position.Y - 2 < acidTop then
					humanoid:TakeDamage(12)
				end
			end
		end
		updateBalloons()
	end
end)

---------------------------------------------------------------- Announcer

local LAB_LINES = {
	"The lab reminds you that helmets are not provided.",
	"Your last test subject number was available for a reason.",
	"Science needs volunteers. You will do.",
	"Results are guaranteed. Survival is not.",
}

local function roast(player)
	local name = player.DisplayName
	local seat = seats[player]
	local count, mattresses, balloons = 0, 0, 0
	for _, block in pairs(grids[seat] or {}) do
		count = count + 1
		local kind = block:GetAttribute("BlockType")
		if kind == "Mattress" then
			mattresses = mattresses + 1
		elseif kind == "Balloon" then
			balloons = balloons + 1
		end
	end
	if count == 0 then
		return name .. " built nothing. Bold. Stupid, but bold."
	elseif mattresses * 2 > count then
		return name .. " appears to have built a bed. Sleep well."
	elseif balloons * 2 > count then
		return name .. " has brought party supplies to a disaster."
	elseif count < 6 then
		return name .. "'s shelter is mostly imagination."
	end
	local lines = {
		"The lab has seen " .. name .. "'s build. The lab is laughing.",
		name .. " calls that a shelter. We call it debris.",
		"Structural report for " .. name .. ": no.",
	}
	return lines[rng:NextInteger(1, #lines)]
end

---------------------------------------------------------------- Round loop

local function countdown(seconds)
	for left = seconds, 1, -1 do
		state:SetAttribute("TimeLeft", left)
		task.wait(1)
	end
	state:SetAttribute("TimeLeft", 0)
end

local function clearRound()
	welds = {}
	for _, folder in ipairs(blockFolders) do
		folder:ClearAllChildren()
	end
	setAcid(ACID_LOW_Y)
	seats, alive, grids, spent = {}, {}, {}, {}
	for _, player in ipairs(Players:GetPlayers()) do
		player:SetAttribute("Seat", 0)
		player:SetAttribute("Alive", false)
		player:SetAttribute("Wind", Vector3.new(0, 0, 0))
		updateScrap(player)
	end
end

local function seatPlayers()
	local queue = Players:GetPlayers()
	rng:Shuffle(queue)
	for i = 1, math.min(#queue, Config.PLATFORM_COUNT) do
		local player = queue[i]
		seats[player] = i
		grids[i] = {}
		spent[player] = 0
		player:SetAttribute("Seat", i)
		updateScrap(player)
	end
end

local function runDisaster()
	local step, cleanup = disasters[pickDisaster()]()
	local started = os.clock()
	while countAlive() > 0 do
		local elapsed = os.clock() - started
		if elapsed >= Config.DISASTER_TIME then
			break
		end
		state:SetAttribute("TimeLeft", math.ceil(Config.DISASTER_TIME - elapsed))
		step(elapsed)
		task.wait(0.1)
	end
	state:SetAttribute("TimeLeft", 0)
	if cleanup then
		cleanup()
	end
end

local function runRound()
	roundId = roundId + 1
	clearRound()

	setPhase("Lobby")
	announce(LAB_LINES[rng:NextInteger(1, #LAB_LINES)])
	countdown(Config.INTERMISSION)
	if #Players:GetPlayers() == 0 then
		return
	end

	seatPlayers()
	setPhase("Build")
	announce("Build something! The disaster is a surprise.")
	for player in pairs(seats) do
		sendToPlatform(player)
	end
	countdown(Config.BUILD_TIME)

	-- Pause between building and the disaster, for the insult
	setPhase("Reveal")
	local contestants = {}
	for player in pairs(seats) do
		table.insert(contestants, player)
	end
	if #contestants > 0 then
		announce(roast(contestants[rng:NextInteger(1, #contestants)]))
	end
	countdown(4)

	for player in pairs(seats) do
		local _, humanoid = getLiving(player)
		if humanoid then
			humanoid.Health = humanoid.MaxHealth
			alive[player] = true
			player:SetAttribute("Alive", true)
		end
	end
	activateBlocks()
	setPhase("Disaster")
	runDisaster()

	setPhase("Results")
	setAcid(ACID_LOW_Y)
	local winners = {}
	for player in pairs(seats) do
		if alive[player] then
			table.insert(winners, player.DisplayName)
			addCoins(player, Config.SURVIVE_COINS)
			local _, humanoid = getLiving(player)
			if humanoid then
				humanoid.Health = humanoid.MaxHealth
			end
			sendToLobby(player)
		else
			addCoins(player, Config.LOSE_COINS)
		end
	end
	alive = {}
	if #winners > 0 then
		announce("Survived: " .. table.concat(winners, ", ") .. ". The lab is disappointed.")
	else
		announce("Nobody survived. An excellent result for science.")
	end
	countdown(Config.RESULTS_TIME)
end

while true do
	if #Players:GetPlayers() == 0 then
		task.wait(1)
	else
		-- One broken round should not stop the whole game
		local ok, err = pcall(runRound)
		if not ok then
			warn("Round error: " .. tostring(err))
			task.wait(2)
		end
	end
end
