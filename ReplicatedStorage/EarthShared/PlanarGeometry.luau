--!strict

local Types = require(script.Parent.Types)

local PlanarGeometry = {
	UnitsPerSample = 128,
	MaxSegments    = 32,
	MaxCoordinate  = 4096,
}

function PlanarGeometry.Orient(First: Types.Point2, Second: Types.Point2, Third: Types.Point2): number
	return (Second.X - First.X) * (Third.Z - First.Z) - (Second.Z - First.Z) * (Third.X - First.X)
end

function PlanarGeometry.InCircle(
	First: Types.Point2,
	Second: Types.Point2,
	Third: Types.Point2,
	Point: Types.Point2
): number
	local FirstX, FirstZ = First.X - Point.X, First.Z - Point.Z
	local SecondX, SecondZ = Second.X - Point.X, Second.Z - Point.Z
	local ThirdX, ThirdZ = Third.X - Point.X, Third.Z - Point.Z
	return (FirstX * FirstX + FirstZ * FirstZ) * (SecondX * ThirdZ - SecondZ * ThirdX)
		- (SecondX * SecondX + SecondZ * SecondZ) * (FirstX * ThirdZ - FirstZ * ThirdX)
		+ (ThirdX * ThirdX + ThirdZ * ThirdZ) * (FirstX * SecondZ - FirstZ * SecondX)
end

return table.freeze(PlanarGeometry)
