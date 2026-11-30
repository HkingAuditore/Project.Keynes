#[compute]
#version 450

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(r32f, set = 0, binding = 0) readonly uniform image2D height_map;
layout(set = 0, binding = 1, std430) buffer ZGrid {
	float values[];
} z_grid;
layout(set = 0, binding = 2, std430) writeonly buffer Coupling {
	uint values[];
} coupling;
layout(set = 0, binding = 3, std430) writeonly buffer Transfer {
	uint values[];
} transfer;

layout(push_constant, std430) uniform Params {
	ivec2 hm_size;
	ivec2 gi_size;
	float world_size_x;
	float world_size_y;
	float height_world_scale;
	float sea_level;
	int wrap_x;
	int ray_count;
	int mode;
} params;

const float TAU = 6.283185307179586476925286766559;
const float GOLDEN_RATIO_CONJUGATE = 0.6180339887498949;

int wrap_coord(int x, int width) {
	if (params.wrap_x == 0) {
		return clamp(x, 0, width - 1);
	}
	int r = x % width;
	return r < 0 ? r + width : r;
}

float height_at(int x, int y) {
	return imageLoad(height_map, ivec2(clamp(x, 0, params.hm_size.x - 1),
		clamp(y, 0, params.hm_size.y - 1))).r;
}

float z_at(int x, int y) {
	return z_grid.values[clamp(y, 0, params.gi_size.y - 1) * params.gi_size.x +
		wrap_coord(x, params.gi_size.x)];
}

uint to_byte(float value) {
	return uint(clamp(floor(value + 0.5), 0.0, 255.0));
}

uint pack_rgba(uint r, uint g, uint b, uint a) {
	return r | (g << 8u) | (b << 16u) | (a << 24u);
}

void bake_z_grid(ivec2 gid) {
	if (gid.x >= params.gi_size.x || gid.y >= params.gi_size.y) {
		return;
	}
	float fx_step = float(params.hm_size.x) / float(params.gi_size.x);
	float fy_step = float(params.hm_size.y) / float(params.gi_size.y);
	int sx0 = clamp(int(floor(float(gid.x) * fx_step)), 0, params.hm_size.x - 1);
	int sx1 = clamp(int(ceil(float(gid.x + 1) * fx_step)), sx0 + 1, params.hm_size.x);
	int sy0 = clamp(int(floor(float(gid.y) * fy_step)), 0, params.hm_size.y - 1);
	int sy1 = clamp(int(ceil(float(gid.y + 1) * fy_step)), sy0 + 1, params.hm_size.y);
	float sum = 0.0;
	int count = 0;
	for (int sy = sy0; sy < sy1; sy++) {
		for (int sx = sx0; sx < sx1; sx++) {
			sum += height_at(sx, sy);
			count++;
		}
	}
	float average = count > 0 ? sum / float(count) : params.sea_level;
	z_grid.values[gid.y * params.gi_size.x + gid.x] = max(average, params.sea_level) *
		max(params.height_world_scale, 1e-4);
}

void bake_transfer(ivec2 gid) {
	if (gid.x >= params.gi_size.x || gid.y >= params.gi_size.y) {
		return;
	}
	int gw = params.gi_size.x;
	int gh = params.gi_size.y;
	int idx = gid.y * gw + gid.x;
	float dx = max(params.world_size_x / float(gw), 1e-5);
	float dy = max(params.world_size_y / float(gh), 1e-5);
	float left = z_at(gid.x - 1, gid.y);
	float right = z_at(gid.x + 1, gid.y);
	float up = z_at(gid.x, max(gid.y - 1, 0));
	float down = z_at(gid.x, min(gid.y + 1, gh - 1));
	float span_x = params.wrap_x != 0 ? 2.0 : float(max((min(gid.x + 1, gw - 1) - max(gid.x - 1, 0)), 1));
	float span_y = float(max((min(gid.y + 1, gh - 1) - max(gid.y - 1, 0)), 1));
	float dz_dx = (right - left) / max(span_x * dx, 1e-5);
	float dz_dy = (down - up) / max(span_y * dy, 1e-5);
	float len_inv = inversesqrt(dz_dx * dz_dx + dz_dy * dz_dy + 1.0);
	float nx = -dz_dx * len_inv;
	float ny = -dz_dy * len_inv;
	float nz = len_inv;

	uint coupling_byte = 0u;
	uint slots_x[8];
	uint slots_y[8];
	for (int k = 0; k < 8; k++) {
		slots_x[k] = uint(gid.x);
		slots_y[k] = uint(gid.y);
	}

	float min_z = z_grid.values[0];
	float max_z = min_z;
	for (int y = 0; y < gh; y++) {
		for (int x = 0; x < gw; x++) {
			float z = z_grid.values[y * gw + x];
			min_z = min(min_z, z);
			max_z = max(max_z, z);
		}
	}
	float z_bias = max((max_z - min_z) * 1e-4, 1e-4);
	bool is_flat = max_z - min_z <= 1e-6;
	int hits[64];
	int hit_count = 0;
	float inv_rays = 1.0 / float(clamp(params.ray_count, 8, 64));
	float z0 = z_grid.values[idx];

	if (!is_flat) {
		float t_len_inv = inversesqrt(nz * nz + nx * nx);
		float tx = nz * t_len_inv;
		float tz = -nx * t_len_inv;
		float bx = -ny * nx * t_len_inv;
		float by = (nx * nx + nz * nz) * t_len_inv;
		float bz = -ny * nz * t_len_inv;
		for (int r = 0; r < 64; r++) {
			if (r >= clamp(params.ray_count, 8, 64)) break;
			float u1 = (float(r) + 0.5) * inv_rays;
			float u2 = fract(float(r) * GOLDEN_RATIO_CONJUGATE);
			float phi = TAU * u2;
			float sin_t = sqrt(u1);
			float cos_t = sqrt(max(0.0, 1.0 - u1));
			float lx = cos(phi) * sin_t;
			float ly = sin(phi) * sin_t;
			float lz = cos_t;
			float rx = tx * lx + bx * ly + nx * lz;
			float ry = by * ly + ny * lz;
			float rz = tz * lx + bz * ly + nz * lz;
			if (rz > 0.0 && z0 >= max_z - z_bias) continue;
			float dgx = rx / max(params.world_size_x / float(gw), 1e-5);
			float dgy = ry / max(params.world_size_y / float(gh), 1e-5);
			float horizontal = length(vec2(dgx, dgy));
			if (horizontal < 1e-5) continue;
			float step_x = dgx / horizontal;
			float step_y = dgy / horizontal;
			float step_z = rz / horizontal;
			float cur_x = float(gid.x) + 0.5;
			float cur_y = float(gid.y) + 0.5;
			float cur_z = z0;
			float dt = 1.0;
			for (int s = 0; s < 64; s++) {
				if (s >= clamp(max(gw, gh), 8, 28)) break;
				cur_x += step_x * dt;
				cur_y += step_y * dt;
				cur_z += step_z * dt;
				if (cur_y < 0.0 || cur_y >= float(gh)) break;
				if (params.wrap_x != 0) {
					if (cur_x < 0.0 || cur_x >= float(gw)) cur_x = mod(cur_x + float(gw), float(gw));
				} else if (cur_x < 0.0 || cur_x >= float(gw)) {
					break;
				}
				if (step_z >= 0.0 && cur_z > max_z + z_bias) break;
				int ix = clamp(int(cur_x), 0, gw - 1);
				int iy = clamp(int(cur_y), 0, gh - 1);
				if ((ix != gid.x || iy != gid.y) && z_grid.values[iy * gw + ix] > cur_z + z_bias) {
					if (hit_count < 64) hits[hit_count++] = iy * gw + ix;
					break;
				}
				dt *= 1.07;
			}
		}
	}

	if (hit_count > 0) {
		int unique_ids[64];
		int unique_weights[64];
		int unique_count = 0;
		for (int h = 0; h < 64; h++) {
			if (h >= hit_count) break;
			int found = -1;
			for (int u = 0; u < 64; u++) {
				if (u >= unique_count) break;
				if (unique_ids[u] == hits[h]) { found = u; break; }
			}
			if (found >= 0) unique_weights[found]++;
			else { unique_ids[unique_count] = hits[h]; unique_weights[unique_count] = 1; unique_count++; }
		}
		float step_weight = float(hit_count) / 8.0;
		int cursor = 0;
		float cdf = float(unique_weights[0]);
		for (int k = 0; k < 8; k++) {
			float target = (float(k) + 0.5) * step_weight;
			while (cursor + 1 < unique_count && cdf < target) {
				cursor++;
				cdf += float(unique_weights[cursor]);
			}
			int chosen = unique_ids[cursor];
			slots_y[k] = uint(chosen / gw);
			slots_x[k] = uint(chosen - int(slots_y[k]) * gw);
		}
	}

	coupling_byte = to_byte(float(hit_count) * inv_rays * 255.0);
	coupling.values[idx] = pack_rgba(coupling_byte,
		to_byte((nx * 0.5 + 0.5) * 255.0),
		to_byte((ny * 0.5 + 0.5) * 255.0),
		to_byte(clamp(nz, 0.0, 1.0) * 255.0));
	for (int layer = 0; layer < 4; layer++) {
		int k = layer * 2;
		transfer.values[layer * (gw * gh) + idx] = pack_rgba(
			slots_x[k], slots_y[k], slots_x[k + 1], slots_y[k + 1]);
	}
}

void main() {
	ivec2 gid = ivec2(gl_GlobalInvocationID.xy);
	if (params.mode == 0) bake_z_grid(gid);
	else bake_transfer(gid);
}
