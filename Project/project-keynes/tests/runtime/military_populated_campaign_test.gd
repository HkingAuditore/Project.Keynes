extends "res://tests/runtime/military_two_front_campaign_test.gd"

## Same acceptance as the corridor campaign, with populated borders and no
## daily territory commands. The local industry must pay for the depot.
const CampaignWorld := preload("res://tests/runtime/military_campaign_world.gd")


func _background_config() -> NewGameConfig:
	return CampaignWorld.campaign_config(super._background_config())


func _create_host() -> WorldRuntimeHost:
	return CampaignWorld.new()


func _sample_military_world(host: WorldRuntimeHost, clock: WorldClock) -> Dictionary:
	_layout = (host as CampaignWorld).opening()
	_expect("populated three-country opening", _layout.ok)
	if not _layout.ok: return {}
	print("E2E01 settled route=", _layout)
	return await super._sample_military_world(host, clock)
