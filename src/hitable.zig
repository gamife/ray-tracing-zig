const math = @import("std").math;
const root = @import("root.zig");
const Point = root.Point;
const Color = root.Color;
const Vec3 = root.Vec3;
const MaterialDyn = root.material.MaterialDyn;
const Ray = root.Ray;
const Interval = root.Interval;

pub const HitAble = union(enum) {
    const Self = @This();
    sphere: Sphere,

    pub fn init(impl: anytype) Self {
        return root.init_enum_by_type(Self, impl);
    }
    pub fn hit(self: HitAble, ray: Ray, t_range: Interval) ?HitRecord {
        switch (self) {
            .sphere => |s| {
                return s.hit(ray, t_range);
            },
        }
    }
};

pub const HitRecord = struct {
    t: f64,
    p: Point,
    normal: Vec3,
    front_face: FaceDir,
    material: MaterialDyn,

    pub fn set_face_normal(self: *HitRecord, ray: Ray, outward_normal: Vec3) void {
        const front_face = ray.direction.dot(outward_normal) < 0;
        if (front_face) {
            self.normal = outward_normal;
            self.front_face = .Front;
        } else {
            self.normal = outward_normal.scale(-1.0);
            self.front_face = .Back;
        }
    }
};

pub const FaceDir = enum {
    Front,
    Back,
};

pub const Sphere = struct {
    center: Point,
    radius: f64,
    material: MaterialDyn,

    pub fn init(center: Point, radius: f64, material: MaterialDyn) Sphere {
        return .{ .center = center, .radius = @max(0, radius), .material = material };
    }
    fn hit(self: Sphere, ray: Ray, t_range: Interval) ?HitRecord {
        const oc = self.center.sub(ray.origin);
        const a = ray.direction.dot_self();
        const h = oc.dot(ray.direction);
        const c = oc.dot_self() - self.radius * self.radius;

        const discriminant = h * h - a * c;
        if (discriminant < 0) {
            return null;
        }
        const sqrtd = math.sqrt(discriminant);

        var r = (h - sqrtd) / a;
        if (!t_range.surround(r)) {
            r = (h + sqrtd) / a;
            if (!t_range.surround(r)) {
                return null;
            }
        }

        const hit_point = ray.at(r);
        var result: HitRecord = undefined;
        result.t = r;
        result.p = hit_point;
        // 这里归一化了法线
        result.set_face_normal(ray, hit_point.sub(self.center).div_scalar(self.radius));

        result.material = self.material;
        return result;
    }
};
