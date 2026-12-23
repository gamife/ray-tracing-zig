const std = @import("std");
const Io = std.Io;
const sqrt = std.math.sqrt;

const raytracing = @import("raytracing");

const Color = Vec3;
const Color_Dep = 255.999;

fn write_color(writer: *std.Io.Writer, unit_color: Color) !void {
    const r = @as(usize, @floor(unit_color.x() * Color_Dep));
    const g = @as(usize, @floor(unit_color.y() * Color_Dep));
    const b = @as(usize, @floor(unit_color.z() * Color_Dep));
    try writer.print("{d} {d} {d}\n", .{ r, g, b });
}

fn render(writer: *std.Io.Writer, w: usize, h: usize) !void {
    const camera_center = Point.init(0, 0, 0);

    const viewport_u = Vec3.init(Viewport_Width, 0, 0);
    const viewport_v = Vec3.init(0, -Viewport_Height, 0);

    const pixel_delta_u = viewport_u.div_scalar(image_width);
    const pixel_delta_v = viewport_v.div_scalar(image_height);

    const viewport_upper_left = camera_center.sub(Vec3.init(0, 0, focal_length)).sub(viewport_u.div_scalar(2)).sub(viewport_v.div_scalar(2));
    const pixel00_loc = viewport_upper_left.sub(pixel_delta_u.div_scalar(2))
        .sub(pixel_delta_v.div_scalar(2));

    std.debug.print("\n>>> image_w: {any} \n", .{image_width});
    std.debug.print("\n>>> image_h: {any} \n", .{image_height});
    std.debug.print("\n>>> viewport_w: {any} \n", .{Viewport_Width});
    std.debug.print("\n>>> viewport_h: {any} \n", .{Viewport_Height});
    std.debug.print("\n>>> pixel_delta_u: {any} \n", .{pixel_delta_u});
    std.debug.print("\n>>> pixel_delta_v: {any} \n", .{pixel_delta_v});

    try writer.print("P3\n{d} {d}\n255\n", .{ w, h });
    for (0..h) |j| {
        std.debug.print("\rscanlines . remain: {d} ", .{h - j});
        for (0..w) |i| {
            const pixel_center = pixel00_loc
                .add(pixel_delta_u.scale(i))
                .add(pixel_delta_v.scale(j));
            const ray_direction = pixel_center.sub(camera_center);
            const r: Ray = .init(camera_center, ray_direction);
            const color = ray_color(r, &current_world);
            try write_color(writer, color);
        }
    }
    std.debug.print("\rDone.           ", .{});
}

const Aspect_Ratia = 16.0 / 9.0;
const image_width: usize = 400;
const image_height: usize = @max(1, @as(usize, @floor(@as(f64, image_width) / Aspect_Ratia)));
const Viewport_Height: f64 = 2.0;
const Viewport_Width: f64 = Viewport_Height * (@as(f64, @floatFromInt(image_width)) / @as(f64, @floatFromInt(image_height)));
const focal_length = 1.0;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const file = try std.Io.Dir.cwd().createFile(
        io,
        "image.ppm",
        .{},
    );
    defer file.close(io);

    var buffer: [4096]u8 = undefined;
    var file_writer = file.writer(io, &buffer);

    try init_world();
    try render(&file_writer.interface, image_width, image_height);
    try file_writer.flush();
}

pub const HitRecord = struct {
    t: f64,
    p: Point,
    normal: Vec3,
    front_face: FaceDir,

    pub fn set_face_normal(self: *HitRecord, ray: Ray, outward_normal: Vec3) void {
        const front_face = ray.direction.dot(outward_normal) < 0;
        if (front_face) {
            self.normal = outward_normal;
            self.front_face = .Front;
        } else {
            self.normal = outward_normal;
            self.front_face = .Back;
        }
    }
};

pub const FaceDir = enum {
    Front,
    Back,
};

pub const WorldMaxObj = 10;
pub var world_buffer: [WorldMaxObj]HitAble = undefined;
pub var current_world: World = .{
    .objs = .initBuffer(&world_buffer),
};
fn init_world() !void {
    // var w = World{
    //     .objs = std.ArrayList(HitAble).initBuffer(&world_buffer),
    // };
    try current_world.objs.appendBounded(.{ .sphere = .init(Point.init(0, 0, -1), 0.5) });
    try current_world.objs.appendBounded(.{ .sphere = .init(Point.init(0, -100.5, -1), 100) });
    return;
}

pub const World = struct {
    objs: std.ArrayList(HitAble),

    fn hit(self: *World, ray: Ray, t_range:Interval) ?HitRecord {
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
    sphere: Sphere,

    fn hit(self: HitAble, ray: Ray, t_range: Interval) ?HitRecord {
        switch (self) {
            .sphere => |s| {
                return s.hit(ray, t_range);
            },
        }
    }
};

pub const Interval = struct {
    min: f64,
    max: f64,

    const empty = Interval.init(std.math.floatMax(f64), std.math.floatMin(f64));
    const universe= Interval.init(std.math.floatMin(f64), std.math.floatMax(f64));

    const plus = Interval.init(0,std.math.floatMax(f64));
    
    pub fn init(min: f64, max: f64) Interval {
        return .{
            .max = max,
            .min = min,
        };
    }
    pub fn set_max(self: Interval, new_max:f64) Interval{
        var new = self;
        new.max = new_max;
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
};
pub const Sphere = struct {
    center: Point,
    radius: f64,
    fn init(center: Point, radius: f64) Sphere {
        return .{ .center = center, .radius = @max(0, radius) };
    }
    fn hit(self: Sphere, ray: Ray, t_range:Interval) ?HitRecord {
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
        result.set_face_normal(ray, hit_point.sub(self.center).div_scalar(self.radius));
        return result;
    }
};

fn ray_color(ray: Ray, world: *World) Color {
    const hit = world.hit(ray, Interval.plus);
    if (hit) |hit_record| {
        return hit_record.normal.add(Vec3.splat(1.0)).scale(0.5);
    }
    // [-1,1]
    const unit_dir = ray.direction.unitVector();
    // [0,1] a=(y-min)/(max-min)=(y+1)/2
    const a = 0.5 * (unit_dir.y() + 1.0);
    const start_color = Color.init(1.0, 1.0, 1.0);
    const end_color = Color.init(0.5, 0.7, 1.0);
    const color = start_color.scale(1 - a).add(end_color.scale(a));

    return color;
}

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

    pub fn unitVector(self: Vec3) Vec3 {
        return self.scale(1.0 / self.length());
    }
};
