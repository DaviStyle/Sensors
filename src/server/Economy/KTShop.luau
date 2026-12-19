--[[
	KTShop
	Players buy KTs with Robux. Lives in ServerScriptService.Server.Economy.KTShop.

	Each pack in Config.KTShop.PACKS is a Roblox developer product with the same name. When the
	server starts it looks the products up by name, so adding a product in the Creator Dashboard is
	all that's needed. Roblox handles the payment; this only pays out the KTs, exactly once per
	purchase (see WalletService.grantPurchase).
	Each paid-out purchase is also counted for the buyer's creator code (see CodeService).
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local CodeService = require(script.Parent.CodeService)
local WalletService = require(script.Parent.WalletService)

local KTShop = {}

type Pack = { name: string, kts: number, robux: number }

-- productId -> pack, and what players see in the shop
local packsById: { [number]: Pack } = {}
local forSale: { { productId: number, name: string, kts: number, robux: number } } = {}

local function findProducts()
	local byName: { [string]: Pack } = {}
	for _, pack in Config.KTShop.PACKS do
		byName[pack.name] = pack
	end
	local ok, problem = pcall(function()
		local pages = MarketplaceService:GetDeveloperProductsAsync()
		while true do
			for _, product in pages:GetCurrentPage() do
				local pack = byName[product.Name]
				local id = product.ProductId or product.DeveloperProductId
				if pack and id then
					packsById[id] = pack
					table.insert(forSale, {
						productId = id,
						name = pack.name,
						kts = pack.kts,
						robux = product.PriceInRobux or pack.robux,
					})
				end
			end
			if pages.IsFinished then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	if not ok then
		warn(`[KTShop] Couldn't load the developer products: {problem}`)
	end
	table.sort(forSale, function(a, b)
		return a.kts < b.kts
	end)
	print(`[KTShop] {#forSale} of {#Config.KTShop.PACKS} KT packs are on sale`)
end

local function processReceipt(receipt): Enum.ProductPurchaseDecision
	local pack = packsById[receipt.ProductId]
	if not pack then
		-- Not one of ours (or the list hasn't loaded yet): leave it for later.
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local result = WalletService.grantPurchase(receipt.PlayerId, receipt.PurchaseId, pack.kts)
	if result == "failed" then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	if result == "granted" then
		-- Count it for the creator code this player signed up with, if any
		task.spawn(CodeService.recordPurchase, receipt.PlayerId, receipt.CurrencySpent or pack.robux)
	end
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if player and result == "granted" then
		local events = ReplicatedStorage:FindFirstChild("Remotes")
		local event = events and events:FindFirstChild("KTShopEvent")
		if event and event:IsA("RemoteEvent") then
			event:FireClient(player, `Thanks! {pack.name} added to your wallet.`)
		end
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function KTShop.start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local list = Instance.new("RemoteFunction")
	list.Name = "GetKTPacks"
	list.Parent = remotes
	local event = Instance.new("RemoteEvent")
	event.Name = "KTShopEvent"
	event.Parent = remotes

	MarketplaceService.ProcessReceipt = processReceipt
	task.spawn(findProducts)
	list.OnServerInvoke = function()
		return forSale
	end
end

return KTShop
