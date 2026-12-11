--[[
	ClaimVisuals
	Draws land claims on the ground so everyone can see them, and copies each claim's details into
	attributes that players' devices read (for the "Pick land" panel).
	Lives in ServerScriptService.Server.Land.ClaimVisuals.

	Orange = marked, bidding is open.  Blue = owned.
	Each claim is a Model in Workspace.City.Land.Claims with attributes:
		ClaimId, MinX, MinZ, MaxX, MaxZ, Status, ListPrice, TopBid, TopBidderId, TopBidderName,
		MinNextBid, EndsAt, OwnerUserId, OwnerName, Shares,
		for the 2% reward: RewardUserId, RewardName, RewardAmount, RewardPercent, RewardStatus,
		and for who may come in (see LandAccessRules): Access, AllowedIds (",1,2,": may come onto the
		land), GuestsJson, BuildingPassesJson, SpotsJson
	Spots are drawn as yellow (for sale) or purple (sold) outlines with a sign.
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LandAccessRules = require(ReplicatedStorage.Shared.LandAccessRules)
local LandClaims = require(ReplicatedStorage.Shared.LandClaims)
local LandGrid = require(ReplicatedStorage.Shared.LandGrid)

local ClaimVisuals = {}

local MARKED_COLOR = Color3.fromRGB(255, 150, 40)
local OWNED_COLOR = Color3.fromRGB(70, 130, 255)
local SPOT_FOR_SALE_COLOR = Color3.fromRGB(255, 215, 60)
local SPOT_SOLD_COLOR = Color3.fromRGB(170, 90, 230)

local function makePart(name: string, size: Vector3, position: Vector3, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Size = size
	part.Position = position
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = nil
	return part
end

local function sharesText(claim: any): string
	local parts = {}
	for _, share in claim.shares or {} do
		table.insert(parts, `{share.name} {share.percent}%`)
	end
	return table.concat(parts, ", ")
end

local function labelText(claim: any): string
	if claim.status == "Owned" then
		local level = LandAccessRules.levelOf(claim)
		local title = if level == "Open"
			then `OWNED by {claim.ownerName}`
			else `OWNED by {claim.ownerName}\n{LandAccessRules.NAMES[level]}`
		local shares = sharesText(claim)
		if shares ~= "" then
			return `{title}\nShare: {shares}`
		end
		return title
	end
	local left = claim.endsAt - os.time()
	local timing = if left > 0 then `Bidding ends in {LandClaims.formatTimeLeft(left)}` else "Bidding closed"
	return `MARKED · Top bid {LandGrid.formatKTs(claim.topBid.amount)} by {claim.topBid.name}\n{timing}`
end

-- Draw an outline around a rectangle of squares.
local function outline(model: Model, rect: any, color: Color3, height: number, width: number)
	local center, size = LandGrid.selectionBounds(rect)
	for _, piece in
		{
			{ 0, -size.Y / 2 + width / 2, size.X, width },
			{ 0, size.Y / 2 - width / 2, size.X, width },
			{ -size.X / 2 + width / 2, 0, width, size.Y },
			{ size.X / 2 - width / 2, 0, width, size.Y },
		}
	do
		local line = makePart(
			"Edge",
			Vector3.new(piece[3], 0.15, piece[4]),
			center + Vector3.new(piece[1], height, piece[2]),
			color
		)
		line.Material = Enum.Material.Neon
		line.Parent = model
	end
end

-- A spot someone can buy, or has bought: an outline and a small sign with a label.
local function drawSpot(model: Model, claim: any, spotId: string, spot: any)
	local sold = spot.status == "Sold"
	local color = if sold then SPOT_SOLD_COLOR else SPOT_FOR_SALE_COLOR
	outline(model, spot, color, 0.16, 0.6)
	local center = LandGrid.selectionBounds(spot)
	local sign = makePart("SpotSign", Vector3.new(0.6, 4, 0.6), center + Vector3.new(0, 2, 0), color)
	sign.Material = Enum.Material.Neon
	sign:SetAttribute("ClaimId", claim.id)
	sign:SetAttribute("SpotId", spotId)
	sign.Parent = model
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "SpotLabel"
	billboard.Size = UDim2.fromOffset(200, 44)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 4, 0)
	billboard.MaxDistance = 120
	billboard.Parent = sign
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundColor3 = Color3.fromRGB(25, 28, 34)
	text.BackgroundTransparency = 0.25
	text.TextColor3 = color
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.Text = if sold
		then `{spot.ownerName}'s spot{if spot.access == "Open" then "" else "\nPrivate"}`
		else `SPOT FOR SALE\n{LandGrid.formatKTs(spot.price)}`
	text.Parent = billboard
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = text
end

local function buildClaim(claim: any): Model
	local model = Instance.new("Model")
	model.Name = `Claim_{claim.id}`

	local color = if claim.status == "Owned" then OWNED_COLOR else MARKED_COLOR
	local center, size = LandGrid.selectionBounds(claim)

	local fill = makePart("Fill", Vector3.new(size.X, 0.1, size.Y), center + Vector3.new(0, 0.06, 0), color)
	fill.Transparency = 0.55
	fill.Parent = model
	model.PrimaryPart = fill

	local edge = 0.8
	for _, piece in
		{
			{ 0, -size.Y / 2 + edge / 2, size.X, edge },
			{ 0, size.Y / 2 - edge / 2, size.X, edge },
			{ -size.X / 2 + edge / 2, 0, edge, size.Y },
			{ size.X / 2 - edge / 2, 0, edge, size.Y },
		}
	do
		local line = makePart(
			"Edge",
			Vector3.new(piece[3], 0.15, piece[4]),
			center + Vector3.new(piece[1], 0.12, piece[2]),
			color
		)
		line.Material = Enum.Material.Neon
		line.Parent = model
	end

	for spotId, spot in claim.spots or {} do
		drawSpot(model, claim, spotId, spot)
	end

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Label"
	billboard.Size = UDim2.fromOffset(260, 56)
	-- Owned land can have buildings on it, so its label floats higher to stay readable.
	billboard.StudsOffsetWorldSpace = Vector3.new(0, if claim.status == "Owned" then 24 else 8, 0)
	billboard.MaxDistance = 250
	billboard.Parent = fill

	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundColor3 = Color3.fromRGB(25, 28, 34)
	text.BackgroundTransparency = 0.25
	text.TextColor3 = Color3.new(1, 1, 1)
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.Text = labelText(claim)
	text.Parent = billboard
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = text

	model:SetAttribute("ClaimId", claim.id)
	model:SetAttribute("MinX", claim.minX)
	model:SetAttribute("MinZ", claim.minZ)
	model:SetAttribute("MaxX", claim.maxX)
	model:SetAttribute("MaxZ", claim.maxZ)
	model:SetAttribute("Status", claim.status)
	model:SetAttribute("ListPrice", claim.listPrice)
	model:SetAttribute("TopBid", claim.topBid.amount)
	model:SetAttribute("TopBidderId", claim.topBid.userId)
	model:SetAttribute("TopBidderName", claim.topBid.name)
	model:SetAttribute("MinNextBid", LandClaims.minNextBid(claim.topBid.amount))
	model:SetAttribute("EndsAt", claim.endsAt)
	model:SetAttribute("OwnerUserId", claim.ownerUserId or 0)
	model:SetAttribute("OwnerName", claim.ownerName or "")
	model:SetAttribute("Shares", sharesText(claim))
	model:SetAttribute("Access", LandAccessRules.levelOf(claim))
	-- Everyone who may come onto the land: the owner, guests, share holders and spot owners
	local allowedIds = {}
	for userId in LandAccessRules.allowedIds(claim) do
		table.insert(allowedIds, tostring(userId))
	end
	for userId in LandAccessRules.spotOwnerIds(claim) do
		table.insert(allowedIds, tostring(userId))
	end
	model:SetAttribute("AllowedIds", `,{table.concat(allowedIds, ",")},`)
	local guests = {}
	for key, name in claim.guests or {} do
		table.insert(guests, { userId = tonumber(key), name = name })
	end
	model:SetAttribute("GuestsJson", HttpService:JSONEncode(guests))
	local passes = {}
	for key, building in claim.buildingGuests or {} do
		for userId, name in building.guests or {} do
			table.insert(passes, { key = key, building = building.name, userId = tonumber(userId), name = name })
		end
	end
	model:SetAttribute("BuildingPassesJson", HttpService:JSONEncode(passes))
	local spots = {}
	for spotId, spot in claim.spots or {} do
		table.insert(spots, {
			id = spotId,
			minX = spot.minX,
			minZ = spot.minZ,
			maxX = spot.maxX,
			maxZ = spot.maxZ,
			price = spot.price,
			status = spot.status,
			access = spot.access or "Private",
			ownerUserId = spot.ownerUserId,
			ownerName = spot.ownerName,
		})
	end
	model:SetAttribute("SpotsJson", HttpService:JSONEncode(spots))
	if claim.reward then
		model:SetAttribute("RewardUserId", claim.reward.userId)
		model:SetAttribute("RewardName", claim.reward.name)
		model:SetAttribute("RewardAmount", claim.reward.amount)
		model:SetAttribute("RewardPercent", claim.reward.percent)
		model:SetAttribute("RewardStatus", claim.reward.status)
	end
	return model
end

local function getFolder(): Folder
	local land = workspace:WaitForChild("City"):WaitForChild("Land")
	local folder = land:FindFirstChild("Claims")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Claims"
		folder.Parent = land
	end
	return folder :: Folder
end

-- Redraw every claim. There are only a few dozen per block, so redrawing all is fine.
function ClaimVisuals.render(claims: { [string]: any })
	local folder = getFolder()
	folder:ClearAllChildren()
	for _, claim in claims do
		buildClaim(claim).Parent = folder
	end
end

-- Update the countdown text without rebuilding anything.
function ClaimVisuals.refreshLabels(claims: { [string]: any })
	local folder = getFolder()
	for id, claim in claims do
		local model = folder:FindFirstChild(`Claim_{id}`)
		local text = model and model:FindFirstChild("Text", true)
		if text and text:IsA("TextLabel") then
			text.Text = labelText(claim)
		end
	end
end

return ClaimVisuals
