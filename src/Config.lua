-- Config (ModuleScript in ReplicatedStorage)
-- Every number you might want to tweak lives here.

local Config = {}

-- Round timing, in seconds
Config.INTERMISSION = 10
Config.BUILD_TIME = 60
Config.DISASTER_TIME = 30
Config.RESULTS_TIME = 7

-- Map
Config.PLATFORM_COUNT = 6
Config.CELL = 4 -- size of one block, in studs
Config.CELLS_FROM_CENTRE = 3 -- 3 each way plus the middle = 7x7 cells
Config.MAX_LAYERS = 8
Config.PLATFORM_GAP = 16

-- Meteors. They chase anyone without a roof, so a shelter beats running around.
Config.METEOR_INTERVAL = 0.8 -- seconds between meteors, for each player
Config.METEOR_WARNING = 1 -- seconds the red circle shows before it lands
Config.METEOR_AIM_OPEN = 0.85 -- chance it aims at a player under open sky
Config.METEOR_AIM_ROOF = 0.15 -- chance it aims at a player under a roof
Config.METEOR_PLAYER_DAMAGE = 40
Config.METEOR_BLOCK_DAMAGE = 20 -- times each block's meteor number below

-- Scrap and coins
Config.START_SCRAP = 15
Config.MAX_SCRAP = 30
Config.SCRAP_PER_UPGRADE = 3
Config.UPGRADE_BASE_COST = 30
Config.UPGRADE_COST_STEP = 15 -- each upgrade costs this much more
Config.SURVIVE_COINS = 25
Config.LOSE_COINS = 5

-- Order of the blocks on the hotbar
Config.BLOCK_ORDER = { "Wood", "Metal", "Mattress", "Fridge", "Balloon" }

-- hp: how much damage it takes. density: how heavy it is.
-- wind / meteor / acid: damage multiplier (lower is tougher)
Config.BLOCKS = {
	Wood = {
		label = "Crate", cost = 1, hp = 100, density = 0.3, bounce = 0.1,
		color = Color3.fromRGB(176, 124, 72), material = Enum.Material.WoodPlanks,
		wind = 1, meteor = 1, acid = 1,
	},
	Metal = {
		label = "Metal", cost = 2, hp = 200, density = 1.2, bounce = 0.1,
		color = Color3.fromRGB(140, 150, 162), material = Enum.Material.DiamondPlate,
		wind = 0.5, meteor = 1, acid = 3, -- acid loves metal
	},
	Mattress = {
		label = "Mattress", cost = 1, hp = 60, density = 0.15, bounce = 1,
		color = Color3.fromRGB(240, 170, 200), material = Enum.Material.Fabric,
		wind = 1.5, meteor = 0.25, acid = 1, -- soaks up meteors, and you bounce on it
	},
	Fridge = {
		label = "Fridge", cost = 3, hp = 300, density = 1.5, bounce = 0,
		color = Color3.fromRGB(235, 240, 245), material = Enum.Material.SmoothPlastic,
		wind = 0.4, meteor = 0.8, acid = 0.8,
	},
	Balloon = {
		label = "Balloon", cost = 1, hp = 30, density = 0.05, bounce = 0.6,
		color = Color3.fromRGB(255, 80, 90), material = Enum.Material.SmoothPlastic,
		wind = 2, meteor = 2, acid = 5, -- lifts whatever it is stuck to
	},
}
Config.BALLOON_LIFT = 60 -- mass one balloon can hold up (a crate is about 19)

function Config.upgradeCost(maxScrap)
	local bought = (maxScrap - Config.START_SCRAP) / Config.SCRAP_PER_UPGRADE
	return Config.UPGRADE_BASE_COST + bought * Config.UPGRADE_COST_STEP
end

-- Middle of a cell in the world. cell is a Vector3 of whole numbers.
function Config.cellToWorld(platform, cell)
	local size = Config.CELL
	return platform.Position + Vector3.new(
		cell.X * size,
		platform.Size.Y / 2 + size / 2 + cell.Y * size,
		cell.Z * size
	)
end

function Config.cellInRange(cell)
	local reach = Config.CELLS_FROM_CENTRE
	return math.abs(cell.X) <= reach
		and math.abs(cell.Z) <= reach
		and cell.Y >= 0
		and cell.Y < Config.MAX_LAYERS
end

return Config
