extends SceneTree

const REGIME_SCENE := "res://scenes/ui/regime_workspace.tscn"
const POLITICS_SCENE := "res://scenes/ui/politics_workspace.tscn"

var _failures := 0


class FakeController extends RefCounted:
	var requests: Array = []

	func request_command(command: StringName, args: Dictionary) -> Dictionary:
		requests.append([command, args])
		return {"ok": true, "code": "queued"}


func _initialize() -> void:
	call_deferred("_run")


func _model(state_law: String, private_law: String = "investment_ban",
		incompat_private_free: bool = false, lock_household_alt: bool = true) -> Dictionary:
	var state_options := RegimePresenter.enrich([
		{"id": "subsidized_construction", "slot_id": "state_investment",
			"display_name": "资助建造", "detail": "国库出资兴建民用建筑，建成归居民经营。",
			"capability_keys": PackedStringArray(["treasury_construction"]),
			"modifier_definition_keys": PackedStringArray([
				"regime.subsidized_construction.cohesion",
				"regime.subsidized_construction.charter"])},
		{"id": "non_intervention", "slot_id": "state_investment",
			"display_name": "不干预", "detail": "国库不再直接兴建或拆除民用建筑。",
			"modifier_definition_keys": PackedStringArray([
				"regime.non_intervention.cohesion",
				"regime.non_intervention.charter"])},
	])
	var household_options := RegimePresenter.enrich([
		{"id": "mandatory_registration", "slot_id": "household_registration",
			"display_name": "强制户籍", "detail": "限制本国失业人口跨地块自由迁徙。",
			"modifier_definition_keys": PackedStringArray([
				"regime.mandatory_registration.cohesion",
				"regime.mandatory_registration.charter"])},
		{"id": "free_movement", "slot_id": "household_registration",
			"display_name": "自由流动", "detail": "允许本国失业人口在境内可达地块间自由迁徙。",
			"capability_keys": PackedStringArray(["domestic_free_migration"]),
			"modifier_definition_keys": PackedStringArray([
				"regime.free_movement.cohesion",
				"regime.free_movement.charter"])},
	])
	if lock_household_alt:
		(household_options[1] as Dictionary)["locked"] = true
		(household_options[1] as Dictionary)["selectable"] = false
	var private_options := RegimePresenter.enrich([
		{"id": "investment_ban", "slot_id": "private_investment",
			"display_name": "禁止投资", "detail": "禁止民间新建扩建；亏损民用建筑不破产清算。",
			"modifier_definition_keys": PackedStringArray([
				"regime.investment_ban.cohesion",
				"regime.investment_ban.charter"])},
		{"id": "free_market", "slot_id": "private_investment",
			"display_name": "自由市场", "detail": "允许民间自主投资；亏损民用建筑破产清算。",
			"capability_keys": PackedStringArray(["private_investment"]),
			"modifier_definition_keys": PackedStringArray([
				"regime.free_market.cohesion",
				"regime.free_market.charter"])},
	])
	if incompat_private_free:
		(private_options[1] as Dictionary)["incompatible"] = true
		(private_options[1] as Dictionary)["selectable"] = false
		(private_options[1] as Dictionary)["lock_reason"] = "与《资助建造》互斥"
	return {
		"regime": {
			"available": true,
			"current_id": state_law,
			"current_name": "资助建造" if state_law == "subsidized_construction" else "不干预",
			"slots": [
				{
					"id": "state_investment",
					"display_name": "国家投资",
					"icon_key": &"map.construction",
					"current_id": state_law,
					"current_name": "资助建造" if state_law == "subsidized_construction" else "不干预",
					"switchable_count": 1,
					"options": state_options,
				},
				{
					"id": "household_registration",
					"display_name": "户籍制度",
					"icon_key": &"map.population",
					"current_id": "mandatory_registration",
					"current_name": "强制户籍",
					"switchable_count": 0 if lock_household_alt else 1,
					"options": household_options,
				},
				{
					"id": "private_investment",
					"display_name": "民间投资",
					"icon_key": &"country.economy",
					"current_id": private_law,
					"current_name": "禁止投资" if private_law == "investment_ban" else "自由市场",
					"switchable_count": 0 if incompat_private_free else 1,
					"options": private_options,
				},
			],
		},
		"current_day": 5,
	}


func _run() -> void:
	var workspace := (load(REGIME_SCENE) as PackedScene).instantiate() as RegimeWorkspace
	workspace.size = Vector2(960, 640)
	get_root().add_child(workspace)
	var controller := FakeController.new()
	workspace.set_player_controller(controller)
	workspace.set_model(_model("subsidized_construction", "investment_ban", true, true))
	await process_frame

	var slot_list := workspace.get_node("Split/SlotPane/SlotScroll/SlotList")
	_expect("three law slot rows render in left pane", slot_list.get_child_count() == 3)
	var cards := workspace.get_node("Split/DetailPane/DetailScroll/Column/Cards")
	_expect("selected slot renders current + unlocked alternative", cards.get_child_count() == 2)
	var current := cards.get_child(0) as RegimeCharterCard
	var other := cards.get_child(1) as RegimeCharterCard
	_expect("current law is listed first", current.regime_id == "subsidized_construction")
	_expect("current law title renders",
		(current.get_node("Margin/Column/Head/Titles/Name") as Label).text == "资助建造")
	_expect("current law has no switch button", not current.action_button().visible)
	_expect("alternative law is focusable",
		other.action_button().visible and not other.action_button().disabled
		and other.action_button().focus_mode == Control.FOCUS_ALL)
	_expect("effects chips render from modifiers",
		other.get_node("Margin/Column/Effects").get_child_count() == 2)
	_expect("attitudes chips render from modifiers",
		other.get_node("Margin/Column/Attitudes").get_child_count() > 0)

	# Switch to household_registration slot -> locked alternative must be hidden.
	workspace.select_slot("household_registration")
	await process_frame
	_expect("locked law is completely hidden from slot detail",
		cards.get_child_count() == 1
		and (cards.get_child(0) as RegimeCharterCard).regime_id == "mandatory_registration")

	# Switch to private_investment slot -> unlocked incompatible law is disabled with conflict text.
	workspace.select_slot("private_investment")
	await process_frame
	_expect("private slot shows current + incompatible option", cards.get_child_count() == 2)
	var incompat_card := cards.get_child(1) as RegimeCharterCard
	_expect("incompatible law is disabled with conflict label",
		incompat_card.action_button().disabled
		and incompat_card.action_button().text == "互斥"
		and (incompat_card.get_node("Margin/Column/Head/Conflict") as Label).text.contains("互斥"))

	# Back to state_investment slot -> two-step confirm via torn-note popup.
	workspace.select_slot("state_investment")
	await process_frame
	other = cards.get_child(1) as RegimeCharterCard
	other.action_button().pressed.emit()
	_expect("first press reveals confirm note without submitting",
		controller.requests.is_empty()
		and (other.get_node("Margin/Column/ConfirmNote") as Control).visible)
	var hint := (other.get_node("Margin/Column/ConfirmNote/ConfirmRow/Hint") as Label).text
	_expect("confirm note names the lost power", hint.contains("失去国库建造"))
	other.confirm_button().pressed.emit()
	_expect("confirm submits politics.regime.set", controller.requests.size() == 1
		and String(controller.requests[0][0]) == "politics.regime.set"
		and String(controller.requests[0][1].get("regime_id", "")) == "non_intervention")
	_expect("submitted card shows pending", other.action_button().disabled)
	workspace.set_model(_model("non_intervention", "investment_ban", false, true))
	await process_frame
	_expect("committed law moves to the front of its slot",
		(cards.get_child(0) as RegimeCharterCard).regime_id == "non_intervention")
	workspace.queue_free()

	var filtered := RegimePresenter.attitudes_for(
		PackedStringArray(["regime.subsidized_construction.cohesion"]), {"merchant": true})
	_expect("absent professions are not listed",
		filtered.supporters.is_empty() and filtered.opponents.size() == 1
		and String(filtered.opponents[0].profession_id) == "merchant")

	var politics := (load(POLITICS_SCENE) as PackedScene).instantiate() as PoliticsWorkspace
	get_root().add_child(politics)
	politics.size = Vector2(1000, 640)
	politics.set_model({"politics": _model("subsidized_construction")})
	await process_frame
	politics.select_tab("ideology")
	await process_frame
	var nav := politics.get_node("%ChapterNav") as DossierChapterNav
	_expect("chapter nav follows tab selection", nav.current == "ideology")
	_expect("ideology page shown", (politics.get_node("Root/Pages/IdeologyScroll/Ideology") as Control).is_visible_in_tree()
		and not (politics.get_node("Root/Pages/Regime") as Control).is_visible_in_tree())
	_expect("nav stays inside the workspace", nav.get_global_rect().position.y
		>= politics.get_global_rect().position.y - 0.5)
	print("politics workspace: %d failures" % _failures)
	quit(0 if _failures == 0 else 1)


func _expect(label: String, condition: bool) -> void:
	if not condition:
		_failures += 1
		push_error("[FAIL] %s" % label)
