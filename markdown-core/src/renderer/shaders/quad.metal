#include <metal_stdlib>
using namespace metal;

// One instance = one quad: `base.Quad` in src/base. All positions are device
// pixels, relative to the origin of the display list.
struct Instance {
    packed_float2 pos;
    packed_float2 size;
    packed_float2 uv;      // glyphs: atlas origin in px. rects: x = corner radius in px, y = the width of a line around the rect in px, with nothing inside it (0: all of it). pictures: the place in the texture (0 to 1) at the top left of the quad
    packed_float2 uvsize;  // glyphs: size in the atlas in px. pictures: how much of the texture the quad shows (1: all of it). rects: x = a second corner radius in px, y = the corners that have it (1 top left, 2 top right, 4 bottom left, 8 bottom right; 0: none)
    uint color;            // r,g,b,a bytes; pictures: the corner radius in px, the bits of a float
    uint kind;             // 0 solid rect, 1 gray glyph, 2 color glyph, 3 picture
};

struct Uniforms {
    float2 viewport;       // px
    float2 scroll;         // px, from the origin of the display list
    float2 fade;           // x: how much of each quad shows, 0 to 1; y: not used
};

struct VOut {
    float4 position [[position]];
    float2 uv;
    float2 local;          // px inside the quad
    float2 size [[flat]];
    float4 color [[flat]];
    float radius [[flat]];
    float ring [[flat]];
    float second [[flat]];     // rects: the second radius and its corners
    uint corners [[flat]];
    uint kind [[flat]];
    float fade [[flat]];
};

vertex VOut vs_main(uint vid [[vertex_id]], uint iid [[instance_id]],
                    const device Instance *inst [[buffer(0)]],
                    constant Uniforms &u [[buffer(1)]]) {
    Instance i = inst[iid];
    float2 corner = float2(vid & 1, vid >> 1);
    float2 size = float2(i.size);
    float2 p = float2(i.pos) + corner * size - u.scroll;
    VOut o;
    o.position = float4(p.x / u.viewport.x * 2.0 - 1.0, 1.0 - p.y / u.viewport.y * 2.0, 0.0, 1.0);
    o.uv = float2(i.uv) + corner * float2(i.uvsize);
    o.local = corner * size;
    o.size = size;
    o.color = float4(float(i.color & 0xff), float((i.color >> 8) & 0xff),
                     float((i.color >> 16) & 0xff), float(i.color >> 24)) / 255.0;
    o.radius = i.kind == 0 ? i.uv.x : i.kind == 3 ? as_type<float>(i.color) : 0.0;
    o.ring = i.kind == 0 ? i.uv.y : 0.0;
    o.second = i.kind == 0 ? i.uvsize.x : 0.0;
    o.corners = i.kind == 0 ? uint(i.uvsize.y) : 0;
    o.kind = i.kind;
    o.fade = u.fade.x;
    return o;
}

fragment float4 fs_main(VOut in [[stage_in]],
                        texture2d<float> gray [[texture(0)]],
                        texture2d<float> color [[texture(1)]],
                        texture2d<float> picture [[texture(2)]]) {
    if (in.kind == 1) {
        float a = gray.read(uint2(in.uv)).r * in.color.a;
        return float4(in.color.rgb * a, a) * in.fade;
    }
    if (in.kind == 2) {
        return color.read(uint2(in.uv)) * in.fade;
    }
    // How much of the pixel is inside the round corners.
    float inside = 1.0;
    if (in.radius > 0.0 || in.ring > 0.0 || in.corners != 0) {
        float2 half_size = in.size * 0.5;
        // The radius of the corner of the quarter of the quad that the
        // pixel is in.
        float radius = in.radius;
        uint corner = (in.local.y > half_size.y ? 4u : 1u) << (in.local.x > half_size.x ? 1u : 0u);
        if ((in.corners & corner) != 0) {
            radius = in.second;
        }
        float2 q = abs(in.local - half_size) - (half_size - radius);
        float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
        inside = clamp(0.5 - d, 0.0, 1.0);
        // A line around the rect: less what is inside it by its width.
        if (in.ring > 0.0) {
            inside -= clamp(0.5 - (d + in.ring), 0.0, 1.0);
        }
    }
    if (in.kind == 3) {
        // The part of the texture that the quad shows (all of it, or a
        // part of the pixels of a zoom drawn for a view before, which
        // can reach out of them: nothing shows there). The pixels are
        // premultiplied.
        constexpr sampler smooth(address::clamp_to_edge, filter::linear);
        float in_pixels = all(in.uv >= 0.0) && all(in.uv <= 1.0) ? 1.0 : 0.0;
        return picture.sample(smooth, in.uv) * inside * in_pixels * in.fade;
    }
    float a = in.color.a * inside;
    return float4(in.color.rgb * a, a) * in.fade;
}
