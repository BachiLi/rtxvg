#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;
using namespace raytracing;

// Line segment structure
struct LineSegment {
    float2 p0;  // Start point
    float2 p1;  // End point
};

// Helper function for ray-line intersection (for winding number)
int rayLineIntersection(float2 point, LineSegment line) {
    float2 p0 = line.p0;
    float2 p1 = line.p1;

    // Both points on same side of ray vertically
    if ((p0.y <= point.y && p1.y <= point.y) || (p0.y > point.y && p1.y > point.y)) {
        return 0;
    }

    // Compute x intersection point
    float t = (point.y - p0.y) / (p1.y - p0.y);
    float x_intersect = p0.x + t * (p1.x - p0.x);

    // Intersection is to the left of our point
    if (x_intersect <= point.x) {
        return 0;
    }

    // Ray crosses from bottom to top (counterclockwise)
    if (p1.y > p0.y) {
        return 1;
    } else {
        return -1;
    }
}

kernel void computeWindingNumber(
    texture2d<float, access::write> outTexture [[texture(0)]],
    constant LineSegment* segments [[buffer(0)]],
    constant uint& segmentCount [[buffer(1)]],
    uint2 gid [[thread_position_in_grid]])
{
    uint width = outTexture.get_width();
    uint height = outTexture.get_height();

    if (gid.x >= width || gid.y >= height) {
        return;
    }

    // Convert pixel coordinates to normalized space [-1, 1]
    float2 point = float2(
        (float(gid.x) / float(width) - 0.5) * 2.0,
        (float(gid.y) / float(height) - 0.5) * 2.0
    );

    // Compute winding number
    int windingNumber = 0;
    for (uint i = 0; i < segmentCount; i++) {
        windingNumber += rayLineIntersection(point, segments[i]);
    }

    // Color based on winding number
    // Non-zero winding = inside shape (white), zero = outside (black)
    float4 color = float4(0.0, 0.0, 0.0, 1.0);
    if (windingNumber != 0) {
        color = float4(1.0, 1.0, 1.0, 1.0);
    }

    outTexture.write(color, gid);
}
