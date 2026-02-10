#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;
using namespace raytracing;

struct IntersectionResult {
    bool accept_intersection [[accept_intersection]];
    bool continue_search     [[continue_search]];
    float distance           [[distance]];
};

bool solve_quadratic(float a,
                     float b,
                     float c,
                     thread float *t0,
                     thread float *t1) {
    // From https://github.com/mmp/pbrt-v3/blob/master/src/core/pbrt.h#L419
    float discrim = b * b - 4 * a * c;
    if (discrim < 0) {
        return false;
    }
    float root_discrim = sqrt(discrim);

    float q;
    if (b < 0) {
        q = -0.5 * (b - root_discrim);
    } else {
        q = -0.5 * (b + root_discrim);
    }
    *t0 = q / a;
    *t1 = c / q;
    if (*t0 > *t1) {
        float tmp = *t0;
        *t0 = *t1;
        *t1 = tmp;
    }
    return true;
}

[[intersection(bounding_box)]]
IntersectionResult lineIntersection(
        float3 origin         [[origin]],
        float3 direction      [[direction]],
        uint   primitiveIndex [[primitive_id]],
        constant float2*      vertices    [[buffer(0)]],
        constant uint&        vertexCount [[buffer(1)]],
        constant int*         indices     [[buffer(2)]],
        constant int*         numCtrlPts  [[buffer(3)]],
        ray_data int&         winding_number [[payload]]) {
    float2 o = origin.xy;
    if (numCtrlPts[primitiveIndex] == 0) {
        // Line segment
        int vid = indices[primitiveIndex];
        float2 p0 = vertices[vid];
        float2 p1 = vertices[(vid + 1) % vertexCount];
        // intersect p0 + t * (p1 - p0) with o + t' * (1, 0)
        // solve:
        // o.x + t' = v0.x + t * (v1.x - v0.x)
        // o.y      = v0.y + t * (v1.y - v0.y)
        if (p1.y != p0.y) {
            auto t = (o.y - p0.y) / (p1.y - p0.y);
            if (t >= 0 && t <= 1) {
                auto tp = p0.x - o.x + t * (p1.x - p0.x);
                if (tp >= 0) {
                    if (p1.y > p0.y) {
                        winding_number += 1;
                    } else {
                        winding_number -= 1;
                    }
                }
            }
        }
    } else if (numCtrlPts[primitiveIndex] == 1) {
        // Quadratic Bezier curve
        int i0 = indices[primitiveIndex];
        int i1 = i0 + 1;
        int i2 = (i0 + 2) % vertexCount;
        float2 p0 = vertices[i0];
        float2 p1 = vertices[i1];
        float2 p2 = vertices[i2];
        // The curve is (1-t)^2p0 + 2(1-t)tp1 + t^2p2
        // = (p0-2p1+p2)t^2+(-2p0+2p1)t+p0
        // intersect with pt + t' * (1 0)
        // solve
        // o.y = (p0-2p1+p2)t^2+(-2p0+2p1)t+p0
        float t[2];
        if (solve_quadratic(p0.y-2*p1.y+p2.y,
                            -2*p0.y+2*p1.y,
                            p0.y-o.y,
                            &t[0], &t[1])) {
            for (int j = 0; j < 2; j++) {
                if (t[j] >= 0 && t[j] <= 1) {
                    float tp = (p0.x-2*p1.x+p2.x)*t[j]*t[j] +
                               (-2*p0.x+2*p1.x)*t[j] +
                               p0.x-o.x;
                    if (tp >= 0) {
                        if (2*(p0.y-2*p1.y+p2.y)*t[j]+(-2*p0.y+2*p1.y) > 0) {
                            winding_number += 1;
                        } else {
                            winding_number -= 1;
                        }
                    }
                }
            }
        }
    }
    return {false, true, INFINITY};
}

struct PathEntry {
    primitive_acceleration_structure bvh;
    intersection_function_table<>    functionTable;
};

kernel void raytrace(
    texture2d<float, access::write>  outTexture     [[texture(0)]],
    primitive_acceleration_structure objectLevelBVH [[buffer(0)]],
    device PathEntry*                paths          [[buffer(1)]],
    constant uint&                   pathCount      [[buffer(2)]],
    constant float4*                 colors         [[buffer(3)]],
    uint2 gid [[thread_position_in_grid]])
{
    uint width  = outTexture.get_width();
    uint height = outTexture.get_height();

    if (gid.x >= width || gid.y >= height) {
        return;
    }

    float2 pixel = float2(gid) + float2(0.5, 0.5);

    // Pass 1: downward ray to find which object bounding boxes contain this pixel
    ray cullRay;
    cullRay.origin       = float3(pixel.x, pixel.y, 1.0);
    cullRay.direction    = float3(0.0, 0.0, -1.0);
    cullRay.min_distance = 0.001;
    cullRay.max_distance = 2.0;

    intersection_query<> query;
    query.reset(cullRay, objectLevelBVH);

    float4 color       = float4(0.0, 0.0, 0.0, 1.0);
    int    topIndex    = -1;

    while (query.next()) {
        uint objectIndex = query.get_candidate_primitive_id();
        if (objectIndex >= pathCount) continue;

        ray windingRay;
        windingRay.origin       = float3(pixel.x, pixel.y, 0.0);
        windingRay.direction    = float3(1.0, 0.0, 0.0);
        windingRay.min_distance = 0.001;
        windingRay.max_distance = INFINITY;

        intersector<> i;
        int objWinding = 0;
        i.intersect(windingRay, paths[objectIndex].bvh,
                    paths[objectIndex].functionTable, objWinding);
        // Use nonzero rule by default
        if (objWinding != 0 && (int)objectIndex > topIndex) {
            topIndex = (int)objectIndex;
            color = colors[objectIndex];
        }
    }

    outTexture.write(color, gid);
}
