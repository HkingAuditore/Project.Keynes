#include "res://shaders/include/hex_cell_core.gdshaderinc"

uniform int road_columns = 1;
uniform float hex_size = 22.0;

// 格号不能在三角形内插值，跨行和环绕道路需按实际位置查询视野。
vec2 road_cell_uv(vec2 map_uv) {
	PkHexGrid grid;
	grid.hex_size = hex_size;
	grid.map_w = max(road_columns, 1);
	grid.map_h = max(1, int(round(cell_count / float(grid.map_w))));
	vec2 p = world_origin + map_uv * world_size;
	p.x = mod(p.x, PK_HEX_SQRT3 * hex_size * float(grid.map_w));
	PkHexTri tri = pk_hex_tri(p, grid);
	int dominant = pk_hex_tri_dom(tri);
	ivec2 cell = dominant == 0 ? tri.c0 : (dominant == 1 ? tri.c1 : tri.c2);
	float index = float(clamp(cell.y, 0, grid.map_h - 1) * grid.map_w + cell.x);
	return (vec2(mod(index, lut_dims.x), floor(index / lut_dims.x)) + 0.5) / lut_dims;
}
