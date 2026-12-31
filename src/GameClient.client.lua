-- GameClient (LocalScript in StarterPlayer > StarterPlayerScripts)
-- The screen display, the building controls, and wind and bouncing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Config = require(ReplicatedStorage:WaitForChild("Config"))
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local buildRemote = remotes:WaitForChild("Build")
local upgradeRemote = remotes:WaitForChild("BuyScrap")
local state = ReplicatedStorage:WaitForChild("State")
local map = workspace:WaitForChild("Map")
local platformFolder = map:WaitForChild("Platforms")
local blocksFolder = map:WaitForChild("Blocks")

local REMOVE = "Remove"
local selected = "Wood"

---------------------------------------------------------------- Screen display

local gui = Instance.new("ScreenGui")
gui.Name = "ScrapstormHud"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local function style(object, radius)
	object.BackgroundColor3 = Color3.fromRGB(25, 28, 38)
	object.BackgroundTransparency = 0.2
	object.BorderSizePixel = 0
	object.TextColor3 = Color3.fromRGB(255, 255, 255)
	object.Font = Enum.Font.GothamBold
	object.TextScaled = true
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radius)
	corner.Parent = object
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 5)
	padding.PaddingBottom = UDim.new(0, 5)
	padding.PaddingLeft = UDim.new(0, 6)
	padding.PaddingRight = UDim.new(0, 6)
	padding.Parent = object
end

local timerLabel = Instance.new("TextLabel")
timerLabel.AnchorPoint = Vector2.new(0.5, 0)
timerLabel.Position = UDim2.new(0.5, 0, 0, 6)
timerLabel.Size = UDim2.new(0, 240, 0, 38)
style(timerLabel, 10)
timerLabel.Parent = gui

local messageLabel = Instance.new("TextLabel")
messageLabel.AnchorPoint = Vector2.new(0.5, 0)
messageLabel.Position = UDim2.new(0.5, 0, 0, 50)
messageLabel.Size = UDim2.new(0.55, 0, 0, 34)
style(messageLabel, 10)
messageLabel.TextColor3 = Color3.fromRGB(255, 215, 90)
messageLabel.Parent = gui

local shopButton = Instance.new("TextButton")
shopButton.AnchorPoint = Vector2.new(0, 0.5)
shopButton.Position = UDim2.new(0, 10, 0.4, 0)
shopButton.Size = UDim2.new(0, 130, 0, 50)
style(shopButton, 10)
shopButton.BackgroundColor3 = Color3.fromRGB(40, 130, 80)
shopButton.Parent = gui

local hotbar = Instance.new("Frame")
hotbar.AnchorPoint = Vector2.new(0.5, 1)
hotbar.Position = UDim2.new(0.5, 0, 1, -10)
hotbar.Size = UDim2.new(0, 400, 0, 62)
hotbar.BackgroundTransparency = 1
hotbar.Visible = false
hotbar.Parent = gui

local scrapLabel = Instance.new("TextLabel")
scrapLabel.AnchorPoint = Vector2.new(0.5, 1)
scrapLabel.Position = UDim2.new(0.5, 0, 0, -6)
scrapLabel.Size = UDim2.new(0, 170, 0, 28)
style(scrapLabel, 8)
scrapLabel.Parent = hotbar

local buttons = {}

local function refreshHotbar()
	for name, button in pairs(buttons) do
		button.BackgroundTransparency = name == selected and 0 or 0.45
		button.TextTransparency = name == selected and 0 or 0.2
	end
end

local function select(name)
	selected = name
	refreshHotbar()
end

local function addButton(index, name, text, color)
	local button = Instance.new("TextButton")
	button.Name = name
	button.Position = UDim2.new(0, (index - 1) * 67, 0, 0)
	button.Size = UDim2.new(0, 62, 0, 62)
	style(button, 10)
	button.BackgroundColor3 = color:Lerp(Color3.fromRGB(0, 0, 0), 0.45)
	button.Text = text
	button.Parent = hotbar
	button.Activated:Connect(function()
		select(name)
	end)
	buttons[name] = button
end

for i, name in ipairs(Config.BLOCK_ORDER) do
	local info = Config.BLOCKS[name]
	addButton(i, name, i .. "\n" .. info.label .. "\n" .. info.cost .. " scrap", info.color)
end
addButton(#Config.BLOCK_ORDER + 1, REMOVE, "X\nRemove", Color3.fromRGB(220, 60, 60))
refreshHotbar()

local PHASE_NAMES = {
	Lobby = "Next test in",
	Build = "BUILD!",
	Reveal = "Brace yourself",
	Disaster = "SURVIVE!",
	Results = "Results",
}

local function mySeat()
	return player:GetAttribute("Seat") or 0
end

local function canBuild()
	return state:GetAttribute("Phase") == "Build" and mySeat() > 0
end

local function refreshHud()
	local phase = state:GetAttribute("Phase") or "Lobby"
	timerLabel.Text = (PHASE_NAMES[phase] or phase) .. "  " .. (state:GetAttribute("TimeLeft") or 0)
	messageLabel.Text = state:GetAttribute("Message") or ""
	hotbar.Visible = canBuild()

	local maxScrap = player:GetAttribute("MaxScrap") or Config.START_SCRAP
	scrapLabel.Text = "Scrap: " .. (player:GetAttribute("Scrap") or 0) .. " / " .. maxScrap
	if maxScrap >= Config.MAX_SCRAP then
		shopButton.Text = "Scrap maxed!"
	else
		shopButton.Text = "+" .. Config.SCRAP_PER_UPGRADE .. " max scrap\n"
			.. Config.upgradeCost(maxScrap) .. " coins"
	end
end

state.AttributeChanged:Connect(refreshHud)
player.AttributeChanged:Connect(refreshHud)
shopButton.Activated:Connect(function()
	upgradeRemote:FireServer()
end)
refreshHud()

---------------------------------------------------------------- Building

local ghost = Instance.new("Part")
ghost.Name = "Ghost"
ghost.Anchored = true
ghost.CanCollide = false
ghost.CanQuery = false
ghost.CanTouch = false
ghost.CastShadow = false
ghost.Material = Enum.Material.ForceField
ghost.Size = Vector3.new(Config.CELL, Config.CELL, Config.CELL) * 1.02

-- Balloons are round, so snap to whichever side was hit the most
local function mainAxis(v)
	local x, y, z = math.abs(v.X), math.abs(v.Y), math.abs(v.Z)
	if y >= x and y >= z then
		return Vector3.new(0, v.Y >= 0 and 1 or -1, 0)
	elseif x >= z then
		return Vector3.new(v.X >= 0 and 1 or -1, 0, 0)
	end
	return Vector3.new(0, 0, v.Z >= 0 and 1 or -1)
end

-- Turns a point on the screen into a cell on your own platform
local function findCell(screenPoint)
	local seat = tostring(mySeat())
	local platform = platformFolder:FindFirstChild(seat)
	local myBlocks = blocksFolder:FindFirstChild(seat)
	local camera = workspace.CurrentCamera
	if not platform or not myBlocks or not camera then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { platform, myBlocks }
	local ray = camera:ViewportPointToRay(screenPoint.X, screenPoint.Y)
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 300, params)
	if not hit then
		return nil
	end

	local cell
	if hit.Instance == platform then
		if selected == REMOVE or hit.Normal.Y < 0.5 then
			return nil
		end
		local offset = (hit.Position - platform.Position) / Config.CELL
		cell = Vector3.new(math.floor(offset.X + 0.5), 0, math.floor(offset.Z + 0.5))
	else
		cell = hit.Instance:GetAttribute("Cell")
		if not cell then
			return nil
		end
		if selected ~= REMOVE then
			cell = cell + mainAxis(hit.Normal)
		end
	end
	if not Config.cellInRange(cell) then
		return nil
	end
	return cell, platform
end

local function buildAt(screenPoint)
	if not canBuild() then
		return
	end
	local cell = findCell(screenPoint)
	if cell then
		if selected == REMOVE then
			buildRemote:FireServer("Remove", cell)
		else
			buildRemote:FireServer("Place", cell, selected)
		end
	end
end

local KEYS = {
	[Enum.KeyCode.One] = 1, [Enum.KeyCode.Two] = 2, [Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4, [Enum.KeyCode.Five] = 5,
}

UserInputService.InputBegan:Connect(function(input, usedByGame)
	if usedByGame then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		buildAt(UserInputService:GetMouseLocation())
	elseif input.KeyCode == Enum.KeyCode.X then
		select(REMOVE)
	elseif KEYS[input.KeyCode] then
		select(Config.BLOCK_ORDER[KEYS[input.KeyCode]])
	end
end)

UserInputService.TouchTapInWorld:Connect(function(position, usedByGame)
	if not usedByGame then
		buildAt(position)
	end
end)

RunService.RenderStepped:Connect(function()
	local cell, platform
	if canBuild() and UserInputService.MouseEnabled then
		cell, platform = findCell(UserInputService:GetMouseLocation())
	end
	if cell then
		ghost.Position = Config.cellToWorld(platform, cell)
		if selected == REMOVE then
			ghost.Color = Color3.fromRGB(255, 50, 50)
		elseif (player:GetAttribute("Scrap") or 0) < Config.BLOCKS[selected].cost then
			ghost.Color = Color3.fromRGB(90, 90, 90) -- can't afford it
		else
			ghost.Color = Config.BLOCKS[selected].color
		end
		ghost.Parent = workspace
	else
		ghost.Parent = nil
	end
end)

---------------------------------------------------------------- Wind and bouncing

local solidParams = RaycastParams.new()
solidParams.FilterType = Enum.RaycastFilterType.Include
solidParams.FilterDescendantsInstances = { platformFolder, blocksFolder }

RunService.Heartbeat:Connect(function(dt)
	local wind = player:GetAttribute("Wind")
	if not wind or wind.Magnitude < 0.1 then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	-- Slide the player along, unless a wall is in the way
	if root and not workspace:Raycast(root.Position, wind.Unit * 2.5, solidParams) then
		root.CFrame = root.CFrame + wind * math.min(dt, 0.1)
	end
end)

local function onCharacter(character)
	local humanoid = character:WaitForChild("Humanoid")
	local root = character:WaitForChild("HumanoidRootPart")
	humanoid.StateChanged:Connect(function(_, new)
		if new ~= Enum.HumanoidStateType.Landed then
			return
		end
		local hit = workspace:Raycast(root.Position, Vector3.new(0, -6, 0), solidParams)
		if hit and hit.Instance:GetAttribute("BlockType") == "Mattress" then
			task.wait() -- let the landing finish first
			humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
			local v = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(v.X, 70, v.Z)
		end
	end)
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	onCharacter(player.Character)
end
