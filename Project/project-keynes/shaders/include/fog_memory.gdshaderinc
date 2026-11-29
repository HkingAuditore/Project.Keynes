// fog_memory.gdshaderinc
// ─────────────────────────────────────────────────────────────────────────
// 已探索但当前不可见 → 保留原像素的乘法雾色调制。
//
// 所有消费者共享同一套知识度门控。调制只乘以冷灰雾色，不把原像素替换成纯灰，
// 因而保留地形、植被和资源自身的光照、明暗和色彩差异。
//
// 这里抽成**纯函数**（零 uniform、零纹理），三个消费者各自 include：
//   · world_map.gdshader        —— 陆地/水面基色
//   · vegetation_impostor.gdshaderinc —— 植株 albedo
//   · resource_impostor.gdshader      —— 道具/贴花颜色
//   · resource_ground_cover.gdshader  —— 地被与动物痕迹
//
// 参数：
//   col      调用方的最终颜色（已含光照）
//   k        enum_lut.a 的知识度：0 未探索 / 0.5 已探索未可见 / 1 可见
//   strength 同 fog_gray_strength（0..1）。三处必须同值，默认 0.75。
//
// 雾色与 FogOfWarLayer 的 explored_color 同源。改这里就是同时改三层，
// 不要再在各自的 shader 里另写一份。
// ─────────────────────────────────────────────────────────────────────────
#ifndef PK_FOG_MEMORY_INC
#define PK_FOG_MEMORY_INC

vec3 pk_fog_memory_wash(vec3 col, float k, float strength) {
	float amt = (1.0 - smoothstep(0.5, 1.0, k)) * strength;
	const vec3 FOG_MEMORY_TINT = vec3(0.62, 0.69, 0.78);
	return col * mix(vec3(1.0), FOG_MEMORY_TINT, amt);
}

#endif // PK_FOG_MEMORY_INC
