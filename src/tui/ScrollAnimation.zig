const std = @import("std");

pub const Curve = @import("config").ScrollAnimationCurve;

const Self = @This();

pos: Pos = .{},
motion: Motion = .none,
last_glide_us: i64 = 0,
/// the size of a cell in pixels at the last update, to measure speeds
cell_px: u16 = 1,
/// the time of the last update
last_update_us: i64 = 0,

pub const Pos = struct {
    cell: usize = 0,
    offset: u16 = 0,

    pub fn at(cell: usize) Pos {
        return .{ .cell = cell };
    }

    pub fn order(a: Pos, b: Pos) std.math.Order {
        return switch (std.math.order(a.cell, b.cell)) {
            .eq => std.math.order(a.offset, b.offset),
            else => |o| o,
        };
    }

    pub fn eql(a: Pos, b: Pos) bool {
        return a.order(b) == .eq;
    }

    pub fn min(a: Pos, b: Pos) Pos {
        return if (a.order(b) == .gt) b else a;
    }

    pub fn fit(self: Pos, cell_px: u16) Pos {
        return if (self.offset >= cell_px) .{ .cell = self.cell + 1 } else self;
    }

    pub fn to_px(self: Pos, cell_px: u16) i64 {
        return @as(i64, @intCast(self.cell)) * cell_px + self.offset;
    }

    pub fn from_px(px: i64, cell_px: u16) Pos {
        const size: i64 = @max(1, cell_px);
        const clamped = @max(0, px);
        return .{ .cell = @intCast(@divFloor(clamped, size)), .offset = @intCast(@mod(clamped, size)) };
    }
};

pub const Motion = union(enum) {
    none,
    glide: Glide,
};

pub const Glide = struct {
    from: Pos,
    dest: Pos,
    start_us: i64,
    duration_us: i64,
    curve: Curve,
    /// the amplitude in pixels of the motion added to the curve, so that the
    /// glide starts at the speed of the glide it replaced: carry(t) is zero at
    /// both ends, has the slope one at the start and zero at the end
    carry_px: f64 = 0,

    pub fn pos_at(self: Glide, now_us: i64, cell_px: u16) Pos {
        if (self.done(now_us)) return self.dest;
        return Pos.from_px(@intFromFloat(@round(self.px_at(now_us, cell_px))), cell_px);
    }

    /// the position in pixels, unrounded
    pub fn px_at(self: Glide, now_us: i64, cell_px: u16) f64 {
        const from_px: f64 = @floatFromInt(self.from.to_px(cell_px));
        const dest_px: f64 = @floatFromInt(self.dest.to_px(cell_px));
        if (self.done(now_us)) return dest_px;
        const elapsed: f64 = @floatFromInt(@max(0, now_us - self.start_us));
        const t = elapsed / @as(f64, @floatFromInt(self.duration_us));
        const px = from_px + (dest_px - from_px) * ease(self.curve, t) + self.carry_px * t * (1 - t) * (1 - t);
        // the carried speed must not take it past its destination
        return if (dest_px >= from_px) @min(px, dest_px) else @max(px, dest_px);
    }

    /// the speed in pixels per microsecond
    pub fn velocity_at(self: Glide, now_us: i64, cell_px: u16) f64 {
        if (self.done(now_us)) return 0;
        const dest_px: f64 = @floatFromInt(self.dest.to_px(cell_px));
        // stopped at the destination before the end
        if (self.px_at(now_us, cell_px) == dest_px) return 0;
        const delta = dest_px - @as(f64, @floatFromInt(self.from.to_px(cell_px)));
        const duration: f64 = @floatFromInt(self.duration_us);
        const t = @as(f64, @floatFromInt(@max(0, now_us - self.start_us))) / duration;
        return (delta * ease_slope(self.curve, t) + self.carry_px * (1 - t) * (1 - 3 * t)) / duration;
    }

    pub fn done(self: Glide, now_us: i64) bool {
        return now_us - self.start_us >= self.duration_us;
    }
};

pub const Timing = struct {
    now_us: i64,
    min_lag_ms: usize,
    max_lag_ms: usize,
    curve: Curve,
};

pub fn ease(curve: Curve, t_: f64) f64 {
    const t = std.math.clamp(t_, 0, 1);
    return switch (curve) {
        .linear => t,
        .ease_out_quad => 1 - (1 - t) * (1 - t),
        .ease_out_cubic => 1 - (1 - t) * (1 - t) * (1 - t),
        .ease_in_out_cubic => if (t < 0.5) 4 * t * t * t else 1 - std.math.pow(f64, -2 * t + 2, 3) / 2,
    };
}

/// the derivative of ease
pub fn ease_slope(curve: Curve, t_: f64) f64 {
    const t = std.math.clamp(t_, 0, 1);
    return switch (curve) {
        .linear => 1,
        .ease_out_quad => 2 * (1 - t),
        .ease_out_cubic => 3 * (1 - t) * (1 - t),
        .ease_in_out_cubic => if (t < 0.5) 12 * t * t else 3 * (2 - 2 * t) * (2 - 2 * t),
    };
}

pub fn dest(self: *const Self) Pos {
    return switch (self.motion) {
        .none => self.pos,
        .glide => |g| g.dest,
    };
}

pub fn animating(self: *const Self) bool {
    return self.motion != .none;
}

pub fn jump_to(self: *Self, pos: Pos) void {
    self.pos = pos;
    self.motion = .none;
}

/// Glide to dest_. A glide that replaces a running one starts where that one
/// is and at its speed, so that repeated glides, such as from a spinning
/// wheel, move continuously, as Chromium animates scrolling.
pub fn glide_to(self: *Self, dest_: Pos, timing: Timing) void {
    const elapsed_us = timing.now_us - self.last_glide_us;
    self.last_glide_us = timing.now_us;
    // where the running glide is now, which update() has not stored yet, and
    // its speed in pixels per microsecond, if it is still moving
    var from = self.pos;
    var velocity: ?f64 = null;
    switch (self.motion) {
        .none => {},
        .glide => |g| {
            // the same destination, such as at the end of the content, keeps
            // the running glide, a new one would take longer to get there
            if (g.dest.eql(dest_)) return;
            from = g.pos_at(timing.now_us, self.cell_px);
            if (!g.done(timing.now_us)) velocity = g.velocity_at(timing.now_us, self.cell_px);
        },
    }
    if (from.eql(dest_)) {
        // update() stores the position
        self.motion = if (self.pos.eql(dest_)) .none else .{ .glide = .{
            .from = from,
            .dest = dest_,
            .start_us = timing.now_us,
            .duration_us = 0,
            .curve = timing.curve,
        } };
        return;
    }
    const min_lag_us: i64 = @intCast(timing.min_lag_ms * std.time.us_per_ms);
    const max_lag_us: i64 = @intCast(timing.max_lag_ms * std.time.us_per_ms);
    var duration: f64 = @floatFromInt(@max(@min(elapsed_us, max_lag_us), min_lag_us));
    const delta: f64 = @floatFromInt(dest_.to_px(self.cell_px) - from.to_px(self.cell_px));
    // speed away from the destination is not kept, it would move the position
    // beyond where it was, out of the range of the content
    if (velocity) |v| if (v * delta <= 0) {
        velocity = null;
    };
    // at most 2.5 times the time the distance takes at the current speed, as
    // in Chromium, so that the carried speed does not overshoot
    if (velocity) |v| duration = @min(duration, 2.5 * delta / v);
    self.motion = .{
        .glide = .{
            .from = from,
            .dest = dest_,
            .start_us = timing.now_us,
            .duration_us = @intFromFloat(@round(duration)),
            .curve = timing.curve,
            // a glide from rest starts at the speed of its curve
            .carry_px = if (velocity) |v| v * duration - delta * ease_slope(timing.curve, 0) else 0,
        },
    };
}

pub fn retarget(self: *Self, dest_: Pos) void {
    switch (self.motion) {
        .none => self.jump_to(dest_),
        .glide => |*g| if (!g.dest.eql(dest_)) {
            self.drop_carry();
            g.dest = dest_;
        },
    }
}

/// Restart the running glide from where it is, for the rest of its time and
/// without the motion it carried from the glide it replaced, which only fits
/// the endpoints it was computed for: call before changing them.
fn drop_carry(self: *Self) void {
    switch (self.motion) {
        .none => {},
        .glide => |*g| {
            if (g.carry_px == 0) return;
            const now = @max(self.last_update_us, g.start_us);
            const end = g.start_us + g.duration_us;
            g.from = g.pos_at(now, self.cell_px);
            g.start_us = now;
            g.duration_us = @max(0, end - now);
            g.carry_px = 0;
        },
    }
}

pub fn update(self: *Self, now_us: i64, cell_px: u16) void {
    self.last_update_us = now_us;
    self.fit(cell_px);
    switch (self.motion) {
        .none => {},
        .glide => |g| {
            self.pos = g.pos_at(now_us, cell_px);
            if (g.done(now_us)) self.motion = .none;
        },
    }
}

pub fn fit(self: *Self, cell_px: u16) void {
    self.pos = self.pos.fit(cell_px);
    switch (self.motion) {
        .none => {},
        .glide => |*g| {
            // the carried motion is in pixels of the old size
            if (@max(1, cell_px) != self.cell_px or !g.from.eql(g.from.fit(cell_px)) or !g.dest.eql(g.dest.fit(cell_px)))
                self.drop_carry();
            g.from = g.from.fit(cell_px);
            g.dest = g.dest.fit(cell_px);
        },
    }
    self.cell_px = @max(1, cell_px);
}

pub fn clamp(self: *Self, max: Pos) void {
    self.pos = self.pos.min(max);
    switch (self.motion) {
        .none => {},
        .glide => |*g| {
            if (g.from.order(max) == .gt or g.dest.order(max) == .gt) self.drop_carry();
            g.from = g.from.min(max);
            g.dest = g.dest.min(max);
            if (self.pos.eql(g.dest)) self.motion = .none;
        },
    }
}
