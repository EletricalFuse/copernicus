--!strict

local Budget = {}

function Budget.New(
	Milliseconds: number,
	IsCurrent: () -> boolean,
	OnYield: ((number) -> ())?
): (boolean?, ((number) -> ())?, number?) -> ()
	local Started = os.clock()

	return function(ForceYield: boolean?, OnCallYield: ((number) -> ())?, LimitMilliseconds: number?)
		if not IsCurrent() then
			error("Earth generation cancelled", 0)
		end

		if ForceYield or (os.clock() - Started) * 1000 >= (LimitMilliseconds or Milliseconds) then
			local WaitStarted = if OnYield or OnCallYield then os.clock() else 0
			task.wait()
			if OnYield or OnCallYield then
				local WaitMilliseconds = (os.clock() - WaitStarted) * 1000
				if OnYield then OnYield(WaitMilliseconds) end
				if OnCallYield then OnCallYield(WaitMilliseconds) end
			end

			if not IsCurrent() then
				error("Earth generation cancelled", 0)
			end

			Started = os.clock()
		end
	end
end

return table.freeze(Budget)
