#version 300 es
precision highp float;
precision highp int;
uniform highp sampler2D u_gray;
uniform highp sampler2D u_color;
uniform highp sampler2D u_picture;
uniform float u_fade;
in vec2 v_uv;
in vec2 v_local;
flat in vec2 v_size;
flat in vec4 v_color;
flat in float v_radius;
flat in float v_ring;
flat in float v_second;
flat in uint v_corners;
flat in uint v_kind;
out vec4 color;
void main() {
  if (v_kind == 1u) {
    float a = texelFetch(u_gray, ivec2(v_uv), 0).r * v_color.a;
    color = vec4(v_color.rgb * a, a) * u_fade;
    return;
  }
  if (v_kind == 2u) {
    color = texelFetch(u_color, ivec2(v_uv), 0) * u_fade;
    return;
  }
  float inside = 1.0;
  if (v_radius > 0.0 || v_ring > 0.0 || v_corners != 0u) {
    vec2 half_size = v_size * 0.5;
    float radius = v_radius;
    uint corner = (v_local.y > half_size.y ? 4u : 1u) << (v_local.x > half_size.x ? 1u : 0u);
    if ((v_corners & corner) != 0u) {
      radius = v_second;
    }
    vec2 q = abs(v_local - half_size) - (half_size - radius);
    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    inside = clamp(0.5 - d, 0.0, 1.0);
    if (v_ring > 0.0) {
      inside -= clamp(0.5 - (d + v_ring), 0.0, 1.0);
    }
  }
  if (v_kind == 3u) {
    float in_pixels = all(greaterThanEqual(v_uv, vec2(0.0))) && all(lessThanEqual(v_uv, vec2(1.0))) ? 1.0 : 0.0;
    color = texture(u_picture, v_uv) * inside * in_pixels * u_fade;
    return;
  }
  float a = v_color.a * inside;
  color = vec4(v_color.rgb * a, a) * u_fade;
}
