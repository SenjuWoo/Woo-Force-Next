-- A profile carrying an explicit Clash Watch kit and caption lines, as merged from a woo.json sidecar
-- (docs/CHARACTER-SIDECAR.md).
return {
	def = 'chars/fixture/kiln.def', name = 'Kiln', display = 'Kiln', life = 1000, powermax = 3000,
	tier = 4, persona = 'tactician', series = 'original',
	lore = {key = 'kiln', groups = {'ember guild'}, partners = {'ash'}, rivals = {'frost'}},
	lines = {
		intro = {'The furnace is lit.'}, win = {'Cooled and done.'}, clash = {'Hold!'},
		clash_win = {'Too slow.'}, followup = {'Mine.'},
		partner = {ash = {'Together, Ash.'}}, rival = {frost = {'You again.'}},
	},
	clash = {
		skills = {
			{name = 'Kiln Jab', state = 200, class = 'normal', coins = 1, base = 4, coin = 4, reach = 40, kind = 'blunt'},
			{name = 'Slag Wheel', state = 1000, class = 'special', coins = 2, base = 4, coin = 5, reach = 60, kind = 'slash'},
			{name = 'Core Breach', state = 3000, class = 'super', coins = 3, base = 6, coin = 6, reach = 70, kind = 'pierce', power = 1000},
		},
		guard = 120, dash = 100,
		resist = {slash = 1.0, pierce = 0.5, blunt = 2.0},
	},
	moves = {},
}
