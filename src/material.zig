const std = @import("std");
const math = std.math;
const root = @import("root.zig");
const Ray = root.Ray;
const Color = root.Color;
const UnitF64 = root.UnitF64;
const Vec3 = root.vec3.Vec3;
const HitRecord = root.hitable.HitRecord;
const random_f64_range = root.random_f64_range;

pub const MaterialDyn = union(enum) {
    const Self = @This();
    lambertion: Lambertion,
    metal: Metal,
    dielectric: Dielectric,

    pub fn init(impl: anytype) Self {
        return root.init_enum_by_type(Self, impl);
    }

    pub fn scatter(self: *const MaterialDyn, ray_in: Ray, hit_record: HitRecord) ?ScatterRecord {
        switch (self.*) {
            // 这里的inline else 有点意思
            inline else => |impl| {
                return impl.scatter(ray_in, hit_record);
            },
        }
    }
};

pub const ScatterRecord = struct {
    ray: Ray, // 反射光线
    attenuation: Color, // 颜色衰减
};

// 介电材料, 折射
pub const Dielectric = struct {
    const Self = @This();
    refraction_index: f64, // 折射率
    rand: std.Random,

    pub fn init(refraction_index: f64, rand: std.Random) Self {
        return .{
            .refraction_index = refraction_index,
            .rand = rand,
        };
    }
    pub fn scatter(self: *const Self, ray_in: Ray, hit_record: HitRecord) ?ScatterRecord {
        const attenuation = Color.init(1, 1, 1);

        const ri = switch (hit_record.front_face) {
            .Front => 1.0 / self.refraction_index,
            .Back => self.refraction_index,
        };

        const unit_in = ray_in.direction.unit_vector();
        const cos_theta = @min(hit_record.normal.dot(unit_in.scale(-1)), 1);
        const sin_theta = math.sqrt(1 - cos_theta * cos_theta);

        const cannot_refract = ri * sin_theta > 1.0;
        const new_direction = if (cannot_refract or reflectance(cos_theta, ri) > random_f64_range(self.rand, 0, 1))
            unit_in.reflect(hit_record.normal)
        else
            unit_in.refract(hit_record.normal, ri);

        // std.debug.print(
        //     "front_face: {}, ri: {}, normal: {}, direction: {}\n",
        //     .{ hit_record.front_face, ri, unit_normal, new_direction },
        // );
        const new_ray: Ray = Ray.init(hit_record.p, new_direction);
        return ScatterRecord{
            .ray = new_ray,
            .attenuation = attenuation,
        };
    }
    pub fn reflectance(cosine: f64, refraction_index: f64) f64 {
        const r0 = (1 - refraction_index) / (1.0 + refraction_index);
        const r2 = r0 * r0;
        return r2 + (1 - r2) * math.pow(f64, 1.0 - cosine, 5);
    }
};

pub const Metal = struct {
    albedo: Color,
    fuzz: UnitF64,
    rand: std.Random,
    pub fn init(x: f64, y: f64, z: f64, fuzz: UnitF64, rand: std.Random) Metal {
        return .{
            .albedo = Color.init(x, y, z),
            .fuzz = fuzz,
            .rand = rand,
        };
    }
    pub fn scatter(self: *const Metal, ray_in: Ray, hit_record: HitRecord) ?ScatterRecord {
        const reflect_dir = ray_in.direction.reflect(hit_record.normal);
        const fuzz_dir = reflect_dir.unit_vector().add(Vec3.random_unit_sphere(self.rand).scale(self.fuzz.raw));
        if (fuzz_dir.dot(hit_record.normal) < 0) {
            return null;
        }
        const new_ray: Ray = Ray.init(hit_record.p, fuzz_dir);
        return ScatterRecord{
            .ray = new_ray,
            .attenuation = self.albedo,
        };
    }
};

pub const Lambertion = struct {
    albedo: Color,
    rand: std.Random,
    pub fn init(x: f64, y: f64, z: f64, rand: std.Random) Lambertion {
        return .{
            .albedo = Color.init(x, y, z),
            .rand = rand,
        };
    }
    pub fn scatter(self: *const Lambertion, _: Ray, hit_record: HitRecord) ?ScatterRecord {
        const new_direction = Vec3.random_unit_sphere(self.rand);
        var reflection_direction = hit_record.normal.add(new_direction);
        // 舍弃太接近于0的
        if (Vec3.near_zero(reflection_direction)) {
            reflection_direction = hit_record.normal;
        }
        const new_ray: Ray = Ray.init(hit_record.p, reflection_direction);
        return ScatterRecord{
            .ray = new_ray,
            .attenuation = self.albedo,
        };
    }
};
