-- Guber: the first file. When the addon Wuber itself is on (it loads first: OptionalDeps), Guber's own copy of its network
-- stays off and the window uses the Wuber that runs: two of them at once would answer every message twice.
local _, W = ...
W.partialLoad = true -- (Wuber's own screens are not part of Guber: nobody is told that they are missing)
if type(rawget(_G, "Wuber")) == "table" then W.OFF = true end
