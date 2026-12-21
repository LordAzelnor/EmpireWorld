extends SceneTree
## Recette EW-066 du contenu administré, sans monde externe.
const Admin := preload("res://empire/server/admin_world.gd")
var checks := 0
var failures := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("EW-066 Échec · "+label)


func entry(key: String, data: Dictionary, category := "production") -> Dictionary:
	return {"item":key,"value":data,"category":category,"version":1}


func _initialize() -> void:
	var rs := Ruleset.load_from_dir()
	var host := WorldHost.new(rs,2026)
	var cfg := WorldContent.economy(rs)
	var live := entry("world",cfg,"economy")
	for count in [1,2,10]:
		var quote := Admin.preview(host,{"entry":live,"records":[live],"params":{"parts":count,"gross":6000}})
		check(quote.ok and quote.after.credit==5940 and quote.after.split_xp==6 and quote.after.sale_xp==6,"XP sur %s fractions" % count)
	for key in ["sale_xp","cents_per_xp_sold","price:flour","cost:bakery","listing_hours","training_minutes"]:
		var bad := live.duplicate(true)
		bad.value[key] = 0
		check(Admin.validate(rs,bad)!="","borne "+key)
	var ancient := {}
	for key in ["capital","wheat","buyer","seller"]+WorldContent.FACTORS:
		ancient[key] = cfg[key]
	ancient.wheat=105
	WorldContent.apply(rs,[entry("world",ancient,"economy")])
	check(rs.product_price_cents("wheat")==105 and rs.product_price_cents("bread")==84,"ancienne publication")
	var raw := {"qty":120,"hours":4,"minutes":10,"inputs":[{"product":"flour","qty":80}]}
	var recipe := entry("bakery:bread",raw)
	var start := WorldContent.simulation(rs,"bakery:bread",{},3600000)
	WorldContent.apply(rs,[recipe])
	var custom := WorldContent.simulation(rs,"bakery:bread",{},3600000)
	check(custom.cost==7760 and custom.value==10080 and custom.margin==2320,"pain aux références")
	check(absf(float(custom.seconds)-720.0)<0.001 and custom.energy==start.energy,"plafond de 600 unités/h et énergie conservée")
	var wheat := entry("field_wheat:wheat",{"qty":100,"hours":4,"minutes":10,"inputs":[]})
	WorldContent.apply(rs,[wheat])
	check(absf(float(WorldContent.simulation(rs,"field_wheat:wheat",{},3600000).seconds)-600.0)<0.001,"100 blés en 10 minutes")
	cfg["price:flour"]=110
	cfg["cost:bakery"]=300123
	live.version=3
	cfg.training_minutes=15
	cfg.listing_hours=48
	cfg.sale_xp=7
	cfg.cents_per_xp_sold=777
	WorldContent.apply(rs,[recipe,live])
	var changed := WorldContent.simulation(rs,"bakery:bread",{},3600000)
	check(changed.cost==8800 and changed.building==300123,"matières et coût du bâtiment")
	check(rs.training_minutes()==15 and rs.listing_hours()==48 and rs.levels.xp.sale_xp==7 and rs.levels.xp.cents_per_xp_sold==777,"cadences et XP")
	check(rs.work_revision.get("bakery:1")==3 and rs.work_revision.get("bakery:2")==3 and not rs.work_revision.has("field_wheat:1"),"devis obligatoire si tarif personnalisé")
	var job := entry("work:bakery:1",{"minutes":12,"materials":[{"product":"bricks","qty":150}]},"works")
	WorldContent.apply(rs,[live,job])
	check(rs.work_materials["bakery:1"][0].qty==150 and rs.work_minutes("bakery",1)==12 and rs.work_revision["bakery:1"]==1,"devis et révision")
	WorldContent.apply(rs,[job,live])
	check(rs.work_revision.get("bakery:1")==1 and rs.work_revision.get("bakery:2")==3,"priorité des révisions propres")
	check(not WorldContent.dependencies(rs).has("error"),"déblocages cohérents")
	WorldContent.apply(rs,[])
	check(rs.work_materials.is_empty() and rs.product_price_cents("flour")==97 and rs.work_minutes("bakery",1)==0,"retour aux références")
	for id in ["work:management:2","work:plot:3","work:supermarket:1","work:bakery:4"]:
		var step := entry(id,{"minutes":45,"materials":[]})
		var quote := Admin.preview(host,{"entry":step,"records":[step]})
		check(quote.ok and quote.after.minutes==45 and quote.after.fixed==quote.before.fixed and quote.after.fixed>0,"devis "+id)
	var original_cost := GameState.Land.cost(3)
	cfg.upgrade=150
	WorldContent.apply(rs,[live])
	var projected := WorldContent.Economics.work_quote(rs,"work:plot:3",0,2026)
	check(projected.fixed==original_cost*150/100 and GameState.Land.cost(3)==original_cost,"devis du terrain sans mutation du monde")
	WorldContent.apply(rs,[])
	var unlock := WorldContent.unlocks(rs)
	unlock["building:bakery"]=4
	unlock["family:transformation"]=10
	WorldContent.apply(rs,[entry("world",unlock,"unlocks")])
	check(rs.building_required_level(rs.building("bakery"))==10,"niveau effectif")
	for key in ["field_wheat","bakery"]:
		var bad := entry("work:"+key+":1",{"minutes":1,"materials":[{"product":"bread","qty":1}]})
		var issue := Admin.preview(host,{"entry":bad,"records":[bad]})
		check(not issue.ok,"construction initiale autonome et cycle "+key)
	print("EW-066 administration · ", checks, " contrôles, ", failures, " échecs")
	quit(1 if failures>0 else 0)
