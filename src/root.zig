const std = @import("std");
const math = std.math;

pub const common = @import("common.zig");
pub const material = @import("material.zig");
pub const camera = @import("camera.zig");
pub const world = @import("world.zig");
pub const hitable = @import("hitable.zig");
pub const vec3 = @import("vec3.zig");
pub const Vec3 = vec3.Vec3;
// pub const Color = common.Color;
// pub const Point = common.Point;

pub const Point = Vec3;
pub const Color = Vec3;

pub fn linear_to_gamma(l: f64) f64 {
    if (l > 0) {
        return math.sqrt(l);
    }
    return 0;
}

pub fn write_color(writer: *std.Io.Writer, unit_color: Color) !void {
    const Color_Dep = 255.999;

    var rgb: [3]usize = undefined;
    inline for (0..3) |index| {
        const color = unit_color.v[index];
        const gamma = linear_to_gamma(color);
        rgb[index] = @floor(gamma * Color_Dep);
    }

    try writer.print("{d} {d} {d}\n", .{ rgb[0], rgb[1], rgb[2] });
}

pub const Ray = struct {
    origin: Point,
    direction: Vec3,

    pub fn init(origin: Point, dir: Vec3) Ray {
        return .{
            .origin = origin,
            .direction = dir,
        };
    }
    pub fn at(self: Ray, t: f64) Point {
        const offset = self.direction.scale(t);
        return self.origin.add(offset);
    }
};

/// 初始化 enum
///
/// pub fn init(impl: anytype) Self {
///     return init_enum_by_type(Self, impl);
/// }
pub fn init_enum_by_type(ET: type, impl: anytype) ET {
    const T = @TypeOf(impl);

    const union_info = @typeInfo(ET).@"union";
    inline for (union_info.field_types, 0..) |field_type, i| {
        if (field_type == T) {
            return @unionInit(ET, union_info.field_names[i], impl);
        }
    }
    @compileError(@typeName(ET) ++ "enum init: unsupported type " ++ @typeName(T));
}

pub const UnitF64 = struct {
    const Self = @This();
    raw: f64,
    pub fn init(raw: f64) !Self {
        if (!(raw >= 0 and raw <= 1)) {
            return error.OutOfRange;
        }
        return Self{ .raw = raw };
    }
    pub fn init_unwrap(raw: f64) Self {
        return init(raw) catch |err| std.debug.panic("raw: {any}, error: {any}", .{ raw, err });
    }
    pub fn init_slient(raw: f64) Self {
        return init(raw) catch default: {
            if (raw < 0) {
                break :default Self{ .raw = 0 };
            } else {
                break :default Self{ .raw = 1 };
            }
        };
    }
    pub fn inner(self: Self) f64 {
        return self.raw;
    }
};

pub const Interval = struct {
    min: f64,
    max: f64,

    const empty = Interval.init(std.math.floatMax(f64), std.math.floatMin(f64));
    const universe = Interval.init(std.math.floatMin(f64), std.math.floatMax(f64));

    pub const nature = Interval.init(0, std.math.floatMax(f64));

    pub fn init(min: f64, max: f64) Interval {
        return .{
            .max = max,
            .min = min,
        };
    }
    pub fn set_max(self: Interval, new_max: f64) Interval {
        var new = self;
        new.max = new_max;
        return new;
    }
    pub fn set_min(self: Interval, new_min: f64) Interval {
        var new = self;
        new.min = new_min;
        return new;
    }
    pub fn size(self: Interval) f64 {
        return self.max - self.min;
    }
    pub fn contain(self: Interval, x: f64) bool {
        return self.min <= x and x <= self.max;
    }
    pub fn surround(self: Interval, x: f64) bool {
        return self.min < x and x < self.max;
    }
    pub fn clamp(self: Interval, x: f64) f64 {
        if (x < self.min) return self.min;
        if (x > self.max) return self.max;
        return x;
    }
};

// [min, max)
pub fn random_float_range(
    rng: std.Random,
    comptime T: type,
    min: T,
    max: T,
) T {
    return min + (max - min) * rng.float(T);
}
pub fn random_f64_range(
    rng: std.Random,
    min: f64,
    max: f64,
) f64 {
    return random_float_range(rng, f64, min, max);
}
