const std = @import("std");
const Io = std.Io;
const sqrt = std.math.sqrt;
const math = std.math;

const raytracing = @import("raytracing");
const hitable = raytracing.hitable;
const camera = raytracing.camera;
const world = raytracing.world;
const material = raytracing.material;

const World = world.World;
const Camera = camera.Camera;
const MaterialDyn = material.MaterialDyn;
const Lambertion = material.Lambertion;
const Metal = material.Metal;
const Dielectric = material.Dielectric;
const Sphere = hitable.Sphere;
const random_f64_range = raytracing.random_f64_range;
const Point = raytracing.Point;
const Color = raytracing.Color;
const UnitF64 = raytracing.UnitF64;
const Ray = raytracing.Ray;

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
    var world_buffer: [WorldMaxObj]hitable.HitAble = undefined;
    var current_world: World = .{
        .objs = .initBuffer(&world_buffer),
    };
    try init_world(&current_world, rand);

    var current_camera = Camera{
        .image_width = 400,
        .samples_per_pixel = 20,
        .max_depth = 10,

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
