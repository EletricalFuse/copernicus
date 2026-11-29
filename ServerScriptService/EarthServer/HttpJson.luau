--!strict

local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local HttpJson = {}
HttpJson.__index = HttpJson

local NextRequestAt = 0

local function Wait(Seconds, Checkpoint)
	local Deadline = os.clock() + Seconds
	while os.clock() < Deadline do
		Checkpoint(true)
	end
	Checkpoint()
end

function HttpJson.New(Settings)
	local Url = string.gsub(Settings.TileServiceUrl, "/+$", "")
	local LocalUrl = string.match(Url, "^http://127%.0%.0%.1:%d+$") ~= nil
	assert((LocalUrl and RunService:IsStudio()) or string.match(Url, "^https://[%w%.%-]+:?%d*$"),
		"Use an HTTPS service origin, or http://127.0.0.1:PORT for Studio only")

	return setmetatable({
		Authorization = if Settings.TileServiceMode == "OnDemand"
			then HttpService:GetSecret(Settings.TileServiceSecretName):AddPrefix("Bearer ") else nil,
		Url           = Url,
		Settings      = Settings,
		Requests      = 0,
		Bytes         = 0,
		Retries       = 0,
	}, HttpJson)
end

function HttpJson:Request(Path, Checkpoint, Options)
	assert(string.sub(Path, 1, 1) == "/" and not string.find(Path, "..", 1, true), "Invalid terrain path")
	local Settings = self.Settings
	local Deadline = math.min(os.clock() + 180, Options.Deadline or math.huge)
	local Attempts = 0
	local LastError = "Terrain service unavailable"

	while os.clock() < Deadline do
		Checkpoint()
		local Slot = math.max(os.clock(), NextRequestAt)
		NextRequestAt = Slot + Settings.HttpRequestIntervalSeconds
		Wait(math.max(0, Slot - os.clock()), Checkpoint)
		assert(os.clock() < Deadline, "Terrain request deadline exceeded")
		local Headers = {Accept = "application/json"}
		if self.Authorization then
			Headers.Authorization = self.Authorization
		end
		if Options.Body then
			Headers["Content-Type"] = "application/json"
		end

		self.Requests += 1
		local Success, Response = pcall(HttpService.RequestAsync, HttpService, {
			Url     = self.Url .. Path,
			Method  = Options.Method or "GET",
			Body    = Options.Body,
			Headers = Headers,
			Timeout = Settings.HttpTimeoutSeconds,
		})
		Checkpoint()
		assert(os.clock() < Deadline, "Terrain request deadline exceeded")

		if Success then
			assert(type(Response.Body) == "string" and #Response.Body <= Settings.MaxResponseBytes,
				"Terrain response exceeds the payload budget")
			self.Bytes += #Response.Body

			if Response.StatusCode == 200 or (Response.StatusCode == 202 and Options.ReturnPending) then
				local Document = HttpService:JSONDecode(Response.Body)
				assert(type(Document) == "table", "Expected a terrain JSON document")
				return Document
			end

			if Response.StatusCode == 202 and Options.AllowPending then
				Wait(2, Checkpoint)
				continue
			end

			LastError = "Terrain HTTP " .. tostring(Response.StatusCode) .. ": " .. string.sub(Response.Body, 1, 200)
			if Response.StatusCode ~= 429 and Response.StatusCode < 500 then
				error(LastError, 0)
			end
		else
			LastError = tostring(Response)
		end

		Attempts += 1
		if Attempts >= Settings.HttpMaxAttempts then
			break
		end
		self.Retries += 1
		local RetryAfter = if Success then tonumber(Response.Headers["retry-after"] or Response.Headers["Retry-After"]) else nil
		Wait(math.clamp(RetryAfter or 2 ^ (Attempts - 1), 0.25, 30), Checkpoint)
	end

	error("Elevation download failed: " .. LastError .. ". Check the terrain service and HTTP permissions.", 0)
end

function HttpJson:Get(Path, Checkpoint, AllowPending, Deadline)
	return self:Request(Path, Checkpoint, {AllowPending = AllowPending, Deadline = Deadline})
end

function HttpJson:Post(Path, Document, Checkpoint, Deadline)
	return self:Request(Path, Checkpoint, {
		Method        = "POST",
		Body          = HttpService:JSONEncode(Document),
		ReturnPending = true,
		Deadline      = Deadline,
	})
end

return HttpJson
