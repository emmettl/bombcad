// The view is drawn in two passes. The first ray-traces the analytic ground and rigid blocks,
// shaded by the solver's fields, then rasterises the deformable structure's mesh over them
// with a shared depth buffer. The second ray-marches the blast wave in the air, stopping at
// the depth the first pass recorded. Layouts here must match `SceneRenderer.swift`.

#include <metal_stdlib>
using namespace metal;

struct RenderUniforms {
    float4 eye;        // xyz
    float4 right;      // camera basis, pre-scaled by the field of view
    float4 up;
    float4 forward;
    float4 domain;     // xyz = size in metres, w = cell size
    float4 display;    // x = mode (0 now, 1 peak, 2 impulse), y = scale max, z = decades, w = volume opacity
    float4 counts;     // x = boxes, y = gauges, z = charge marker radius (0 hides it), w = volume scale max
    float4 charge;     // xyz = position, w = 1 for the explorer's outlined marker
    float4 sun;        // xyz = direction towards the light
    float4 clip;       // x = near plane, y = far plane, z = 1 to smooth the scene's edges
    float4 highlightLow;   // xyz = low corner of the box to outline, w = 1 to draw it
    float4 highlightHigh;  // xyz = its high corner
    float4 craters[4];     // xy = centre, z = apparent radius, w = depth
    float4 lips[4];        // x = lip crest's height, y = how far the ejecta reach, z = 1 where there
                           // is a crater, w = the crest's radius
};

// The craters a run left, shaded into the ground rather than built: the ground's slope from each
// crater's profile (as `CraterEstimate.change`: a paraboloid bowl up to the original ground at the
// apparent radius, the lip rising on to its crest, the ejecta beyond thinning as r^-3.86), and how
// far into a crater the point is, 1 at the bottom of the bowl, for darkening it. Returns
// (dz/dx, dz/dy, darkness, earth).
static inline float4 craterRelief(float2 p, constant RenderUniforms &u) {
    float2 slope = float2(0.0f);
    float dark = 0.0f;
    float earth = 0.0f;
    for (int n = 0; n < 4; ++n) {
        if (u.lips[n].z < 0.5f) {
            continue;
        }
        float2 offset = p - u.craters[n].xy;
        float r = length(offset);
        float radius = u.craters[n].z;
        float depth = u.craters[n].w;
        float lip = u.lips[n].x;
        float reach = u.lips[n].y;
        float crest = max(u.lips[n].w, radius * 1.0001f);
        if (r >= reach || radius <= 0.0f) {
            continue;
        }
        float2 along = r > 1e-6f ? offset / r : float2(0.0f);
        float rate;
        if (r < radius) {
            float s = r / radius;
            rate = 2.0f * depth * r / (radius * radius);
            dark = max(dark, 1.0f - s * s);
        } else if (r < crest) {
            float s = (r - radius) / (crest - radius);
            rate = 2.0f * lip * (1.0f - s) / (crest - radius);
        } else {
            float edge = pow(crest / reach, 3.86f);
            rate = -lip * 3.86f * pow(crest / r, 3.86f) / r / (1.0f - edge);
        }
        slope += rate * along;
        earth = max(earth, 1.0f - smoothstep(0.85f * reach, reach, r));
    }
    return float4(slope, dark, earth);
}

// The ground's colour and light where it is cratered, from the relief above; returns how much of
// a crater the point is in, for laying its earth back over the air's paint.
static inline float shadeCrater(float2 p, constant RenderUniforms &u, thread float3 &base, thread float &light) {
    float4 relief = craterRelief(p, u);
    if (relief.w <= 0.0f) {
        return 0.0f;
    }
    float3 normal = normalize(float3(-relief.x, -relief.y, 1.0f));
    float3 earth = float3(0.45f, 0.39f, 0.32f) * (1.0f - 0.35f * relief.z);
    base = mix(base, earth, relief.w);
    light = mix(light, 0.40f + 0.60f * max(dot(normal, u.sun.xyz), 0.0f), relief.w);
    return relief.w;
}

struct MeshUniforms {
    float4 eye;
    float4 right;       // unit camera basis
    float4 up;
    float4 forward;
    float4 projection;  // x, y = focal scales, z = near, w = far
    float4 lattice;     // xyz = origin, w = element size
    float4 dims;        // xyz = lattice cells, w = floats of state per element
    float4 sun;         // xyz = towards the light; w = 1 for the sun's own view (`sunView`)
};

// A world point in clip space: through the eye's perspective, or, for the sun's view that draws the
// shadow map (`sun.w` 1), straight along the sun's rays: an orthographic view with `projection`'s
// x and y the reciprocals of its half-width and half-height and depth from 0 at the eye to 1 at `w`.
static inline float4 projectMesh(float3 world, constant MeshUniforms &u) {
    float3 relative = world - u.eye.xyz;
    float3 view = float3(dot(relative, u.right.xyz), dot(relative, u.up.xyz), dot(relative, u.forward.xyz));
    if (u.sun.w > 0.5f) {
        return float4(view.x * u.projection.x, view.y * u.projection.y, view.z / u.projection.w, 1.0f);
    }
    float near = u.projection.z;
    float far = u.projection.w;
    return float4(view.x * u.projection.x, view.y * u.projection.y, far / (far - near) * (view.z - near), view.z);
}

// The side of the shadow map, texels (`SceneRenderer.shadowMapSize`).
constant float shadowMapSize = 2048.0f;

// How much of the sun reaches `world`, from 0 in shadow to 1, by the shadow map that the deforming
// structure, the freestanding objects and the blocks were drawn into from the sun (`sunView`), so that
// a structure casts a shadow and receives one. Four filtered taps soften the edge over about two
// texels. 1 everywhere when the frame drew no map (`sunView.sun.w` 0) and outside the map. The point
// is moved off its surface along `normal` by a texel and a half against self-shadowing.
static inline float sunlit(float3 world, float3 normal, constant MeshUniforms &s, depth2d<float> map) {
    if (s.sun.w < 0.5f) {
        return 1.0f;
    }
    float texelWorld = 2.0f / (s.projection.x * shadowMapSize);
    float4 c = projectMesh(world + normal * (1.5f * texelWorld), s);
    float2 uv = float2(0.5f + 0.5f * c.x, 0.5f - 0.5f * c.y);
    if (any(uv < float2(0.0f)) || any(uv > float2(1.0f)) || c.z >= 1.0f) {
        return 1.0f;
    }
    constexpr sampler compare(filter::linear, address::clamp_to_edge, compare_func::less_equal);
    float reference = c.z - 1.5f * texelWorld / s.projection.w;
    float texel = 1.0f / shadowMapSize;
    float lit = 0.0f;
    lit += map.sample_compare(compare, uv + float2(-0.5f, -0.5f) * texel, reference);
    lit += map.sample_compare(compare, uv + float2(0.5f, -0.5f) * texel, reference);
    lit += map.sample_compare(compare, uv + float2(-0.5f, 0.5f) * texel, reference);
    lit += map.sample_compare(compare, uv + float2(0.5f, 0.5f) * texel, reference);
    return 0.25f * lit;
}

// Matches `StructureNode` in Structure.metal.
struct MeshNode {
    packed_float3 displacement;
    float mass;
    packed_float3 velocity;
    uint flags;
};

struct BoxData {
    float4 low;
    float4 high;
};

struct VertexOut {
    float4 position [[position]];
    float2 ndc;
};

vertex VertexOut fullscreenVertex(uint vertexID [[vertex_id]]) {
    float2 corner = float2((vertexID << 1) & 2, vertexID & 2);
    VertexOut out;
    out.position = float4(corner * 2.0f - 1.0f, 0.0f, 1.0f);
    out.ndc = corner * 2.0f - 1.0f;
    return out;
}

static inline float3 heat(float t) {
    const float3 stops[6] = {
        float3(0.05f, 0.04f, 0.22f), float3(0.30f, 0.07f, 0.50f), float3(0.67f, 0.14f, 0.42f),
        float3(0.92f, 0.33f, 0.16f), float3(0.99f, 0.68f, 0.10f), float3(0.99f, 0.98f, 0.70f),
    };
    float x = clamp(t, 0.0f, 1.0f) * 5.0f;
    int i = min(int(x), 4);
    return mix(stops[i], stops[i + 1], x - float(i));
}

// Maps a value onto [0, 1] logarithmically: `scaleMax` -> 1, `decades` below it -> 0.
static inline float logScale(float value, float scaleMax, float decades) {
    return clamp(1.0f + log10(max(value, 1e-12f) / scaleMax) / decades, 0.0f, 1.0f);
}

// The sky at the horizon, where the far ground's haze meets it (`skyColour`, `hazed`).
constant float3 horizonSky = float3(0.62f, 0.70f, 0.80f);

// The sky along `direction`: pale at the horizon, deeper blue overhead, as before 24 December
// 2026, with a soft glow about the sun and its disc, so a view that takes in the sky has a light in
// it that the scene's shading agrees with.
static inline float3 skyColour(float3 direction, float3 sun) {
    float3 colour = mix(horizonSky, float3(0.22f, 0.36f, 0.62f), clamp(direction.z * 1.6f, 0.0f, 1.0f));
    float towards = max(dot(direction, sun), 0.0f);
    colour += float3(1.00f, 0.90f, 0.72f) * (0.22f * pow(towards, 12.0f) + smoothstep(0.9993f, 0.9997f, towards));
    return colour;
}

// The far ground faded into the horizon's sky with distance `t` in metres, so that the ground
// plane outside the domain meets the sky without a hard line and its grid's lines do not crowd
// into a bright band there. Half gone at about 2 km.
static inline float3 hazed(float3 colour, float t) {
    return mix(colour, horizonSky, 1.0f - exp(-t / 3000.0f));
}

// How much of a 10 m grid line's contrast to keep where a cell spans `cellsPerPixel` of a pixel:
// all of it where the cells are tens of pixels across, none where they are under three, past which
// the lines alias into a moiré and, averaged, lighten the whole ground.
static inline float gridFade(float2 cellsPerPixel) {
    return 1.0f - smoothstep(0.12f, 0.35f, max(cellsPerPixel.x, cellsPerPixel.y));
}

// The sky's light on a surface, besides the sun's: 0.50 everywhere, as before, but a little more
// (up to 0.06) on faces turned one way across the sun's bearing and less on those turned the other,
// so the two sides of a block that the sun does not reach no longer read as the same flat grey.
static inline float skyFill(float3 normal, float3 sun) {
    float2 across = float2(-sun.y, sun.x);
    float length2 = dot(across, across);
    if (length2 < 1e-6f) {
        return 0.50f;
    }
    return 0.50f + 0.06f * dot(normal.xy, across * rsqrt(length2));
}

static inline bool hitBox(float3 origin, float3 inverseDirection, float3 low, float3 high,
                          thread float &distance, thread float3 &normal) {
    float3 t0 = (low - origin) * inverseDirection;
    float3 t1 = (high - origin) * inverseDirection;
    float3 nearT = min(t0, t1);
    float3 farT = max(t0, t1);
    float enter = max(nearT.x, max(nearT.y, nearT.z));
    float leave = min(farT.x, min(farT.y, farT.z));
    if (enter > leave || enter <= 0.0f) {
        return false;
    }
    distance = enter;
    normal = float3(0.0f);
    if (enter == nearT.x) {
        normal.x = inverseDirection.x > 0.0f ? -1.0f : 1.0f;
    } else if (enter == nearT.y) {
        normal.y = inverseDirection.y > 0.0f ? -1.0f : 1.0f;
    } else {
        normal.z = inverseDirection.z > 0.0f ? -1.0f : 1.0f;
    }
    return true;
}

// The explorer's charge marker's dark ring, as a share of the marker's radius
// (ExplorerColours.markerOutlineScale).
constant float markerOutline = 1.35f;

static inline bool hitSphere(float3 origin, float3 direction, float3 centre, float radius,
                             thread float &distance) {
    float3 offset = origin - centre;
    float b = dot(offset, direction);
    float c = dot(offset, offset) - radius * radius;
    float discriminant = b * b - c;
    if (discriminant < 0.0f) {
        return false;
    }
    float t = -b - sqrt(discriminant);
    if (t <= 0.0f) {
        return false;
    }
    distance = t;
    return true;
}

// The blocks in columns, for scenes of many (a district's map buildings): a grid over their
// footprints, each column listing the blocks over it (`starts` a column's first entry in `items`,
// one more than the columns). A ray walks the columns it crosses, nearest first.
struct BoxGrid {
    float4 frame;   // the grid's south-west corner (x, y), its column width, the blocks' top
    uint4 dims;     // columns along x and y; 1 to walk the grid, 0 to test every block
};

// The nearest block the ray meets (with `first`, the first it meets, for a shadow), testing only the blocks
// over the columns it crosses: a block it meets is over the column where it meets it, so once the
// nearest so far lies before the ray leaves a column, none further can be nearer.
static inline int gridHit(float3 origin, float3 direction, const device BoxData *boxes,
                          constant BoxGrid &g, const device uint *starts, const device uint *items, bool first,
                          thread float &nearest, thread float3 &nearestNormal) {
    float3 inverseDirection = 1.0f / direction;
    float width = g.frame.z;
    int2 columns = int2(g.dims.xy);
    float3 low = float3(g.frame.xy, -1.0e9f);
    float3 high = float3(g.frame.xy + float2(columns) * width, g.frame.w);
    float3 t0 = (low - origin) * inverseDirection;
    float3 t1 = (high - origin) * inverseDirection;
    float3 nearT = min(t0, t1);
    float3 farT = max(t0, t1);
    float enter = max(max(nearT.x, nearT.y), max(nearT.z, 0.0f));
    float leave = min(farT.x, min(farT.y, farT.z));
    if (enter > leave) {
        return -1;
    }
    float2 start = (origin.xy + enter * direction.xy - g.frame.xy) / width;
    int2 cell = clamp(int2(floor(start)), int2(0), columns - 1);
    int2 step = int2(direction.x >= 0.0f ? 1 : -1, direction.y >= 0.0f ? 1 : -1);
    float2 next = (g.frame.xy + float2(cell + max(step, int2(0))) * width - origin.xy) * inverseDirection.xy;
    float2 delta = abs(width * inverseDirection.xy);
    int found = -1;
    for (int walked = 0; walked < 4096; ++walked) {
        uint begin = starts[cell.x + columns.x * cell.y];
        uint end = starts[cell.x + columns.x * cell.y + 1];
        for (uint e = begin; e < end; ++e) {
            uint n = items[e];
            float distance;
            float3 normal;
            if (hitBox(origin, inverseDirection, boxes[n].low.xyz, boxes[n].high.xyz, distance, normal)
                && (distance < nearest || (distance == nearest && int(n) < found))) {
                if (first) {
                    return int(n);
                }
                nearest = distance;
                nearestNormal = normal;
                found = int(n);
            }
        }
        float exit = min(next.x, next.y);
        if (found >= 0 && nearest <= exit) {
            break;
        }
        if (exit > leave) {
            break;
        }
        if (next.x < next.y) {
            cell.x += step.x;
            next.x += delta.x;
        } else {
            cell.y += step.y;
            next.y += delta.y;
        }
        if (any(cell < int2(0)) || any(cell >= columns)) {
            break;
        }
    }
    return found;
}

static inline bool occluded(float3 origin, float3 direction, const device BoxData *boxes, int boxCount,
                            constant BoxGrid &g, const device uint *starts, const device uint *items) {
    float3 inverseDirection = 1.0f / direction;
    if (g.dims.z != 0) {
        float nearest = 1.0e9f;
        float3 normal;
        return gridHit(origin, direction, boxes, g, starts, items, true, nearest, normal) >= 0;
    }
    for (int n = 0; n < boxCount; ++n) {
        float distance;
        float3 normal;
        if (hitBox(origin, inverseDirection, boxes[n].low.xyz, boxes[n].high.xyz, distance, normal)) {
            return true;
        }
    }
    return false;
}

// The farthest from a block's foot that its contact shade reaches, m (`groundOcclusion`).
constant float contactReach = 3.0f;

// How much the sky is hidden from a point on the ground by the blocks standing on it, from 0 in the
// open to 1 at a wall's foot: a contact shade that fades over half the block's height, at most
// `contactReach`, so the blocks sit on the ground rather than float over it. Illustrative, not a
// calculation of the sky's view. Through the grid, only the columns within reach are searched,
// which find every block a loop over them all would, so the two draw alike.
static inline float groundOcclusion(float2 p, const device BoxData *boxes, int boxCount, constant BoxGrid &g,
                                    const device uint *starts, const device uint *items) {
    float occlusion = 0.0f;
    if (g.dims.z != 0) {
        float width = g.frame.z;
        int2 columns = int2(g.dims.xy);
        float2 far = g.frame.xy + float2(columns) * width;
        if (any(p < g.frame.xy - contactReach) || any(p > far + contactReach)) {
            return 0.0f;
        }
        int2 first = clamp(int2(floor((p - contactReach - g.frame.xy) / width)), int2(0), columns - 1);
        int2 last = clamp(int2(floor((p + contactReach - g.frame.xy) / width)), int2(0), columns - 1);
        for (int j = first.y; j <= last.y; ++j) {
            for (int i = first.x; i <= last.x; ++i) {
                uint begin = starts[i + columns.x * j];
                uint end = starts[i + columns.x * j + 1];
                for (uint e = begin; e < end; ++e) {
                    BoxData box = boxes[items[e]];
                    if (box.low.z > 0.05f) {
                        continue;
                    }
                    float reach = clamp(0.5f * box.high.z, 0.3f, contactReach);
                    float2 outside = max(max(box.low.xy - p, p - box.high.xy), float2(0.0f));
                    occlusion = max(occlusion, 1.0f - smoothstep(0.0f, reach, length(outside)));
                }
            }
        }
        return occlusion;
    }
    for (int n = 0; n < boxCount; ++n) {
        BoxData box = boxes[n];
        if (box.low.z > 0.05f) {
            continue;
        }
        float reach = clamp(0.5f * box.high.z, 0.3f, contactReach);
        float2 outside = max(max(box.low.xy - p, p - box.high.xy), float2(0.0f));
        occlusion = max(occlusion, 1.0f - smoothstep(0.0f, reach, length(outside)));
    }
    return occlusion;
}

// Colour of a lit surface point, tinted by the field channel the display mode selects.
// The tint is only lightly shaded so that shadows do not distort the data.
static inline float3 fieldTint(float3 base, float light, float4 field, constant RenderUniforms &u) {
    int mode = int(u.display.x);
    float value = mode == 0 ? field.r : (mode == 1 ? field.g : field.b);
    float t = logScale(value, u.display.y, u.display.z);
    float dataLight = 0.78f + 0.22f * light;
    float3 colour = mix(base * light, heat(t) * dataLight, smoothstep(0.0f, 0.12f, t) * 0.92f);
    if (mode == 0 && value < 0.0f) {
        // Negative phase (suction) in blue.
        float suction = logScale(-value, u.display.y * 0.3f, u.display.z);
        colour = mix(colour, float3(0.10f, 0.35f, 0.85f) * dataLight, smoothstep(0.0f, 0.3f, suction) * 0.7f);
    }
    return colour;
}

struct SceneOut {
    float4 colour [[color(0)]];
    float depth [[depth(any)]];
};

// Depth-buffer value of a point at view-space distance `z` along the camera axis.
static inline float depthFromView(float z, float near, float far) {
    return far / (far - near) * (1.0f - near / z);
}

static inline float viewFromDepth(float depth, float near, float far) {
    return near / (1.0f - depth * (far - near) / far);
}

fragment SceneOut sceneFragment(VertexOut in [[stage_in]],
                                constant RenderUniforms &u [[buffer(0)]],
                                const device BoxData *boxes [[buffer(1)]],
                                const device float4 *gauges [[buffer(2)]],
                                constant BoxGrid &boxGrid [[buffer(3)]],
                                const device uint *gridStarts [[buffer(4)]],
                                const device uint *gridItems [[buffer(5)]],
                                constant MeshUniforms &sunView [[buffer(6)]],
                                texture3d<float> field [[texture(0)]],
                                depth2d<float> shadowMap [[texture(1)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);

    float3 origin = u.eye.xyz;
    float3 direction = normalize(u.forward.xyz + in.ndc.x * u.right.xyz + in.ndc.y * u.up.xyz);
    float3 inverseDirection = 1.0f / direction;
    float3 domain = u.domain.xyz;
    float cellSize = u.domain.w;
    float3 sun = u.sun.xyz;
    int boxCount = int(u.counts.x);
    int gaugeCount = int(u.counts.y);

    // Background sky.
    float3 colour = skyColour(direction, sun);
    float nearest = 1.0e9f;

    // Ground plane z = 0.
    if (direction.z < 0.0f) {
        float t = -origin.z / direction.z;
        if (t > 0.0f) {
            nearest = t;
            float3 p = origin + t * direction;
            bool inside = p.x >= 0.0f && p.y >= 0.0f && p.x <= domain.x && p.y <= domain.y;
            float3 base = inside ? float3(0.46f, 0.47f, 0.49f) : float3(0.33f, 0.34f, 0.36f);
            // 10 m grid, antialiased with screen-space derivatives, and faded out where it would
            // crowd into a moiré towards the horizon.
            float2 cell = p.xy / 10.0f;
            float2 cellsPerPixel = fwidth(cell);
            float2 line = abs(fract(cell - 0.5f) - 0.5f) / max(cellsPerPixel, 1e-5f);
            float grid = (1.0f - clamp(min(line.x, line.y), 0.0f, 1.0f)) * gridFade(cellsPerPixel);
            base = mix(base, base * 1.3f, grid * (inside ? 0.6f : 0.3f));
            float light = 0.45f + 0.55f * max(sun.z, 0.0f);
            float crater = inside ? shadeCrater(p.xy, u, base, light) : 0.0f;
            // In the blocks' shadow, by a ray, or the structure's, by the shadow map.
            float sunReaches = occluded(p + float3(0.0f, 0.0f, 0.01f), sun, boxes, boxCount, boxGrid, gridStarts, gridItems)
                ? 0.0f : sunlit(p, float3(0.0f, 0.0f, 1.0f), sunView, shadowMap);
            light *= 0.62f + 0.38f * sunReaches;
            // The blocks' contact shade at their feet (`groundOcclusion`).
            light *= 1.0f - 0.35f * groundOcclusion(p.xy, boxes, boxCount, boxGrid, gridStarts, gridItems);
            colour = base * light;
            if (inside) {
                float3 uvw = float3(p.xy, 0.5f * cellSize) / domain;
                colour = fieldTint(base, light, field.sample(linearSampler, uvw), u);
                // The crater's earth over the paint, so that it reads once the run has left it.
                colour = mix(colour, base * light, 0.7f * crater);
            } else {
                colour = hazed(colour, t);
            }
        }
    }

    // Blocks: the nearest, by the grid's columns or among them all.
    int hit = -1;
    float3 normal = float3(0.0f);
    if (boxGrid.dims.z != 0) {
        hit = gridHit(origin, direction, boxes, boxGrid, gridStarts, gridItems, false, nearest, normal);
    } else {
        for (int n = 0; n < boxCount; ++n) {
            float t;
            float3 faceNormal;
            if (hitBox(origin, inverseDirection, boxes[n].low.xyz, boxes[n].high.xyz, t, faceNormal) && t < nearest) {
                nearest = t;
                normal = faceNormal;
                hit = n;
            }
        }
    }
    if (hit >= 0) {
        int n = hit;
        float t = nearest;
        float3 p = origin + t * direction;
        // Sample half a cell inside the wall, where solid cells hold the adjacent air values.
        float3 uvw = (p - normal * 0.5f * cellSize) / domain;
        float diffuse = max(dot(normal, sun), 0.0f);
        if (diffuse > 0.0f && occluded(p + normal * 0.01f, sun, boxes, boxCount, boxGrid, gridStarts, gridItems)) {
            diffuse = 0.0f;
        }
        if (diffuse > 0.0f) {
            diffuse *= sunlit(p, normal, sunView, shadowMap);
        }
        // Faint storey lines give the blocks a sense of scale.
        // They fade out where storeys are under a few pixels apart, where they would alias.
        float storeys = p.z / 3.0f;
        float storey = normal.z == 0.0f
            ? smoothstep(0.42f, 0.5f, abs(fract(storeys) - 0.5f)) * (1.0f - smoothstep(0.12f, 0.35f, fwidth(storeys)))
            : 0.0f;
        // A wall darkens a little towards its foot where it stands on the ground, as the ground
        // darkens towards it (`groundOcclusion`): over its lowest metre and a half, or half its
        // height if less.
        float foot = 0.0f;
        if (normal.z == 0.0f && boxes[n].low.z <= 0.05f) {
            float reach = clamp(0.5f * boxes[n].high.z, 0.3f, 1.5f);
            foot = 1.0f - smoothstep(0.0f, reach, p.z - boxes[n].low.z);
        }
        float light = (skyFill(normal, sun) + 0.50f * diffuse) * (1.0f - 0.10f * storey) * (1.0f - 0.25f * foot);
        // An envelope's one-way damage, when judged: none, glass broken alone, then moderate,
        // heavy, hazardous and failed.
        // EnvelopeDamageColour.palette; a test keeps the two the same.
        const float3 damage[6] = {
            float3(0.851f, 0.910f, 0.824f), float3(0.310f, 0.659f, 0.878f), float3(0.949f, 0.871f, 0.227f),
            float3(0.878f, 0.541f, 0.000f), float3(0.702f, 0.227f, 0.039f), float3(0.420f, 0.118f, 0.333f)};
        // An exposure-only building by its walls' construction, a plain block neutral
        // (MaterialAppearance.colour in allCases' order, from code 1; a test keeps the two the same).
        const float3 looks[8] = {
            float3(0.80f, 0.79f, 0.76f), float3(0.30f, 0.36f, 0.46f), float3(0.76f, 0.79f, 0.82f),
            float3(0.55f, 0.74f, 0.74f), float3(0.66f, 0.50f, 0.34f), float3(0.64f, 0.40f, 0.31f),
            float3(0.73f, 0.71f, 0.66f), float3(0.72f, 0.72f, 0.72f)};
        int look = int(boxes[n].high.w + 0.5f);
        float3 base = look >= 1 && look <= 8 ? looks[look - 1] : float3(0.72f, 0.72f, 0.72f);
        // Drawn in its own colour, lit but without the air's paint, which would hide it.
        int code = int(boxes[n].low.w + 0.5f);
        // A building side's glass chance, in eighths, from 16 up: three bits a side, −x, +x, −y,
        // +y; a roof its worst side's (EnvelopeChanceColour; a test keeps the ramps the same).
        const float3 chance[8] = {
            float3(0.992f, 0.906f, 0.145f), float3(0.627f, 0.855f, 0.224f), float3(0.290f, 0.757f, 0.427f),
            float3(0.122f, 0.631f, 0.529f), float3(0.153f, 0.498f, 0.557f), float3(0.212f, 0.361f, 0.553f),
            float3(0.275f, 0.196f, 0.494f), float3(0.267f, 0.005f, 0.329f)};
        // The explorer's warm scale for the same chances, codes 4096 higher (ExplorerColours.warmRamp).
        const float3 warm[8] = {
            float3(0.930f, 0.925f, 0.900f), float3(0.996f, 0.894f, 0.596f), float3(0.996f, 0.800f, 0.400f),
            float3(0.992f, 0.682f, 0.263f), float3(0.969f, 0.529f, 0.169f), float3(0.918f, 0.373f, 0.122f),
            float3(0.812f, 0.208f, 0.098f), float3(0.659f, 0.055f, 0.106f)};
        if (code >= 16) {
            bool warmScale = code >= 16 + 4096;
            int sides = (code - 16) & 4095;
            int eighth = 0;
            if (abs(normal.x) > 0.5f) {
                eighth = (sides >> (normal.x > 0.0f ? 3 : 0)) & 7;
            } else if (abs(normal.y) > 0.5f) {
                eighth = (sides >> (normal.y > 0.0f ? 9 : 6)) & 7;
            } else {
                for (int side = 0; side < 4; ++side) { eighth = max(eighth, (sides >> (3 * side)) & 7); }
            }
            colour = (warmScale ? warm[eighth] : chance[eighth]) * light;
        } else if (code >= 8 && code <= 10) {
            // Whether finer cells could flip it: settled, in doubt, likely different
            // (EnvelopeDoubtColour; a test keeps the two the same).
            const float3 doubt[3] = {
                float3(0.780f, 0.800f, 0.820f), float3(0.929f, 0.502f, 0.098f), float3(0.533f, 0.200f, 0.600f)};
            colour = doubt[code - 8] * light;
        } else if (code == 11) {
            // The explorer's "about the same" against a pinned picture: a warm grey that stays apart
            // from its blue for better (ExplorerColours.sameColour; a test keeps the two the same).
            colour = float3(0.600f, 0.580f, 0.540f) * light;
        } else {
            colour = code >= 1 && code <= 6
                ? damage[code - 1] * light
                : fieldTint(base, light, field.sample(linearSampler, uvw), u);
        }
    }

    // Gauge markers and the charge marker.
    for (int n = 0; n < gaugeCount; ++n) {
        float t;
        if (hitSphere(origin, direction, gauges[n].xyz, gauges[n].w, t) && t < nearest) {
            nearest = t;
            float3 normal = normalize(origin + t * direction - gauges[n].xyz);
            colour = float3(0.10f, 0.80f, 0.90f) * (0.55f + 0.45f * max(dot(normal, sun), 0.0f));
        }
    }
    if (u.counts.z > 0.0f && u.charge.w > 0.5f) {
        // The explorer's marker, apart from its warm scale and the wave's colours: a bright aqua ball
        // in a dark ring a third of its radius wide, whatever the view (ExplorerColours.marker and
        // markerOutline; a test keeps the two the same).
        float t;
        if (hitSphere(origin, direction, u.charge.xyz, u.counts.z, t) && t < nearest) {
            nearest = t;
            float3 normal = normalize(origin + t * direction - u.charge.xyz);
            colour = float3(0.100f, 1.000f, 0.850f) * (0.6f + 0.4f * max(dot(normal, sun), 0.0f));
        } else if (hitSphere(origin, direction, u.charge.xyz, markerOutline * u.counts.z, t) && t < nearest) {
            nearest = t;
            colour = float3(0.040f, 0.050f, 0.070f);
        }
    } else if (u.counts.z > 0.0f) {
        float t;
        if (hitSphere(origin, direction, u.charge.xyz, u.counts.z, t) && t < nearest) {
            nearest = t;
            float3 normal = normalize(origin + t * direction - u.charge.xyz);
            colour = float3(0.95f, 0.15f, 0.10f) * (0.55f + 0.45f * max(dot(normal, sun), 0.0f));
        }
    }

    SceneOut out;
    out.colour = float4(colour, 1.0f);
    out.depth = nearest < 1.0e8f
        ? depthFromView(nearest * dot(direction, u.forward.xyz), u.clip.x, u.clip.y) : 1.0f;
    return out;
}

struct MeshOut {
    float4 position [[position]];
    float3 world;
    float damage [[flat]];
    // The element's material: display RGB under full light, and in w its highlight's strength
    // (`MaterialAppearance`).
    float4 appearance [[flat]];
};

// Entries in a material palette, as `MaterialAppearance.paletteSize`.
constant uint paletteSize = 16;

// Which shells a draw takes: all of them, all but the glass, or the glass alone.
constant uint drawAll = 0;
constant uint drawOpaque = 1;
constant uint drawGlass = 2;

// Draws the outer faces of the structure's elements, pulled straight from the solver's buffers:
// 36 vertices per element, with hidden and eroded faces collapsed to nothing.
vertex MeshOut structureVertex(uint vertexID [[vertex_id]],
                               uint instanceID [[instance_id]],
                               const device uint *instances [[buffer(0)]],
                               const device MeshNode *nodes [[buffer(1)]],
                               const device uchar *flags [[buffer(2)]],
                               const device float *states [[buffer(3)]],
                               constant MeshUniforms &u [[buffer(4)]],
                               const device uint *nodeMap [[buffer(5)]],
                               const device uchar *materialIndex [[buffer(6)]],
                               constant float4 *palette [[buffer(7)]],
                               constant uint &indexed [[buffer(8)]]) {
    MeshOut out;
    out.position = float4(0.0f, 0.0f, 0.0f, 1.0f);
    out.world = float3(0.0f);
    out.damage = 0.0f;
    // The low four bits are the material; bits 4 to 6 mark mortar joints.
    out.appearance = palette[indexed != 0u ? uint(materialIndex[instanceID] & uchar(15)) : 0u];

    int3 dims = int3(u.dims.xyz);
    int element = int(instances[instanceID]);
    uint flag = flags[element];
    int3 cell = int3(element % dims.x, (element / dims.x) % dims.y, element / (dims.x * dims.y));
    uint face = vertexID / 6;
    uint axis = face >> 1;
    uint side = face & 1u;
    const uint2 quad[6] = {uint2(0, 0), uint2(1, 0), uint2(1, 1), uint2(0, 0), uint2(1, 1), uint2(0, 1)};
    uint2 corner = quad[vertexID % 6];
    int3 offset = int3(0);
    offset[axis] = int(side);
    offset[(axis + 1) % 3] = int(corner.x);
    offset[(axis + 2) % 3] = int(corner.y);
    int nodesX = dims.x + 1;
    int nodesY = dims.y + 1;

    float3 world;
    if (flag == 1) {
        // Intact element: draw only faces that are not shared with another intact element.
        int3 outward = int3(0);
        outward[axis] = side == 0 ? -1 : 1;
        int3 neighbour = cell + outward;
        if (all(neighbour >= 0) && all(neighbour < dims)
            && flags[neighbour.x + dims.x * (neighbour.y + dims.y * neighbour.z)] == 1) {
            return out;
        }
        int3 point = cell + offset;
        MeshNode node = nodes[nodeMap[point.x + nodesX * (point.y + nodesY * point.z)]];
        world = u.lattice.xyz + float3(point) * u.lattice.w + float3(node.displacement);
        out.damage = states[instanceID * uint(u.dims.w) + 7];
    } else if (flag == 2) {
        // Failed element: a small lump of rubble at the middle of its (now free) nodes.
        float3 centre = float3(0.0f);
        for (int a = 0; a < 8; ++a) {
            int3 point = cell + int3(a & 1, (a >> 1) & 1, (a >> 2) & 1);
            MeshNode node = nodes[nodeMap[point.x + nodesX * (point.y + nodesY * point.z)]];
            centre += 0.125f * (u.lattice.xyz + float3(point) * u.lattice.w + float3(node.displacement));
        }
        world = centre + (float3(offset) - 0.5f) * (0.6f * u.lattice.w);
        out.damage = 2.0f;
    } else {
        return out;
    }

    out.position = projectMesh(world, u);
    out.world = world;
    return out;
}

// Matches `ShellNode` and `ShellElement` in Shell.metal.
struct ShellMeshNode {
    packed_float3 displacement;
    float mass;
    packed_float3 velocity;
    uint flags;
    packed_float3 spin;
    float inertia;
    float4 rotation;
};

struct ShellMeshElement {
    uint node[4];
    uint axis;
    uint material;
    uint barCount;
    float thickness;
    float a;
    float b;
    int shield[2];
    uint pane;
};

// Draws each shell as the slab it stands for: a box between its two faces, which lie half its
// thickness either side of the midsurface along the directors. A failed shell becomes a small
// lump of rubble at the middle of its nodes.
vertex MeshOut shellVertex(uint vertexID [[vertex_id]],
                           uint instanceID [[instance_id]],
                           const device ShellMeshElement *elements [[buffer(0)]],
                           const device ShellMeshNode *nodes [[buffer(1)]],
                           const device uchar *flags [[buffer(2)]],
                           const device float *damage [[buffer(3)]],
                           constant MeshUniforms &u [[buffer(4)]],
                           const device float4 *reference [[buffer(5)]],
                           constant uint &transparentMaterials [[buffer(6)]],
                           constant uint &draw [[buffer(7)]],
                           constant float4 *palette [[buffer(8)]]) {
    MeshOut out;
    out.position = float4(0.0f, 0.0f, 0.0f, 1.0f);
    out.world = float3(0.0f);
    out.damage = 0.0f;
    out.appearance = float4(0.0f);
    uint flag = flags[instanceID];
    if (flag == 0) {
        return out;
    }
    ShellMeshElement el = elements[instanceID];
    out.appearance = palette[min(el.material, paletteSize - 1u)];
    // Steel thinner than a few millimetres is profiled cladding, lighter as galvanised sheet reads
    // (`MaterialAppearance.sheeting`, `sheetingThickness`).
    if (out.appearance.w > 0.2f && el.thickness < 0.004f) {
        out.appearance = float4(0.76f, 0.79f, 0.82f, 0.30f);
    }
    bool glass = ((transparentMaterials >> min(el.material, 31u)) & 1u) != 0u;
    if ((draw == drawOpaque && glass) || (draw == drawGlass && !glass)) {
        return out;
    }
    // A pane is a sheet: blended, its thin sides and its second face would stack up into
    // grid lines and moiré between neighbouring elements, so only its first face is drawn.
    if (draw == drawGlass && (flag == 1 || flag == 3) && vertexID >= 6) {
        return out;
    }
    float3 normal = float3(0.0f);
    if (el.axis == 3u) {
        // At a pitch: square to its first and second edges, from its reference corners.
        float3 origin = reference[el.node[0]].xyz;
        normal = normalize(cross(reference[el.node[1]].xyz - origin, reference[el.node[3]].xyz - origin));
    } else {
        normal[el.axis] = 1.0f;
    }
    // Box corners: the four nodes on the lower face, then on the upper.
    const uint faces[6][4] = {{0, 1, 2, 3}, {4, 5, 6, 7}, {0, 1, 5, 4}, {1, 2, 6, 5}, {2, 3, 7, 6}, {3, 0, 4, 7}};
    const uint triangle[6] = {0, 1, 2, 0, 2, 3};
    uint corner = faces[vertexID / 6][triangle[vertexID % 6]];
    uint c = corner & 3u;
    float side = corner < 4 ? -1.0f : 1.0f;
    float3 world;
    if (flag == 1 || flag == 3) {
        ShellMeshNode node = nodes[el.node[c]];
        float4 q = node.rotation;
        float3 t = 2.0f * cross(q.xyz, normal);
        float3 director = normal + q.w * t + cross(q.xyz, t);
        world = reference[el.node[c]].xyz + float3(node.displacement) + side * 0.5f * el.thickness * director;
        out.damage = damage[instanceID];
    } else {
        float3 centre = float3(0.0f);
        for (uint n = 0; n < 4; ++n) {
            centre += 0.25f * (reference[el.node[n]].xyz + float3(nodes[el.node[n]].displacement));
        }
        float size = 0.3f * min(min(el.a, el.b), max(el.thickness, 0.05f) * 2.0f);
        float3 offset = float3((c == 1 || c == 2) ? 0.5f : -0.5f, c >= 2 ? 0.5f : -0.5f, 0.5f * side);
        world = centre + offset * size;
        out.damage = 2.0f;
    }
    out.position = projectMesh(world, u);
    out.world = world;
    return out;
}

// Matches `BeamElement` in Shell.metal.
struct BeamMeshElement {
    uint node[2];
    uint axis;
    uint material;
    float width;
    float depth;
    float length;
    uint barCount;
    float tieRatio;
    float padding0;
    float padding1;
};

// Draws each beam as the bar it stands for: a box around its centreline, its section carried by
// the rotated section axes at each end.
vertex MeshOut beamVertex(uint vertexID [[vertex_id]],
                          uint instanceID [[instance_id]],
                          const device BeamMeshElement *beams [[buffer(0)]],
                          const device ShellMeshNode *nodes [[buffer(1)]],
                          const device uchar *flags [[buffer(2)]],
                          const device float *damage [[buffer(3)]],
                          constant MeshUniforms &u [[buffer(4)]],
                          const device float4 *reference [[buffer(5)]],
                          constant float4 *palette [[buffer(8)]]) {
    MeshOut out;
    out.position = float4(0.0f, 0.0f, 0.0f, 1.0f);
    out.world = float3(0.0f);
    out.damage = 0.0f;
    out.appearance = float4(0.0f);
    uint flag = flags[instanceID];
    if (flag != 1 && flag != 3) {
        return out;
    }
    BeamMeshElement beam = beams[instanceID];
    out.appearance = palette[min(beam.material, paletteSize - 1u)];
    float3 e2 = float3(0.0f);
    float3 e3 = float3(0.0f);
    e2[(beam.axis + 1) % 3] = 1.0f;
    e3[(beam.axis + 2) % 3] = 1.0f;
    // Box corners: bit 0 picks the end, bits 1 and 2 the side of the section.
    const uint faces[6][4] = {{0, 2, 6, 4}, {1, 3, 7, 5}, {0, 1, 3, 2}, {4, 5, 7, 6}, {0, 1, 5, 4}, {2, 3, 7, 6}};
    const uint triangle[6] = {0, 1, 2, 0, 2, 3};
    uint corner = faces[vertexID / 6][triangle[vertexID % 6]];
    uint end = corner & 1u;
    ShellMeshNode node = nodes[beam.node[end]];
    float4 q = node.rotation;
    float3 t2 = 2.0f * cross(q.xyz, e2);
    float3 t3 = 2.0f * cross(q.xyz, e3);
    float3 d2 = e2 + q.w * t2 + cross(q.xyz, t2);
    float3 d3 = e3 + q.w * t3 + cross(q.xyz, t3);
    float s2 = (corner & 2u) != 0 ? 0.5f : -0.5f;
    float s3 = (corner & 4u) != 0 ? 0.5f : -0.5f;
    float3 world = reference[beam.node[end]].xyz + float3(node.displacement) + s2 * beam.width * d2
        + s3 * beam.depth * d3;
    out.damage = damage[instanceID];
    out.position = projectMesh(world, u);
    out.world = world;
    return out;
}

struct DotOut {
    float4 position [[position]];
    float2 corner;
    float3 colour [[flat]];
};

// Draws fragments, tracers, landings and ground points as round dots of a fixed size on screen,
// depth-tested at their centres. Each is a position and a code: the kind (0 a fragment in flight,
// 1 a tracer, 2 a landing, 3 a ground point) plus a value from 0 to 1, a fragment's speed, a
// landing's energy or how fast the ground under a point has moved (0 before the blast arrives).
vertex DotOut dotVertex(uint vertexID [[vertex_id]],
                        uint instanceID [[instance_id]],
                        const device float4 *dots [[buffer(0)]],
                        constant MeshUniforms &u [[buffer(1)]],
                        constant float4 &viewport [[buffer(2)]]) {
    float4 p = dots[instanceID];
    float kind = floor(p.w);
    float value = p.w - kind;
    float3 relative = p.xyz - u.eye.xyz;
    float3 view = float3(dot(relative, u.right.xyz), dot(relative, u.up.xyz), dot(relative, u.forward.xyz));
    float near = u.projection.z;
    float far = u.projection.w;
    float4 clip = float4(view.x * u.projection.x, view.y * u.projection.y,
                         far / (far - near) * (view.z - near), view.z);
    const float2 corners[6] = {float2(-1, -1), float2(1, -1), float2(1, 1),
                               float2(-1, -1), float2(1, 1), float2(-1, 1)};
    float2 corner = corners[vertexID];
    float size = viewport.z * (kind > 3.5f ? 1.6f : (kind > 2.5f ? 1.15f : (kind > 1.5f ? 1.3f : (kind > 0.5f ? 0.7f : 1.0f))));
    clip.xy += corner * size / viewport.xy * clip.w;

    DotOut out;
    out.position = clip;
    out.corner = corner;
    if (kind > 3.5f) {
        // A fragment's strike on a judged target: grey where it stopped, amber where it spalled
        // the far face, crimson where it went through.
        out.colour = value < 0.33f ? float3(0.62f, 0.64f, 0.68f)
            : value < 0.67f ? float3(0.98f, 0.66f, 0.12f) : float3(0.86f, 0.08f, 0.32f);
    } else if (kind > 2.5f) {
        // A ground point: grey until the blast arrives, then from blue at a millimetre a second,
        // through violet, to near white at ten metres a second.
        out.colour = value < 0.0005f ? float3(0.55f, 0.55f, 0.58f)
            : value < 0.5f ? mix(float3(0.2f, 0.45f, 0.95f), float3(0.8f, 0.25f, 0.85f), value * 2.0f)
                           : mix(float3(0.8f, 0.25f, 0.85f), float3(1.0f, 0.9f, 0.95f), value * 2.0f - 1.0f);
    } else if (kind > 1.5f) {
        // A landing: yellow at a joule, through orange, to dark red at ten megajoules.
        out.colour = value < 0.5f ? mix(float3(0.98f, 0.85f, 0.2f), float3(0.95f, 0.4f, 0.1f), value * 2.0f)
                                  : mix(float3(0.95f, 0.4f, 0.1f), float3(0.45f, 0.03f, 0.05f), value * 2.0f - 1.0f);
    } else if (kind > 0.5f) {
        out.colour = float3(0.3f, 0.85f, 1.0f);
    } else {
        // A fragment in flight: dark when slow, white-hot at its launch speed.
        out.colour = mix(float3(0.12f, 0.12f, 0.14f), float3(1.0f, 0.95f, 0.8f), value);
    }
    return out;
}

fragment float4 dotFragment(DotOut in [[stage_in]]) {
    float r2 = dot(in.corner, in.corner);
    if (r2 > 1.0f) {
        discard_fragment();
    }
    // Lit as a ball from the upper left, with a dark rim to stand out against any background.
    float shade = 0.75f + 0.25f * (1.0f - r2) - 0.15f * (in.corner.x - in.corner.y) * 0.5f;
    float rim = smoothstep(0.7f, 1.0f, r2);
    return float4(mix(in.colour * shade, float3(0.05f), rim * 0.6f), 1.0f);
}

// The thermal radiation painted onto a surface: a rectangle of the ground or a face, lifted off it
// and drawn over it, its values interpolated between its cells' centres. Each patch is four
// vectors: a corner and its columns, the edge along the columns and the rows, the edge along the
// rows and where its values start, and the normal and whether it is on the ground.
struct PaintOut {
    float4 position [[position]];
    float2 uv;
    uint patch [[flat]];
};

// The thermal radiation's colour scale, from dark red through orange to pale yellow, as metal
// glows hotter. Matches `ThermalLegendView` in ContentView.swift.
static inline float3 glow(float t) {
    const float3 stops[5] = {
        float3(0.30f, 0.04f, 0.07f), float3(0.62f, 0.08f, 0.06f), float3(0.91f, 0.32f, 0.07f),
        float3(0.99f, 0.67f, 0.17f), float3(1.00f, 0.96f, 0.78f),
    };
    float x = clamp(t, 0.0f, 1.0f) * 4.0f;
    int i = min(int(x), 3);
    return mix(stops[i], stops[i + 1], x - float(i));
}

// A patch's value at `uv` across it: bilinear between its cells' centres, constant beyond the
// outermost.
static float paintValue(const device float4 *patch, const device float *values, float2 uv) {
    int columns = int(patch[0].w);
    int rows = int(patch[1].w);
    int first = int(patch[2].w);
    float2 cell = clamp(uv * float2(columns, rows) - 0.5f, float2(0.0f), float2(columns - 1, rows - 1));
    int2 low = int2(floor(cell));
    int2 high = min(low + 1, int2(columns - 1, rows - 1));
    float2 f = cell - float2(low);
    float bottom = mix(values[first + low.y * columns + low.x], values[first + low.y * columns + high.x], f.x);
    float top = mix(values[first + high.y * columns + low.x], values[first + high.y * columns + high.x], f.x);
    return mix(bottom, top, f.y);
}

vertex PaintOut paintVertex(uint vertexID [[vertex_id]],
                            uint instanceID [[instance_id]],
                            const device float4 *patches [[buffer(0)]],
                            constant MeshUniforms &u [[buffer(1)]]) {
    const float2 corners[6] = {float2(0, 0), float2(1, 0), float2(1, 1),
                               float2(0, 0), float2(1, 1), float2(0, 1)};
    const device float4 *patch = patches + 4 * instanceID;
    // A centimetre past each edge, so that the faces lifted off a block's corner overlap there
    // rather than leave a sliver between them.
    float2 margin = 0.01f / float2(length(patch[1].xyz), length(patch[2].xyz));
    float2 corner = corners[vertexID] * (1.0f + 2.0f * margin) - margin;
    float3 world = patch[0].xyz + corner.x * patch[1].xyz + corner.y * patch[2].xyz + 0.005f * patch[3].xyz;
    // Drawn a thousandth of the way nearer the eye than the surface it lies on, along the line of
    // sight, so that it covers that surface at any distance without moving on the screen.
    world += 0.001f * (u.eye.xyz - world);
    float3 relative = world - u.eye.xyz;
    float3 view = float3(dot(relative, u.right.xyz), dot(relative, u.up.xyz), dot(relative, u.forward.xyz));
    float near = u.projection.z;
    float far = u.projection.w;
    PaintOut out;
    out.position = float4(view.x * u.projection.x, view.y * u.projection.y,
                          far / (far - near) * (view.z - near), view.z);
    // A face turned away from the eye is hidden by its own block, but for its margin; the ground's
    // patch is left to a terrain that wears it (`dims.x` 1).
    if (dot(patch[3].xyz, u.eye.xyz - patch[0].xyz) <= 0.0f || (u.dims.x > 0.5f && patch[3].w > 0.5f)) {
        out.position = float4(0.0f, 0.0f, 2.0f, 1.0f);
    }
    out.uv = corner;
    out.patch = instanceID;
    return out;
}

fragment float4 paintFragment(PaintOut in [[stage_in]],
                              const device float4 *patches [[buffer(0)]],
                              const device float *values [[buffer(1)]],
                              constant MeshUniforms &u [[buffer(2)]],
                              const device BoxData *boxes [[buffer(3)]],
                              constant BoxGrid &boxGrid [[buffer(4)]],
                              const device uint *gridStarts [[buffer(5)]],
                              const device uint *gridItems [[buffer(6)]],
                              constant MeshUniforms &sunView [[buffer(7)]],
                              constant uint &boxCount [[buffer(8)]],
                              depth2d<float> shadowMap [[texture(0)]]) {
    const device float4 *patch = patches + 4 * in.patch;
    float t = paintValue(patch, values, in.uv);

    // Shaded as the surface beneath is, with its shadows and the ground's contact shade (since 24
    // December 2026; before, without either, painted surfaces looked flatter than the field-tinted
    // ones beside them), and tinted as `fieldTint` tints it.
    float3 normal = patch[3].xyz;
    bool ground = patch[3].w > 0.5f;
    float3 surface = patch[0].xyz + saturate(in.uv.x) * patch[1].xyz + saturate(in.uv.y) * patch[2].xyz;
    int blocks = int(boxCount);
    float sunReaches = occluded(surface + normal * 0.01f, u.sun.xyz, boxes, blocks, boxGrid, gridStarts, gridItems)
        ? 0.0f : sunlit(surface, normal, sunView, shadowMap);
    float light;
    if (ground) {
        light = (0.45f + 0.55f * max(u.sun.z, 0.0f)) * (0.62f + 0.38f * sunReaches)
            * (1.0f - 0.35f * groundOcclusion(surface.xy, boxes, blocks, boxGrid, gridStarts, gridItems));
    } else {
        light = skyFill(normal, u.sun.xyz) + 0.50f * max(dot(normal, u.sun.xyz), 0.0f) * sunReaches;
    }
    float3 base = ground ? float3(0.46f, 0.47f, 0.49f) : float3(0.80f, 0.79f, 0.76f);
    float dataLight = 0.78f + 0.22f * light;
    return float4(mix(base * light, glow(t) * dataLight, smoothstep(0.0f, 0.12f, t) * 0.92f), 1.0f);
}

// Lines of a fixed width on screen, depth-tested along their length: where the fireball's cloud
// went. Each is two vectors, one end and its kind (0 the centre's track, 1 an outline along it,
// 2 the cloud where it stopped rising, 3 its track across the ground; 5 to 9 the hazards'; 10 a
// building the solver refined; 11 a building where the fire after the blast starts), and the other end.
struct LineOut {
    float4 position [[position]];
    float across;
    float3 colour [[flat]];
    float edge [[flat]];
};

static inline float4 projectPoint(float3 p, constant MeshUniforms &u) {
    float near = u.projection.z;
    float far = u.projection.w;
    float3 relative = p - u.eye.xyz;
    float3 view = float3(dot(relative, u.right.xyz), dot(relative, u.up.xyz), dot(relative, u.forward.xyz));
    return float4(view.x * u.projection.x, view.y * u.projection.y, far / (far - near) * (view.z - near), view.z);
}

vertex LineOut lineVertex(uint vertexID [[vertex_id]],
                          uint instanceID [[instance_id]],
                          const device float4 *lines [[buffer(0)]],
                          constant MeshUniforms &u [[buffer(1)]],
                          constant float4 &viewport [[buffer(2)]]) {
    float4 a = lines[2 * instanceID];
    float3 b = lines[2 * instanceID + 1].xyz;
    int kind = int(a.w + 0.5f);
    float near = u.projection.z;
    float4 ca = projectPoint(a.xyz, u);
    float4 cb = projectPoint(b, u);
    LineOut out;
    // Hidden where both ends are behind the near plane; where one is, cut back to just in front of
    // it, so that a long line (a stand-off line, the cloud's track) stays drawn as the eye moves in
    // among the scene rather than vanishing whole. A clip-space point is affine in the world point,
    // so the cut is a blend of the two ends.
    float inFront = 1.001f * near;
    if (ca.w < inFront && cb.w > inFront) {
        ca = mix(ca, cb, (inFront - ca.w) / (cb.w - ca.w));
    } else if (cb.w < inFront && ca.w > inFront) {
        cb = mix(cb, ca, (inFront - cb.w) / (ca.w - cb.w));
    }
    if (ca.w < near || cb.w < near) {
        out.position = float4(0.0f, 0.0f, 2.0f, 1.0f);
        return out;
    }
    float2 pixels = viewport.xy * 0.5f;
    float2 along = cb.xy / cb.w * pixels - ca.xy / ca.w * pixels;
    float2 direction = length(along) > 1e-4f ? normalize(along) : float2(1.0f, 0.0f);
    float2 normal = float2(-direction.y, direction.x);
    // Each end of the quad, and which side of the line.
    const float2 corners[6] = {float2(0, -1), float2(1, -1), float2(1, 1),
                               float2(0, -1), float2(1, 1), float2(0, 1)};
    float2 corner = corners[vertexID];
    const float widths[12] = {3.0f, 1.6f, 3.0f, 1.6f, 1.6f, 3.0f, 2.0f, 2.0f, 2.2f, 2.6f, 2.4f, 2.6f};
    // Half the width in pixels, and half a pixel more to smooth its edge.
    float halfWidth = 0.5f * widths[kind] * viewport.z + 0.5f;
    float4 clip = corner.x > 0.5f ? cb : ca;
    clip.xy += corner.y * normal * halfWidth / pixels * clip.w;
    out.position = clip;
    out.across = corner.y * halfWidth;
    out.edge = halfWidth;
    const float3 colours[12] = {float3(0.97f, 0.97f, 0.95f), float3(0.92f, 0.93f, 0.95f),
                                float3(1.00f, 0.62f, 0.12f), float3(0.16f, 0.18f, 0.22f),
                                float3(0.36f, 0.80f, 0.86f), float3(0.86f, 0.10f, 0.24f),
                                float3(1.00f, 0.42f, 0.52f), float3(0.35f, 0.55f, 1.00f),
                                float3(1.00f, 0.78f, 0.20f), float3(0.62f, 0.05f, 0.10f),
                                float3(0.30f, 0.95f, 0.50f), float3(1.00f, 0.30f, 0.02f)};
    out.colour = colours[kind];
    return out;
}

fragment float4 lineFragment(LineOut in [[stage_in]]) {
    // A dark rim a pixel wide, so that light lines stand out against the sky.
    float distance = fabs(in.across);
    if (distance > in.edge) {
        discard_fragment();
    }
    float rim = smoothstep(in.edge - 1.5f, in.edge - 0.5f, distance);
    return float4(mix(in.colour, float3(0.08f, 0.09f, 0.11f), rim * 0.7f), 1.0f);
}

// Matches `TerrainMesh` in `SceneRenderer.swift`.
struct TerrainMesh {
    float4 grid;   // xy = first node, z = spacing, w = lift off the surface
    uint4 dims;    // x = columns, y = rows, z = 1 to tint by the blast's field, w = 1 + the
                   // ground's paint patch to wear, 0 for none
};

struct TerrainOut {
    float4 position [[position]];
    float3 world;
    float3 normal;
};

// The terrain as a mesh of its nodes, two triangles a cell of them, pulled from its heights.
vertex TerrainOut terrainVertex(uint vertexID [[vertex_id]],
                                uint instanceID [[instance_id]],
                                const device float *heights [[buffer(0)]],
                                constant TerrainMesh &t [[buffer(1)]],
                                constant MeshUniforms &u [[buffer(2)]]) {
    int columns = int(t.dims.x);
    int rows = int(t.dims.y);
    int2 cell = int2(int(instanceID) % (columns - 1), int(instanceID) / (columns - 1));
    const int2 quad[6] = {int2(0, 0), int2(1, 0), int2(1, 1), int2(0, 0), int2(1, 1), int2(0, 1)};
    int2 node = cell + quad[vertexID];
    float spacing = t.grid.z;
    float h = heights[node.x + columns * node.y];
    // The normal from the neighbouring nodes' heights.
    int2 west = max(node - int2(1, 0), int2(0));
    int2 east = min(node + int2(1, 0), int2(columns - 1, rows - 1));
    int2 south = max(node - int2(0, 1), int2(0));
    int2 north = min(node + int2(0, 1), int2(columns - 1, rows - 1));
    float dx = (heights[east.x + columns * east.y] - heights[west.x + columns * west.y]) / (float(east.x - west.x) * spacing);
    float dy = (heights[north.x + columns * north.y] - heights[south.x + columns * south.y]) / (float(north.y - south.y) * spacing);
    TerrainOut out;
    out.world = float3(t.grid.xy + float2(node) * spacing, h + t.grid.w);
    out.normal = normalize(float3(-dx, -dy, 1.0f));
    float3 relative = out.world - u.eye.xyz;
    float3 view = float3(dot(relative, u.right.xyz), dot(relative, u.up.xyz), dot(relative, u.forward.xyz));
    float near = u.projection.z;
    float far = u.projection.w;
    out.position = float4(view.x * u.projection.x, view.y * u.projection.y,
                          far / (far - near) * (view.z - near), view.z);
    return out;
}

// Shaded as the ground is, lit along its own normal, and tinted by the blast's field in the air
// half a cell above it, inside the domain; or painted, as the ground's patch is painted, with the
// thermal radiation of the ground's receivers, which lie on the terrain.
fragment float4 terrainFragment(TerrainOut in [[stage_in]],
                                constant RenderUniforms &u [[buffer(0)]],
                                constant TerrainMesh &t [[buffer(1)]],
                                const device float4 *patches [[buffer(2)]],
                                const device float *values [[buffer(3)]],
                                constant MeshUniforms &sunView [[buffer(4)]],
                                texture3d<float> field [[texture(0)]],
                                depth2d<float> shadowMap [[texture(1)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    float3 domain = u.domain.xyz;
    float3 p = in.world;
    bool inside = p.x >= 0.0f && p.y >= 0.0f && p.x <= domain.x && p.y <= domain.y;
    // Earth: a restrained brown, under the blast's field and the paint.
    float3 base = inside ? float3(0.53f, 0.47f, 0.38f) : float3(0.38f, 0.34f, 0.28f);
    // 10 m contour lines, antialiased with screen-space derivatives.
    float level = p.z / 10.0f;
    float levelsPerPixel = fwidth(level);
    float line = abs(fract(level - 0.5f) - 0.5f) / max(levelsPerPixel, 1e-5f);
    float contour = (1.0f - clamp(line, 0.0f, 1.0f)) * gridFade(float2(levelsPerPixel));
    base = mix(base, base * 0.75f, contour * 0.5f);
    float3 normal = normalize(in.normal);
    float light = 0.45f + 0.55f * max(dot(normal, u.sun.xyz), 0.0f);
    light *= 0.62f + 0.38f * sunlit(p, normal, sunView, shadowMap);
    float crater = inside ? shadeCrater(p.xy, u, base, light) : 0.0f;
    float3 colour = base * light;
    if (inside && t.dims.z != 0) {
        float3 uvw = (p + float3(0.0f, 0.0f, 0.5f * u.domain.w)) / domain;
        colour = mix(fieldTint(base, light, field.sample(linearSampler, uvw), u), base * light, 0.7f * crater);
    }
    if (inside && t.dims.w != 0) {
        const device float4 *patch = patches + 4 * (t.dims.w - 1);
        // Where the point lies across the ground's patch, seen from above.
        float2 offset = p.xy - patch[0].xy;
        float2 uv = float2(dot(offset, patch[1].xy) / dot(patch[1].xy, patch[1].xy),
                           dot(offset, patch[2].xy) / dot(patch[2].xy, patch[2].xy));
        float value = paintValue(patch, values, uv);
        float dataLight = 0.78f + 0.22f * light;
        colour = mix(base * light, glow(value) * dataLight, smoothstep(0.0f, 0.12f, value) * 0.92f);
    }
    return float4(colour, 1.0f);
}

fragment float4 structureFragment(MeshOut in [[stage_in]], constant MeshUniforms &u [[buffer(0)]],
                                  constant MeshUniforms &sunView [[buffer(1)]],
                                  depth2d<float> shadowMap [[texture(0)]]) {
    float3 normal = normalize(cross(dfdx(in.world), dfdy(in.world)));
    if (dot(normal, u.eye.xyz - in.world) < 0.0f) {
        normal = -normal;
    }
    float light = skyFill(normal, u.sun.xyz)
        + 0.50f * max(dot(normal, u.sun.xyz), 0.0f) * sunlit(in.world, normal, sunView, shadowMap);
    float dataLight = 0.78f + 0.22f * light;

    // The material's own colour, with steel's highlight of the sun; shading through amber to dark
    // red as plastic strain approaches failure (`MaterialAppearance.damage`), the same over every
    // material.
    float3 base = in.appearance.rgb;
    float3 view = normalize(u.eye.xyz - in.world);
    float highlight = in.appearance.w * pow(saturate(dot(reflect(-view, normal), u.sun.xyz)), 24.0f);
    float damage = clamp(in.damage, 0.0f, 1.0f);
    float3 tint = damage < 0.5f
        ? mix(float3(0.98f, 0.82f, 0.25f), float3(0.93f, 0.42f, 0.12f), damage * 2.0f)
        : mix(float3(0.93f, 0.42f, 0.12f), float3(0.55f, 0.06f, 0.08f), damage * 2.0f - 1.0f);
    float3 colour = mix(base * light + highlight, tint * dataLight, smoothstep(0.0f, 0.08f, damage));
    if (in.damage > 1.5f) {
        // Rubble: a dark grey at a fifth of the material's luminance (`MaterialAppearance.rubble`).
        colour = float3(0.20f * dot(base, float3(0.2126f, 0.7152f, 0.0722f))) * light;
    }
    return float4(colour, 1.0f);
}

// Freestanding objects (rigid boxes and cars): one oriented box per instance, `centre.w` 1 for a
// car's shell, 0 for a box, `rotation` a unit quaternion (x, y, z, w) from body to world axes.
struct OrientedBox {
    float4 centre;
    float4 rotation;
    float4 halfSize;
};

static inline float3 rotate(float4 q, float3 v) {
    float3 t = 2.0f * cross(q.xyz, v);
    return v + q.w * t + cross(q.xyz, t);
}

vertex MeshOut freestandingVertex(uint vertexID [[vertex_id]],
                                  uint instanceID [[instance_id]],
                                  const device OrientedBox *boxes [[buffer(0)]],
                                  constant MeshUniforms &u [[buffer(1)]]) {
    OrientedBox box = boxes[instanceID];
    uint face = vertexID / 6;
    uint axis = face >> 1;
    const uint2 quad[6] = {uint2(0, 0), uint2(1, 0), uint2(1, 1), uint2(0, 0), uint2(1, 1), uint2(0, 1)};
    uint2 corner = quad[vertexID % 6];
    float3 local = float3(0.0f);
    local[axis] = (face & 1u) == 0 ? -1.0f : 1.0f;
    local[(axis + 1) % 3] = corner.x == 0 ? -1.0f : 1.0f;
    local[(axis + 2) % 3] = corner.y == 0 ? -1.0f : 1.0f;
    float3 world = box.centre.xyz + rotate(box.rotation, local * box.halfSize.xyz);
    MeshOut out;
    out.position = projectMesh(world, u);
    out.world = world;
    out.damage = box.centre.w;
    out.appearance = float4(0.0f);
    return out;
}

// The blocks drawn into the shadow map, so that they shade the structure: 36 vertices a block.
vertex float4 blockShadowVertex(uint vertexID [[vertex_id]],
                                uint instanceID [[instance_id]],
                                const device BoxData *boxes [[buffer(0)]],
                                constant MeshUniforms &u [[buffer(1)]]) {
    BoxData box = boxes[instanceID];
    uint face = vertexID / 6;
    uint axis = face >> 1;
    const uint2 quad[6] = {uint2(0, 0), uint2(1, 0), uint2(1, 1), uint2(0, 0), uint2(1, 1), uint2(0, 1)};
    uint2 corner = quad[vertexID % 6];
    float3 pick = float3(0.0f);
    pick[axis] = float(face & 1u);
    pick[(axis + 1) % 3] = float(corner.x);
    pick[(axis + 2) % 3] = float(corner.y);
    return projectMesh(mix(box.low.xyz, box.high.xyz, pick), u);
}

// Cars in a muted blue, boxes in tan, lit like the structure.
fragment float4 freestandingFragment(MeshOut in [[stage_in]], constant MeshUniforms &u [[buffer(0)]],
                                     constant MeshUniforms &sunView [[buffer(1)]],
                                     depth2d<float> shadowMap [[texture(0)]]) {
    float3 normal = normalize(cross(dfdx(in.world), dfdy(in.world)));
    if (dot(normal, u.eye.xyz - in.world) < 0.0f) {
        normal = -normal;
    }
    float light = skyFill(normal, u.sun.xyz)
        + 0.50f * max(dot(normal, u.sun.xyz), 0.0f) * sunlit(in.world, normal, sunView, shadowMap);
    float3 colour = in.damage > 0.5f ? float3(0.30f, 0.45f, 0.70f) : float3(0.78f, 0.66f, 0.46f);
    return float4(colour * light, 1.0f);
}

// Glass, drawn after everything opaque and blended over it without writing depth. Clear float
// glass is a faint green-blue; it reflects the sky more as the view grazes it (Schlick's
// approximation to the Fresnel term, with 4% reflected head-on) and shows a sharp highlight
// of the sun. Cracking turns it milky and opaque, so damage still reads, and its shards are
// pale, glinting chips.
fragment float4 glassFragment(MeshOut in [[stage_in]], constant MeshUniforms &u [[buffer(0)]]) {
    float3 normal = normalize(cross(dfdx(in.world), dfdy(in.world)));
    float3 view = normalize(u.eye.xyz - in.world);
    if (dot(normal, view) < 0.0f) {
        normal = -normal;
    }
    float facing = saturate(dot(normal, view));
    float fresnel = 0.04f + 0.96f * pow(1.0f - facing, 5.0f);
    float3 reflected = reflect(-view, normal);
    // The scene's own sky above the horizon (`skyColour`; its own, paler one until 24 December 2026),
    // and the ground's grey below it.
    float3 sky = mix(float3(0.36f, 0.37f, 0.38f), skyColour(reflected, u.sun.xyz), smoothstep(-0.15f, 0.15f, reflected.z));
    float glint = pow(saturate(dot(reflected, u.sun.xyz)), 300.0f);
    float3 tint = float3(0.55f, 0.74f, 0.74f);

    if (in.damage > 1.5f) {
        float light = 0.6f + 0.4f * saturate(dot(normal, u.sun.xyz));
        float3 colour = mix(float3(0.70f, 0.84f, 0.86f) * light, sky, 0.35f) + 4.0f * glint;
        return float4(colour, 0.85f);
    }
    float3 colour = mix(tint * 0.5f, sky, fresnel) + 3.0f * glint;
    float alpha = 0.16f + 0.75f * fresnel + glint;
    // Cracked: frosted white, from a hairline to fully crazed as the damage index rises.
    float crazed = smoothstep(0.02f, 0.6f, saturate(in.damage));
    float light = 0.65f + 0.35f * saturate(dot(normal, u.sun.xyz));
    colour = mix(colour, float3(0.90f, 0.93f, 0.94f) * light, crazed);
    alpha = mix(alpha, 0.85f, crazed);
    return float4(colour, saturate(alpha));
}

static inline float luma(float3 c) { return dot(c, float3(0.299f, 0.587f, 0.114f)); }

// The first pass's colour at `pixel` with its stair-stepped edges smoothed: the ray-traced blocks
// and the ground's horizon take one ray a pixel, so their edges were jagged. A fast approximate
// antialiasing after Lottes (FXAA, NVIDIA 2009), in its small form: where the four diagonal
// neighbours' brightness differs by more than a threshold, the colour is blended along the edge
// they show; elsewhere, which is every smooth stretch of the blast's colour scales, the pixel is
// read unchanged. `RenderUniforms.clip.z` 0 turns it off.
static float3 smoothedScene(texture2d<float> scene, uint2 pixel) {
    constexpr sampler bilinear(filter::linear, address::clamp_to_edge);
    float2 size = float2(float(scene.get_width()), float(scene.get_height()));
    float2 texel = 1.0f / size;
    float2 uv = (float2(pixel) + 0.5f) * texel;
    float3 middle = scene.read(pixel).rgb;
    float3 nw = scene.sample(bilinear, uv + float2(-1.0f, -1.0f) * texel).rgb;
    float3 ne = scene.sample(bilinear, uv + float2(1.0f, -1.0f) * texel).rgb;
    float3 sw = scene.sample(bilinear, uv + float2(-1.0f, 1.0f) * texel).rgb;
    float3 se = scene.sample(bilinear, uv + float2(1.0f, 1.0f) * texel).rgb;
    float lumaM = luma(middle);
    float lumaNW = luma(nw);
    float lumaNE = luma(ne);
    float lumaSW = luma(sw);
    float lumaSE = luma(se);
    float lumaMin = min(lumaM, min(min(lumaNW, lumaNE), min(lumaSW, lumaSE)));
    float lumaMax = max(lumaM, max(max(lumaNW, lumaNE), max(lumaSW, lumaSE)));
    if (lumaMax - lumaMin < max(0.0312f, 0.125f * lumaMax)) {
        return middle;
    }
    float2 along = float2(-((lumaNW + lumaNE) - (lumaSW + lumaSE)), (lumaNW + lumaSW) - (lumaNE + lumaSE));
    float reduce = max((lumaNW + lumaNE + lumaSW + lumaSE) * (0.25f / 8.0f), 1.0f / 128.0f);
    float scale = 1.0f / (min(fabs(along.x), fabs(along.y)) + reduce);
    along = clamp(along * scale, float2(-8.0f), float2(8.0f)) * texel;
    float3 inner = 0.5f * (scene.sample(bilinear, uv + along * (1.0f / 3.0f - 0.5f)).rgb
                           + scene.sample(bilinear, uv + along * (2.0f / 3.0f - 0.5f)).rgb);
    float3 outer = 0.5f * inner
        + 0.25f * (scene.sample(bilinear, uv - 0.5f * along).rgb + scene.sample(bilinear, uv + 0.5f * along).rgb);
    float lumaOuter = luma(outer);
    return lumaOuter < lumaMin || lumaOuter > lumaMax ? inner : outer;
}

// Second pass: lays the blast wave over the finished scene.
fragment float4 compositeFragment(VertexOut in [[stage_in]],
                                  constant RenderUniforms &u [[buffer(0)]],
                                  texture2d<float> sceneColour [[texture(0)]],
                                  depth2d<float> sceneDepth [[texture(1)]],
                                  texture3d<float> field [[texture(2)]]) {
    constexpr sampler linearSampler(filter::linear, address::clamp_to_edge);
    uint2 pixel = uint2(in.position.xy);
    float3 colour = u.clip.z > 0.5f ? smoothedScene(sceneColour, pixel) : sceneColour.read(pixel).rgb;
    float depth = sceneDepth.read(pixel);

    float3 origin = u.eye.xyz;
    float3 direction = normalize(u.forward.xyz + in.ndc.x * u.right.xyz + in.ndc.y * u.up.xyz);
    float3 inverseDirection = 1.0f / direction;
    float3 domain = u.domain.xyz;
    float nearest = depth < 1.0f
        ? viewFromDepth(depth, u.clip.x, u.clip.y) / dot(direction, u.forward.xyz) : 1.0e9f;

    // Outline of the box being edited, drawn over whatever surface it coincides with.
    if (u.highlightLow.w > 0.0f) {
        float t;
        float3 normal;
        float3 low = u.highlightLow.xyz - 0.03f;
        float3 high = u.highlightHigh.xyz + 0.03f;
        if (hitBox(origin, inverseDirection, low, high, t, normal) && t < nearest + 0.25f) {
            float3 p = origin + t * direction;
            float3 inset = min(p - low, high - p);
            float edge = fabs(normal.x) > 0.5f ? min(inset.y, inset.z)
                : (fabs(normal.y) > 0.5f ? min(inset.x, inset.z) : min(inset.x, inset.y));
            float thickness = 0.004f * t;  // a few pixels at any distance
            float line = 1.0f - smoothstep(thickness, 2.0f * thickness, edge);
            colour = mix(colour, float3(0.10f, 0.85f, 1.0f), max(line, 0.22f));
        }
    }

    // Blast wave: march the shock indicator between the domain bounds and the first surface.
    float opacity = u.display.w;
    if (opacity > 0.0f) {
        float3 t0 = (float3(0.0f) - origin) * inverseDirection;
        float3 t1 = (domain - origin) * inverseDirection;
        float3 nearT = min(t0, t1);
        float3 farT = max(t0, t1);
        float enter = max(max(nearT.x, max(nearT.y, nearT.z)), 0.0f);
        float leave = min(min(farT.x, min(farT.y, farT.z)), nearest);
        if (leave > enter) {
            const int steps = 192;
            float stepLength = (leave - enter) / float(steps);
            // Each pixel's march starts a different share of a step in, to trade the steps' banding
            // for fine noise: an integer hash of the pixel (PCG's output step, O'Neill 2014), which,
            // unlike the sine hash it replaced, keeps its spread at any pixel's coordinates in fast
            // maths. Interleaved gradient noise, tried first, is structured: with no frames averaged
            // it drew rings over the wave (Studio check, 24 December 2026).
            uint2 pixel = uint2(in.position.xy);
            uint hash = pixel.x * 747796405u + pixel.y * 2891336453u;
            hash = ((hash >> ((hash >> 28u) + 4u)) ^ hash) * 277803737u;
            hash = (hash >> 22u) ^ hash;
            float jitter = float(hash >> 8u) * (1.0f / 16777216.0f);
            float3 accumulated = float3(0.0f);
            float transmittance = 1.0f;
            float3 inverseDomain = 1.0f / domain;
            for (int s = 0; s < steps; ++s) {
                float3 p = origin + (enter + (float(s) + jitter) * stepLength) * direction;
                float t = logScale(field.sample(linearSampler, p * inverseDomain).a, u.counts.w, u.display.z);
                float alpha = 1.0f - exp(-t * t * t * opacity * stepLength);
                accumulated += transmittance * alpha * heat(0.25f + 0.75f * t);
                transmittance *= 1.0f - alpha;
                if (transmittance < 0.02f) {
                    break;
                }
            }
            colour = colour * transmittance + accumulated;
        }
    }

    return float4(colour, 1.0f);
}

// The live blast wave (`LiveWave`, docs/live-wave.md), laid over the finished scene after the
// composite: each pixel's surface found again from the scene's depth, and the plan's cell under it
// read for when the front arrives there, its peak, its positive phase and its decay. Before the
// front, nothing; at it, a bright line; behind it, the overpressure now as it decays, over the peak
// it left, coloured on the log scale. Layout matches `LiveWaveUniforms` in `SceneRenderer.swift`.
struct LiveWaveUniforms {
    float4 eye;        // xyz
    float4 right;      // camera basis, pre-scaled by the field of view, as RenderUniforms'
    float4 up;
    float4 forward;
    float4 clip;       // x = near plane, y = far plane
    float4 plan;       // xy = the plan's size in metres from the origin, z = time (s), w = opacity
    float4 scale;      // x = top of the colour scale (Pa), y = its decades, z = columns, w = rows
    float4 marker;     // xyz = the explorer's charge marker, w = its outer radius (0: painted over)
};

fragment float4 liveWaveFragment(VertexOut in [[stage_in]],
                                 constant LiveWaveUniforms &u [[buffer(0)]],
                                 depth2d<float> sceneDepth [[texture(0)]],
                                 texture2d<float> wave [[texture(1)]]) {
    uint2 pixel = uint2(in.position.xy);
    float depth = sceneDepth.read(pixel);
    if (depth >= 1.0f) {
        discard_fragment();
    }
    float3 direction = normalize(u.forward.xyz + in.ndc.x * u.right.xyz + in.ndc.y * u.up.xyz);
    float distance = viewFromDepth(depth, u.clip.x, u.clip.y) / dot(direction, u.forward.xyz);
    float3 p = u.eye.xyz + distance * direction;
    float2 uv = p.xy / u.plan.xy;
    if (uv.x < 0.0f || uv.y < 0.0f || uv.x >= 1.0f || uv.y >= 1.0f) {
        discard_fragment();
    }
    // The explorer's marker stays its own colours over the wave.
    if (u.marker.w > 0.0f && length(p - u.marker.xyz) < 1.05f * u.marker.w) {
        discard_fragment();
    }
    // Between the four cells' centres about the point: the arrival and the log of the peak, of those
    // the front reaches; the duration and decay of the nearest.
    float2 size = u.scale.zw;
    float2 c = uv * size - 0.5f;
    int2 base = int2(floor(c));
    float2 f = c - float2(base);
    float arrival = 0.0f, logPeak = 0.0f, weight = 0.0f;
    float4 nearest = float4(1.0e9f, 0.0f, 0.0f, 0.0f);
    float nearestWeight = -1.0f;
    for (int k = 0; k < 4; ++k) {
        int2 offset = int2(k & 1, k >> 1);
        int2 cell = clamp(base + offset, int2(0), int2(size) - 1);
        float4 value = wave.read(uint2(cell));
        float w = (offset.x ? f.x : 1.0f - f.x) * (offset.y ? f.y : 1.0f - f.y);
        if (w > nearestWeight) {
            nearestWeight = w;
            nearest = value;
        }
        if (value.x < 1.0e8f && value.y > 0.0f) {
            arrival += w * value.x;
            logPeak += w * log(value.y);
            weight += w;
        }
    }
    if (weight <= 0.0f) {
        discard_fragment();
    }
    arrival /= weight;
    float peak = exp(logPeak / weight);
    float t = u.plan.z;
    float tau = t - arrival;
    // A line a pixel or two wide where the front is now, whatever the zoom.
    float across = max(fwidth(arrival), 1.0e-6f);
    if (tau < -1.5f * across) {
        discard_fragment();
    }
    float duration = max(nearest.z, 1.0e-6f);
    float x = clamp(tau / duration, 0.0f, 1.0f);
    float now = tau < duration ? peak * (1.0f - x) * exp(-nearest.w * x) : 0.0f;
    float share = clamp(now / peak, 0.0f, 1.0f);
    float left = logScale(peak, u.scale.x, u.scale.y);
    float3 colour = heat(0.15f + 0.85f * left);
    colour = mix(colour, heat(0.35f + 0.65f * logScale(now, u.scale.x, u.scale.y)) * 1.35f, share);
    float alpha = u.plan.w * (0.55f + 0.45f * share);
    float line = 1.0f - smoothstep(0.0f, 1.5f * across, fabs(tau));
    colour = mix(colour, float3(1.0f, 0.98f, 0.92f), line);
    alpha = max(alpha, 0.95f * line);
    return float4(saturate(colour), saturate(alpha));
}
