const std = @import("std");
const Io = std.Io;
const sqrt = std.math.sqrt;
const math = std.math;

const raytracing = @import("raytracing");

const Color = Vec3;

fn linear_to_gamma(l: f64) f64 {
    if (l > 0) {
        return sqrt(l);
    }
    return 0;
}

fn write_color(writer: *std.Io.Writer, unit_color: Color) !void {
    const Color_Dep = 255.999;

    var rgb: [3]usize = undefined;
    inline for (0..3) |index| {
        const color = unit_color.v[index];
        const gamma = linear_to_gamma(color);
        rgb[index] = @floor(gamma * Color_Dep);
    }

    try writer.print("{d} {d} {d}\n", .{ rgb[0], rgb[1], rgb[2] });
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    var prng = std.Random.DefaultPrng.init(blk: {
        // 也可以固定一个种子, 比如 12345
        var seed: u64 = undefined;
        // 使用 io.random 填充种子
        io.random(std.mem.asBytes(&seed));
        break :blk seed;
    });
    const rand = prng.random();

    const file = try std.Io.Dir.cwd().createFile(
        io,
        "image.ppm",
        .{},
    );
    defer file.close(io);
    var file_buffer: [4096]u8 = undefined;
    var file_writer = file.writer(io, &file_buffer);

    const WorldMaxObj = 1000;
    var world_buffer: [WorldMaxObj]HitAble = undefined;
    var current_world: World = .{
        .objs = .initBuffer(&world_buffer),
    };
    try init_world(&current_world, rand);

    var current_camera = Camera{
        .image_width = 1200,
        .samples_per_pixel = 50,
        .max_depth = 50,

        .lookfrom = .init(13, 2, 3),
        .lookat = .init(0, 0, 0),
        .vup = .init(0, 1, 0),
        .vfov = 20,
        .focus_dist = 10,
        .defocus_angle = 0.6,
    };
    current_camera.init();
    try current_camera.render(&file_writer.interface, rand, &current_world);

    try file_writer.flush();
}

pub const ScatterRecord = struct {
    ray: Ray, // 反射光线
    attenuation: Color, // 颜色衰减
};

pub const MaterialDyn = union(enum) {
    const Self = @This();
    lambertion: Lambertion,
    metal: Metal,
    dielectric: Dielectric,

    pub fn init(impl: anytype) Self {
        return init_enum_by_type(Self, impl);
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
        const sin_theta = sqrt(1 - cos_theta * cos_theta);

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

fn init_world(current_world: *World, rand: std.Random) !void {
    const material_ground = MaterialDyn.init(Lambertion.init(0.5, 0.5, 0.5, rand));
    try current_world.objs.appendBounded(.init(Sphere.init(.init(0, -1000, 0), 1000, material_ground)));

    var aa: isize = -11;
    while (aa < 11) : (aa += 1) {
        var bb: isize = -11;
        while (bb < 11) : (bb += 1) {
            const a: f64 = @floatFromInt(aa);
            const b: f64 = @floatFromInt(bb);

            const choose_mat = random_f64_range(rand, 0, 1);
            const center: Point = .init(
                a + 0.9 * random_f64_range(rand, 0, 1),
                0.2,
                b + 0.9 * random_f64_range(rand, 0, 1),
            );

            if (center.sub(Point.init(4, 0.2, 0)).length() > 0.9) {
                if (choose_mat < 0.8) {
                    const albedo = Color.random(rand).hadamard_product(Color.random(rand));
                    const m = MaterialDyn.init(Lambertion.init(albedo.x(), albedo.y(), albedo.z(), rand));
                    try current_world.objs.appendBounded(.init(Sphere.init(center, 0.2, m)));
                } else if (choose_mat < 0.95) {
                    const albedo = Color.random_range(rand, 0.5, 1);
                    const fuzz = UnitF64.init_unwrap(random_f64_range(rand, 0, 0.5));
                    const m = MaterialDyn.init(Metal.init(albedo.x(), albedo.y(), albedo.z(), fuzz, rand));
                    try current_world.objs.appendBounded(.init(Sphere.init(center, 0.2, m)));
                } else {
                    const m = MaterialDyn.init(Dielectric.init(1.5, rand));
                    try current_world.objs.appendBounded(.init(Sphere.init(center, 0.2, m)));
                }
            }
        }
    }

    const m1 = MaterialDyn.init(Dielectric.init(1.5, rand));
    try current_world.objs.appendBounded(.init(Sphere.init(.init(0, 1, 0), 1.0, m1)));
    const m2 = MaterialDyn.init(Lambertion.init(0.4, 0.2, 0.1, rand));
    try current_world.objs.appendBounded(.init(Sphere.init(.init(-4, 1, 0), 1.0, m2)));
    const m3 = MaterialDyn.init(Metal.init(0.7, 0.6, 0.5, .init_unwrap(0.0), rand));
    try current_world.objs.appendBounded(.init(Sphere.init(.init(4, 1, 0), 1.0, m3)));

    return;
}

pub const World = struct {
    objs: std.ArrayList(HitAble),

    fn hit(self: *const World, ray: Ray, t_range: Interval) ?HitRecord {
        var more_min_t = t_range.max;
        var min_hit_record: ?HitRecord = null;
        // 找相交的最小距离, 慢慢限制obj.hit的max_t
        for (self.objs.items) |obj| {
            if (obj.hit(ray, t_range.set_max(more_min_t))) |hit_record| {
                more_min_t = hit_record.t;
                min_hit_record = hit_record;
            }
        }
        return min_hit_record;
    }
};

pub const HitAble = union(enum) {
    const Self = @This();
    sphere: Sphere,

    fn init(impl: anytype) Self {
        return init_enum_by_type(Self, impl);
    }
    fn hit(self: HitAble, ray: Ray, t_range: Interval) ?HitRecord {
        switch (self) {
            .sphere => |s| {
                return s.hit(ray, t_range);
            },
        }
    }
};

pub const Sphere = struct {
    center: Point,
    radius: f64,
    material: MaterialDyn,

    fn init(center: Point, radius: f64, material: MaterialDyn) Sphere {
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
        const sqrtd = sqrt(discriminant);

        var root = (h - sqrtd) / a;
        if (!t_range.surround(root)) {
            root = (h + sqrtd) / a;
            if (!t_range.surround(root)) {
                return null;
            }
        }

        const hit_point = ray.at(root);
        var result: HitRecord = undefined;
        result.t = root;
        result.p = hit_point;
        // 这里归一化了法线
        result.set_face_normal(ray, hit_point.sub(self.center).div_scalar(self.radius));

        result.material = self.material;
        return result;
    }
};

pub const Camera = struct {
    image_width: usize = 400,
    aspect_ratio: f64 = 16.0 / 9.0,
    viewport_height: f64 = 2.0,
    // focal_length: f64 = 1.0,    //
    camera_center: Point = Point.init(0, 0, 0),
    samples_per_pixel: usize = 10, // 抗锯齿, 随机位置的次数, 颜色取平均
    max_depth: usize = 10, // 计算漫反射颜色的最大深度, 防止爆栈
    vfov: f64 = 90,
    lookfrom: Vec3 = .init(0, 0, 0),
    lookat: Vec3 = .init(0, 0, -1),
    vup: Vec3 = .init(0, 1, 0),
    focus_dist: f64 = 10,
    defocus_angle: f64 = 0,

    image_height: usize = undefined,
    viewport_width: f64 = undefined,
    viewport_u: Vec3 = undefined,
    viewport_v: Vec3 = undefined,
    pixel_delta_u: Vec3 = undefined,
    pixel_delta_v: Vec3 = undefined,

    viewport_upper_left: Point = undefined,
    pixel00_loc: Point = undefined,
    samples_pre_pixel_scale: f64 = undefined,

    u: Vec3 = undefined,
    v: Vec3 = undefined,
    w: Vec3 = undefined,
    defocus_disk_u: Vec3 = undefined,
    defocus_disk_v: Vec3 = undefined,

    fn init(self: *Camera) void {
        self.camera_center = self.lookfrom;
        // self.focal_length = self.lookfrom.sub(self.lookat).length();

        self.image_height = @max(1, @as(usize, @floor(@as(f64, @floatFromInt(self.image_width)) / self.aspect_ratio)));

        const theta: f64 = math.pi * self.vfov / 180;
        const h = math.tan(theta / 2);
        self.viewport_height = h * self.focus_dist * 2;
        self.viewport_width = self.viewport_height * (@as(f64, @floatFromInt(self.image_width)) / @as(f64, @floatFromInt(self.image_height)));

        self.w = self.lookfrom.sub(self.lookat).unit_vector();
        self.u = self.vup.cross(self.w).unit_vector();
        self.v = self.w.cross(self.u);

        self.viewport_u = self.u.scale(self.viewport_width);
        self.viewport_v = self.v.scale(-1 * self.viewport_height);

        self.pixel_delta_u = self.viewport_u.div_scalar(self.image_width);
        self.pixel_delta_v = self.viewport_v.div_scalar(self.image_height);

        self.viewport_upper_left = self.camera_center
            .sub(self.w.scale(self.focus_dist))
            .sub(self.viewport_u.div_scalar(2))
            .sub(self.viewport_v.div_scalar(2));

        self.pixel00_loc = self.viewport_upper_left.add(self.pixel_delta_u.div_scalar(2))
            .add(self.pixel_delta_v.div_scalar(2));

        const defocus_radius = self.focus_dist * math.tan(degrees_to_radians(self.defocus_angle / 2.0));
        self.defocus_disk_u = self.u.scale(defocus_radius);
        self.defocus_disk_v = self.v.scale(defocus_radius);

        self.samples_pre_pixel_scale = 1.0 / @as(f64, @floatFromInt(self.samples_per_pixel));

        std.debug.print("\n>>> image_w: {any} \n", .{self.image_width});
        std.debug.print("\n>>> image_h: {any} \n", .{self.image_height});
        std.debug.print("\n>>> viewport_w: {any} \n", .{self.viewport_width});
        std.debug.print("\n>>> viewport_h: {any} \n", .{self.viewport_height});
        std.debug.print("\n>>> pixel_delta_u: {any} \n", .{self.pixel_delta_u});
        std.debug.print("\n>>> pixel_delta_v: {any} \n", .{self.pixel_delta_v});
        std.debug.print("\n>>> sample: {any} \n", .{self.samples_per_pixel});
        std.debug.print("\n>>> sample_scale: {any} \n", .{self.samples_pre_pixel_scale});
    }

    fn render(self: *const Camera, writer: *std.Io.Writer, rand: std.Random, world: *const World) !void {
        const w = self.image_width;
        const h = self.image_height;
        const max_depth = self.max_depth;

        try writer.print("P3\n{d} {d}\n255\n", .{ w, h });
        for (0..h) |j| {
            std.debug.print("\rscanlines . remain: {d} ", .{h - j});
            for (0..w) |i| {
                var color_sum = Vec3.zero;

                for (0..self.samples_per_pixel) |_| {
                    const r = self.get_ray(i, j, rand);
                    const single_color = ray_color(rand, r, world, max_depth);
                    color_sum = color_sum.add(single_color);
                }
                const color = color_sum.scale(self.samples_pre_pixel_scale);
                try write_color(writer, color);
            }
        }
        std.debug.print("\rDone.           ", .{});
    }

    fn get_ray(self: Camera, i: usize, j: usize, rand: std.Random) Ray {
        const camera_center = self.camera_center;
        const pixel_delta_u = self.pixel_delta_u;
        const pixel_delta_v = self.pixel_delta_v;
        const pixel00_loc = self.pixel00_loc;

        const rand_offset_pixel = sample_square(rand);

        const rand_pixel = pixel00_loc
            .add(pixel_delta_u.scale(@as(f64, @floatFromInt(i)) + rand_offset_pixel.x()))
            .add(pixel_delta_v.scale(@as(f64, @floatFromInt(j)) + rand_offset_pixel.y()));

        // 看看光圈大小, 有光圈就随机
        const ray_origin = if (self.defocus_angle <= 0) camera_center else self.defocus_disk_sample(rand);
        const ray_direction = rand_pixel.sub(ray_origin);
        return Ray.init(ray_origin, ray_direction);
    }
    // 随机光圈上的一点, 没有厚度
    fn defocus_disk_sample(self: *const Camera, rand: std.Random) Point {
        const p = Vec3.random_unit_circle(rand);
        return self.camera_center.add(self.defocus_disk_u.scale(p.x())).add(self.defocus_disk_v.scale(p.y()));
    }
    fn sample_square(rand: std.Random) Vec3 {
        return Vec3.init(rand.float(f64) - 0.5, rand.float(f64) - 0.5, 0);
    }

    fn ray_color(rand: std.Random, ray: Ray, world: *const World, depth: usize) Color {
        if (depth <= 0) {
            // std.debug.print("耗尽了光线次数, 黑色", .{});
            return Color.zero;
        }

        // 将t的最小值设为 0.001, 是因为浮点数不是理想的实数, 计算可能导致计算的光线和物体相交的点与实际相差一点点
        // 可能计算交点刚好在球的外部一点点, 然后新的反射光线又和球相交
        // 如果最小值是0, 相当于反射光的起点就是和球相交的交点, 最终会呈现黑点
        const hit = world.hit(ray, Interval.nature.set_min(0.001));
        if (hit) |hit_record| {
            // 随机漫反射
            // const new_direction = random_on_hemisphere(rand, hit_record.normal);
            // const new_ray = Ray.init(hit_record.p, new_direction);

            // 郎伯反射
            // const new_direction = Vec3.random_on_hemisphere(rand, hit_record.normal);
            // const new_ray: Ray = Ray.init(hit_record.p, hit_record.normal.add(new_direction));
            if (hit_record.material.scatter(ray, hit_record)) |mater_record| {
                const new_ray = mater_record.ray;
                const a = mater_record.attenuation; // 颜色衰减
                return ray_color(rand, new_ray, world, depth - 1).hadamard_product(a);
            }
            return Color.zero;
        }
        // [-1,1]
        const unit_dir = ray.direction.unit_vector();
        // [0,1] a=(y-min)/(max-min)=(y+1)/2
        const a = 0.5 * (unit_dir.y() + 1.0);
        const start_color = Color.init(1.0, 1.0, 1.0);
        const end_color = Color.init(0.5, 0.7, 1.0);
        const color = start_color.scale(1 - a).add(end_color.scale(a));

        return color;
    }
};
pub const Interval = struct {
    min: f64,
    max: f64,

    const empty = Interval.init(std.math.floatMax(f64), std.math.floatMin(f64));
    const universe = Interval.init(std.math.floatMin(f64), std.math.floatMax(f64));

    const nature = Interval.init(0, std.math.floatMax(f64));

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
const Point = Vec3;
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
pub const Vec3 = struct {
    v: @Vector(3, f64),

    const zero: Vec3 = .splat(0);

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
    fn random_unit_sphere(rand: std.Random) Vec3 {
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

        const len = sqrt(lensq);
        return square_vec3.div_scalar(len);
    }

    // 圆盘内采样
    fn random_unit_circle(rand: std.Random) Vec3 {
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
    fn random_on_hemisphere(rand: std.Random, normal: Vec3) Vec3 {
        const r = random_unit_sphere(rand);
        if (normal.dot(r) > 0) {
            return r;
        } else {
            return r.scale(-1);
        }
    }

    // 反射
    fn reflect(v: Vec3, normal: Vec3) Vec3 {
        const b_len = Vec3.dot(v, normal);
        const b = normal.scale(-2 * b_len);
        return v.add(b);
    }

    // 折射
    fn refract(uv: Vec3, normal: Vec3, etai_over_etai: f64) Vec3 {
        const cos_theta = @min(normal.dot(uv.scale(-1)), 1.0);
        const r_out_perp = normal.scale(cos_theta).add(uv).scale(etai_over_etai);
        const r_out_parallel = normal.scale(-1 * sqrt(@abs(1.0 - r_out_perp.dot_self())));
        return r_out_perp.add(r_out_parallel);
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
pub fn degrees_to_radians(angle: f64) f64 {
    return math.pi * angle / 180;
}
