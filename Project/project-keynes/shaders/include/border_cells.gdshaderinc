#include "res://shaders/include/border_field.gdshaderinc"

// 只在扭曲后的所属格内着色。六条有向边的顺序与 HexUtils 一致。
bool outside_cell(vec2 p) {
	vec2 a = abs(p);
	return max(a.x, dot(a, vec2(0.5, 0.8660254))) > hex_size * 0.8660254;
}

// 取有效边中法向投影最大的一条。凹角超出线段的部分使用端点距离。
float cell_edge(vec2 p, int mask, out vec2 normal, out int edge) {
	const vec2 dirs[6] = vec2[6](vec2(1.,0.),vec2(.5,-.8660254),vec2(-.5,-.8660254),
		vec2(-1.,0.),vec2(-.5,.8660254),vec2(.5,.8660254));
	float best = -2.0 * hex_size;
	edge = 0;
	for (int i = 0; i < 6; i++) {
		float s = dot(p, dirs[i]);
		if ((mask & (1 << i)) != 0 && s > best) {
			best = s;
			edge = i;
		}
	}
	normal = dirs[edge];
	float beyond = max(abs(dot(p, vec2(-normal.y, normal.x))) - hex_size * 0.5, 0.0);
	return length(vec2(hex_size * 0.8660254 - best, beyond));
}
