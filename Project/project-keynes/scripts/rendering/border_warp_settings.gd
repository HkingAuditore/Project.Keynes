extends Resource

## 疆界、行政区、选中框与鼠标拾取的双频扰动（独立于地形地表扭曲）。保存资源后，在下一次地图烘焙时生效。

@export_group("整体轮廓")
## 相对于地块半径的位移强度。0 为规则六边形，0.25 可保留较轻的自然弯曲。
@export_range(0.0, 0.42, 0.01) var warp_amp := 0.25
## 基础噪声频率。数值越小，边界弯曲的跨度越大。
@export_range(0.001, 0.1, 0.001) var warp_freq := 0.024

@export_group("细节")
## 细节频率相对基础频率的倍数。数值越大，细节越密。
@export_range(1.0, 8.0, 0.1) var warp_high_freq_mul := 3.4
## 细节位移相对基础位移的比例。调低可减弱局部折返，0 为仅保留基础弯曲。
@export_range(0.0, 0.6, 0.01) var warp_high_amp_ratio := 0.35


func snapshot() -> Dictionary:
	var values := {
		"warp_amp": clampf(warp_amp, 0.0, 0.42) if is_finite(warp_amp) else 0.25,
		"warp_freq": clampf(warp_freq, 0.001, 0.1) if is_finite(warp_freq) else 0.024,
		"warp_high_freq_mul": clampf(warp_high_freq_mul, 1.0, 8.0) if is_finite(warp_high_freq_mul) else 3.4,
		"warp_high_amp_ratio": clampf(warp_high_amp_ratio, 0.0, 0.6) if is_finite(warp_high_amp_ratio) else 0.35,
	}
	values.make_read_only()
	return values


static func to_native_knobs(settings: Dictionary) -> Dictionary:
	return {
		"border_warp_amp": float(settings.get("warp_amp", 0.25)),
		"border_warp_freq": float(settings.get("warp_freq", 0.024)),
		"border_warp_high_freq_mul": float(settings.get("warp_high_freq_mul", 3.4)),
		"border_warp_high_amp_ratio": float(settings.get("warp_high_amp_ratio", 0.35)),
	}
