const std = @import("std");
const math = std.math;

const root = @import("root.zig");
const random_f64_range = root.random_f64_range;
pub const Vec3 = struct {
    v: @Vector(3, f64),

    pub const zero: Vec3 = .splat(0);

    pub fn init(x_point: f64, y_point: f64, z_point: f64) Vec3 {
        return .{ .v = .{ x_point, y_point, z_point } };
    }
    pub fn splat(t: f64) Vec3 {
        return .{ .v = @splat(t) };
    }
    pub fn x(self: Vec3) f64 {
        return self.v[0];
    }
    pub fn y(self: Vec3) f64 {
        return self.v[1];
    }
    pub fn z(self: Vec3) f64 {
        return self.v[2];
    }

    pub fn add(self: Vec3, other: Vec3) Vec3 {
        return .{ .v = self.v + other.v };
    }
    pub fn sub(self: Vec3, other: Vec3) Vec3 {
        return .{ .v = self.v - other.v };
    }
    pub fn scale(self: Vec3, t: anytype) Vec3 {
        const tf: f64 = switch (@typeInfo(@TypeOf(t))) {
            .int, .comptime_int => @floatFromInt(t),
            .float, .comptime_float => @floatCast(t),
            else => @compileError("Vec3.scale expects a numeric scalar, got " ++ @typeName(@TypeOf(t))),
        };
        return .{ .v = self.v * @as(@Vector(3, f64), @splat(tf)) };
    }

    pub fn div_scalar(self: Vec3, t: anytype) Vec3 {
        const tf: f64 = switch (@typeInfo(@TypeOf(t))) {
            .int, .comptime_int => @floatFromInt(t),
            .float, .comptime_float => @floatCast(t),
            else => @compileError("Vec3.div_scalar expects a numeric scalar, got " ++ @typeName(@TypeOf(t))),
        };
        return .{ .v = self.v * @as(@Vector(3, f64), @splat(1.0 / tf)) };
    }
    pub fn hadamard_product(self: Vec3, other: Vec3) Vec3 {
        return .{ .v = self.v * other.v };
    }
    pub fn dot(self: Vec3, other: Vec3) f64 {
        const prod = self.v * other.v;
        return @reduce(.Add, prod);
    }

    pub fn cross(self: Vec3, other: Vec3) Vec3 {
        return init(
            self.y() * other.z() - self.z() * other.y(),
            self.z() * other.x() - self.x() * other.z(),
            self.x() * other.y() - self.y() * other.x(),
        );
    }
    pub fn dot_self(self: Vec3) f64 {
        return self.dot(self);
    }
    pub fn length(self: Vec3) f64 {
        return std.math.sqrt(self.dot_self());
    }

    pub fn unit_vector(self: Vec3) Vec3 {
        return self.scale(1.0 / self.length());
    }
    pub fn near_zero(self: Vec3) bool {
        const s = 1e-8;
        const r = @abs(self.v[0]) < s and @abs(self.v[1]) < s and @abs(self.v[2]) < s;
        return r;
    }
    // [0,1)
    pub fn random(rng: std.Random) Vec3 {
        return random_range(rng, 0, 1);
    }
    pub fn random_range(rng: std.Random, min: f64, max: f64) Vec3 {
        return init(
            random_f64_range(rng, min, max),
            random_f64_range(rng, min, max),
            random_f64_range(rng, min, max),
        );
    }
    // 返回单位球内的随机向量
    pub fn random_unit_sphere(rand: std.Random) Vec3 {
        var lensq: f64 = 0;
        var square_vec3: Vec3 = undefined;
        while (true) {
            const cube_vec3 = Vec3.random_range(rand, -1, 1);
            lensq = cube_vec3.dot_self();
            // 很小的浮点数平方可能会等于0, 导致归一化为无穷大, f64时需要大于 e-160
            if (lensq <= 1 and lensq > 1.0e-160) {
                square_vec3 = cube_vec3;
                break;
            }
        }

        const len = math.sqrt(lensq);
        return square_vec3.div_scalar(len);
    }

    // 圆盘内采样
    pub fn random_unit_circle(rand: std.Random) Vec3 {
        var lensq: f64 = 0;
        while (true) {
            const random_vec2 = init(
                random_f64_range(rand, -1, 1),
                random_f64_range(rand, -1, 1),
                0,
            );

            lensq = random_vec2.dot_self();
            if (lensq < 1) {
                return random_vec2;
            }
        }
    }
    pub fn random_on_hemisphere(rand: std.Random, normal: Vec3) Vec3 {
        const r = random_unit_sphere(rand);
        if (normal.dot(r) > 0) {
            return r;
        } else {
            return r.scale(-1);
        }
    }

    // 反射
    pub fn reflect(v: Vec3, normal: Vec3) Vec3 {
        const b_len = Vec3.dot(v, normal);
        const b = normal.scale(-2 * b_len);
        return v.add(b);
    }

    // 折射
    pub fn refract(uv: Vec3, normal: Vec3, etai_over_etai: f64) Vec3 {
        const cos_theta = @min(normal.dot(uv.scale(-1)), 1.0);
        const r_out_perp = normal.scale(cos_theta).add(uv).scale(etai_over_etai);
        const r_out_parallel = normal.scale(-1 * math.sqrt(@abs(1.0 - r_out_perp.dot_self())));
        return r_out_perp.add(r_out_parallel);
    }
};
