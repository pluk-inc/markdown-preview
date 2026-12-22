#version 300 es
layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_size;
layout(location = 2) in vec2 a_uv;
layout(location = 3) in vec2 a_uvsize;
layout(location = 4) in vec4 a_color;
layout(location = 5) in uint a_kind;
layout(location = 6) in uint a_bits;
uniform vec2 u_viewport;
uniform vec2 u_scroll;
out vec2 v_uv;
out vec2 v_local;
flat out vec2 v_size;
flat out vec4 v_color;
flat out float v_radius;
flat out float v_ring;
flat out float v_second;
flat out uint v_corners;
flat out uint v_kind;
void main() {
  vec2 corner = vec2(float(gl_VertexID & 1), float(gl_VertexID >> 1));
  vec2 p = a_pos + corner * a_size - u_scroll;
  gl_Position = vec4(p.x / u_viewport.x * 2.0 - 1.0, p.y / u_viewport.y * 2.0 - 1.0, 0.0, 1.0);
  bool rect = a_kind == 0u;
  v_uv = a_uv + corner * a_uvsize;
  v_local = corner * a_size;
  v_size = a_size;
  v_color = a_color;
  v_radius = rect ? a_uv.x : a_kind == 3u ? uintBitsToFloat(a_bits) : 0.0;
  v_ring = rect ? a_uv.y : 0.0;
  v_second = rect ? a_uvsize.x : 0.0;
  v_corners = rect ? uint(a_uvsize.y) : 0u;
  v_kind = a_kind;
}
