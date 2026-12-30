const std = @import("std");
const math = std.math;

const root = @import("root.zig");
const common = root.common;
const World = root.world.World;
const random_f64_range = root.random_f64_range;
const Point = root.Point;
const Color = root.Color;
const Vec3 = root.Vec3;
const Ray = root.Ray;
const Interval = root.Interval;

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

    pub fn init(self: *Camera) void {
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

        const defocus_radius = self.focus_dist * math.tan(common.degrees_to_radians(self.defocus_angle / 2.0));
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

    pub fn render(self: *const Camera, writer: *std.Io.Writer, rand: std.Random, world: *const World) !void {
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
                try root.write_color(writer, color);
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
