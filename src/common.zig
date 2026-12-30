const std = @import("std");
const math = std.math;

pub fn degrees_to_radians(angle: f64) f64 {
    return math.pi * angle / 180;
}
