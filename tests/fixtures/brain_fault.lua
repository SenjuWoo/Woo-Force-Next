-- Engine fixture: make the brain's own tick throw once, 90 ticks into the first fight, to prove that one
-- error costs one round and not the session (python woo/tools/run_match.py --module tests/fixtures/brain_fault.lua).
-- The trap sits in the brain's history table, so nothing else in the engine can trip over it.
local t0, fired = nil, false
hook.add('loop', 'woo_brain_fault', function()
	if fired or not woo_brain or not player(1) or roundState() ~= 2 then return end
	t0 = t0 or gameTime()
	if gameTime() - t0 < 90 then return end
	fired = true
	woo_brain.hist = setmetatable({}, {__newindex = function()
		error('injected fault (tests/fixtures/brain_fault.lua)')
	end})
end)
