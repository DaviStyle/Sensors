--[[
	CrossServer
	Lets the game's servers tell each other "something changed, re-read it" using MessagingService.
	Lives in ServerScriptService.Server.Data.CrossServer.

	Messages are only hints. Every server also re-reads saved data on a timer, so a lost message
	only means a short delay, never wrong data.
]]

local MessagingService = game:GetService("MessagingService")

local CrossServer = {}

function CrossServer.publish(topic: string, data: { [string]: any })
	task.spawn(function()
		local ok, problem = pcall(MessagingService.PublishAsync, MessagingService, topic, data)
		if not ok then
			warn(`[CrossServer] Couldn't send {topic}: {problem}`)
		end
	end)
end

function CrossServer.subscribe(topic: string, callback: ({ [string]: any }) -> ())
	task.spawn(function()
		local ok, problem = pcall(function()
			MessagingService:SubscribeAsync(topic, function(message)
				if type(message.Data) == "table" then
					callback(message.Data)
				end
			end)
		end)
		if not ok then
			warn(`[CrossServer] Couldn't listen for {topic}: {problem}`)
		end
	end)
end

return CrossServer
