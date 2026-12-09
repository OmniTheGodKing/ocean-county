--!strict
-- Vehicle registration numbers in one place (Addendum v1 s8). All proposals, tune freely.
-- Status comes from OUTSTANDING mailed (camera) citations, so paying fines clears it.

export type Status = "valid" | "flagged" | "suspended"

local LETTERS = "ABCDEFGHJKLMNPRSTUVWXYZ"

local Registration = {}

Registration.FLAG_AT = 3 -- 3-4 unpaid camera citations: flagged (warning)
Registration.SUSPEND_AT = 5 -- 5 or more: suspended registration
Registration.MAX_CITATIONS = 60 -- citation history kept per vehicle (oldest paid ones go first)

function Registration.status(unpaidCamera: number): Status
	if unpaidCamera >= Registration.SUSPEND_AT then
		return "suspended"
	elseif unpaidCamera >= Registration.FLAG_AT then
		return "flagged"
	end
	return "valid"
end

-- Random 7-character plate: 3 letters then 4 digits (e.g. KRT4821)
function Registration.newPlate(): string
	local plate = ""
	for _ = 1, 3 do
		local i = math.random(1, #LETTERS)
		plate ..= string.sub(LETTERS, i, i)
	end
	return plate .. string.format("%04d", math.random(0, 9999))
end

return Registration
