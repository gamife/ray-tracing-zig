const std = @import("std");

const root = @import("root.zig");

const hitable = root.hitable;
const HitAble = hitable.HitAble;
const HitRecord = hitable.HitRecord;

const Ray = root.Ray;
const Interval = root.Interval;

pub const World = struct {
    objs: std.ArrayList(HitAble),

    pub fn hit(self: *const World, ray: Ray, t_range: Interval) ?HitRecord {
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
