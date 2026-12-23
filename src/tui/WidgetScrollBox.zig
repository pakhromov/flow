const std = @import("std");
const Allocator = std.mem.Allocator;
const build_options = @import("build_options");

const tp = @import("thespian");
const root_mod = @import("soft_root").root;
const MouseEvent = @import("MouseEvent");

const renderer = @import("renderer");
const Plane = renderer.Plane;
const Layer = renderer.Layer;

const tui = @import("tui.zig");
const Widget = @import("Widget.zig");
const WidgetList = @import("WidgetList.zig");
const EdgeFade = @import("EdgeFade.zig");

const Self = @This();

pub const Options = struct {
    name: [:0]const u8,
    direction: Widget.Direction = .horizontal,
};

allocator: Allocator,
plane: Plane,
parent: Plane,
layer: *Layer,
inner: ?Widget = null,
direction: Widget.Direction,
box: Widget.Box = .{},
region_w_px: i32 = 0,
region_h_px: i32 = 0,
content_cells: usize = 0,
scroll_px: i32 = 0,
scroll_dest_px: i32 = 0,
/// pixels per second towards scroll_dest_px
animation_speed: f64 = 0,
animation_lag: f64 = 0,
animation_last_time: i64 = 0,
/// where the animation is, with the fraction of a pixel scroll_px leaves out
animation_pos: f64 = 0,
/// the scroll_px it last set, which something else changed when it differs
animation_px: i32 = 0,
/// when it last moved, in microseconds
animation_tick: i64 = 0,
/// the scroll_px of the last frame drawn
drawn_px: i32 = 0,
drag_anchor_px: ?i32 = null,
drag_origin_px: i32 = 0,
user_scrolled: bool = false,
follow_token: u64 = 0,
fade_cells: u16 = 0,
fade_color: ?Widget.Theme.Color = null,
fade: EdgeFade = .{},
z_index: ?Layer.Level = null,
layout_override: ?Widget.Layout = null,
inset: Inset = .{},
/// the cells to show before and after the widget that follow brings into
/// view, as the opaque part of the view, see scroll_into_view
follow_margin: Inset = .{},
/// how follow scrolls, .fixed or .duration for the same whatever the time
/// since the last scroll
follow_speed: SpeedFrom = .destination,

pub const Inset = struct {
    head: usize = 0,
    tail: usize = 0,
};

pub fn create(allocator: Allocator, parent: Plane, options: Options) error{OutOfMemory}!*Self {
    const self = try allocator.create(Self);
    errdefer allocator.destroy(self);
    const layer = try Layer.init(allocator, .{ .h = 1, .w = 1 });
    errdefer layer.deinit();
    const plane = try Plane.init(&(Widget.Box{}).opts(options.name), parent);
    self.* = .{
        .allocator = allocator,
        .plane = plane,
        .parent = parent,
        .layer = layer,
        .direction = options.direction,
    };
    return self;
}

pub fn deinit(self: *Self, allocator: Allocator) void {
    if (self.inner) |*w| w.deinit(self.allocator);
    self.plane.deinit();
    self.layer.deinit();
    self.fade.deinit();
    allocator.destroy(self);
}

pub fn widget(self: *Self) Widget {
    return Widget.to(self);
}

pub fn inner_plane(self: *Self) Plane {
    return self.layer.plane();
}

pub fn adopt(self: *Self, w: Widget) void {
    w.plane.window.screen = &self.layer.screen;
    w.plane.layer = self.layer;
}

pub fn set(self: *Self, w: Widget) void {
    std.debug.assert(self.inner == null);
    self.inner = w;
}

pub fn layout(self: *Self) Widget.Layout {
    if (self.layout_override) |layout_| return layout_;
    return if (self.inner) |w| w.layout() else .dynamic;
}

fn cell_a(self: *const Self) i32 {
    const root = tui.plane();
    return switch (self.direction) {
        .horizontal => root.cell_x(),
        .vertical => root.cell_y(),
    };
}

fn z(self: *const Self) Layer.Level {
    if (self.z_index) |level| return level;
    return if (self.plane.layer) |parent_layer|
        @fromBackingInt(@intCast(@backingInt(parent_layer.z_index) + 1))
    else
        .main;
}

pub fn region(self: *const Self) Layer.Frame {
    const ox, const oy = self.plane.global_origin_px();
    return .{ .x = ox, .y = oy, .w = self.region_w_px, .h = self.region_h_px };
}

fn viewport_px(self: *const Self) i32 {
    return switch (self.direction) {
        .horizontal => self.region_w_px,
        .vertical => self.region_h_px,
    };
}

fn content_px(self: *const Self) i32 {
    return @as(i32, @intCast(self.content_cells)) * self.cell_a();
}

pub fn max_scroll_px(self: *const Self) i32 {
    return @max(0, self.content_px() - self.viewport_px());
}

fn content_size(self: *Self) usize {
    const w = self.inner orelse return 0;
    if (w.dynamic_cast(WidgetList)) |list| return list.natural_size_a();
    return switch (w.layout()) {
        .static => |val| val,
        .dynamic => 0,
    };
}

fn origin_px(self: *const Self) struct { i32, i32 } {
    const r = self.region();
    return switch (self.direction) {
        .horizontal => .{ r.x - self.scroll_px, r.y },
        .vertical => .{ r.x, r.y - self.scroll_px },
    };
}

pub fn handle_resize(self: *Self, box_: Widget.Box) void {
    const root = tui.plane();
    const cw: i32 = root.cell_x();
    const ch: i32 = root.cell_y();
    const box = self.apply_inset(box_, cw, ch);
    self.box = box;
    self.plane.move_yx(@intCast(box.y), @intCast(box.x)) catch return;
    self.plane.resize_simple(@intCast(box.h), @intCast(box.w)) catch return;

    const size = box.resolve_frame(cw, ch);
    self.region_w_px = size.w;
    self.region_h_px = size.h;

    const viewport_cells = switch (self.direction) {
        .horizontal => box.w,
        .vertical => box.h,
    };
    self.content_cells = @max(self.content_size(), viewport_cells);

    self.layer.clip = self.region();
    self.layer.z_index = self.z();
    // only the destination is a whole cell in the terminal: rounding the
    // position too would undo the steps of an animation towards the end
    const idle = self.scroll_px == self.scroll_dest_px;
    self.scroll_px = std.math.clamp(self.scroll_px, 0, self.max_scroll_px());
    self.scroll_dest_px = self.clamp_scroll(self.scroll_dest_px);
    // not animating, it goes to where it is kept now without an animation
    if (idle) self.scroll_px = self.scroll_dest_px;
    self.layout_inner();
}

fn apply_inset(self: *const Self, box_: Widget.Box, cw: i32, ch: i32) Widget.Box {
    var box = box_;
    const size = switch (self.direction) {
        .horizontal => &box.w,
        .vertical => &box.h,
    };
    const head = @min(self.inset.head, size.*);
    const tail = @min(self.inset.tail, size.* - head);
    size.* -= head + tail;
    switch (self.direction) {
        .horizontal => box.x += head,
        .vertical => box.y += head,
    }
    if (box.frame.is_set()) {
        const cell: i32 = switch (self.direction) {
            .horizontal => cw,
            .vertical => ch,
        };
        const head_px: i32 = @as(i32, @intCast(head)) * cell;
        const total_px: i32 = @as(i32, @intCast(head + tail)) * cell;
        switch (self.direction) {
            .horizontal => {
                box.frame.x += head_px;
                box.frame.w -= total_px;
            },
            .vertical => {
                box.frame.y += head_px;
                box.frame.h -= total_px;
            },
        }
    }
    return box;
}

fn layout_inner(self: *Self) void {
    const ox, const oy = self.origin_px();
    self.layer.origin_px_x = ox;
    self.layer.origin_px_y = oy;

    const perp_cells = switch (self.direction) {
        .horizontal => self.box.h,
        .vertical => self.box.w,
    };
    const w_cells: usize, const h_cells: usize = switch (self.direction) {
        .horizontal => .{ self.content_cells, perp_cells },
        .vertical => .{ perp_cells, self.content_cells },
    };
    const w_px: i32, const h_px: i32 = switch (self.direction) {
        .horizontal => .{ self.content_px(), self.region_h_px },
        .vertical => .{ self.region_w_px, self.content_px() },
    };
    self.layer.resize(
        @intCast(w_cells),
        @intCast(h_cells),
        @intCast(@max(0, w_px)),
        @intCast(@max(0, h_px)),
    ) catch return;

    var inner_box: Widget.Box = .{ .y = 0, .x = 0, .w = w_cells, .h = h_cells };
    switch (self.direction) {
        .horizontal => inner_box.extra_y = self.box.extra_y,
        .vertical => inner_box.extra_x = self.box.extra_x,
    }
    if (self.inner) |*w| w.resize(inner_box);
}

fn clamp_scroll(self: *const Self, px: i32) i32 {
    var v = std.math.clamp(px, 0, self.max_scroll_px());
    if (!build_options.gui) {
        const cell = self.cell_a();
        v = @divFloor(v, cell) * cell;
    }
    return v;
}

/// What the speed of an animation to a position is taken from: the
/// position, the one asked for before it is kept within the content, so
/// that a scroll cut short at an end of it goes as fast as the others, or
/// a speed of its own in pixels per second, or the seconds to get there in
pub const SpeedFrom = union(enum) { destination, request, fixed: f64, duration: f64 };

pub fn scroll_to_px(self: *Self, px: i32, speed_from: SpeedFrom) void {
    const v = self.clamp_scroll(px);
    // the same destination, as at the ends of the content, keeps the running
    // animation, starting it again would slow it down near its end
    if (v == self.scroll_dest_px) return;
    const now = root_mod.get_now().toMicroseconds();
    // the running animation up to now, as it was going, before it changes
    if (self.scroll_px != self.scroll_dest_px) self.advance(now);
    const moving = self.scroll_px != self.scroll_dest_px;
    const same_direction = (v > self.scroll_px) == (self.scroll_dest_px > self.scroll_px);
    const speed = self.animation_speed;
    self.scroll_dest_px = v;
    self.update_animation_speed(switch (speed_from) {
        .destination, .fixed, .duration => v,
        .request => px,
    });
    switch (speed_from) {
        // a destination further on in the same direction does not slow it down either
        .destination, .request => if (moving and same_direction) {
            self.animation_speed = @max(self.animation_speed, speed);
        },
        // but a speed or a time of its own is always that
        .fixed => |px_per_s| self.animation_speed = px_per_s,
        .duration => |seconds| {
            const distance: f64 = @floatFromInt(@abs(v - self.scroll_px));
            self.animation_speed = distance / seconds;
        },
    }
    // from here, now
    if (!moving) {
        self.animation_pos = @floatFromInt(self.scroll_px);
        self.animation_px = self.scroll_px;
        self.animation_tick = now;
    }
    tui.need_render(@src());
}

pub fn scroll_to_px_now(self: *Self, px: i32) void {
    const v = self.clamp_scroll(px);
    self.scroll_dest_px = v;
    if (v == self.scroll_px) return;
    self.scroll_px = v;
    self.layout_inner();
    tui.need_render(@src());
}

fn animation_lag_bounds() struct { f64, f64 } {
    const min_ms: f64 = @floatFromInt(tui.config().animation_min_lag);
    const max_ms: f64 = @floatFromInt(tui.config().animation_max_lag);
    return .{ @max(min_ms * 0.001, 0.001), @max(max_ms * 0.001, 0.001) };
}

/// The speed to go from where it is to `target` in the time since the last
/// scroll, within the lag bounds
fn update_animation_speed(self: *Self, target: i32) void {
    const now = root_mod.get_now().toMicroseconds();
    const min_lag, const max_lag = animation_lag_bounds();
    const elapsed: f64 = @as(f64, @floatFromInt(now - self.animation_last_time)) / std.time.us_per_s;
    self.animation_lag = @max(@min(elapsed, max_lag), min_lag);
    self.animation_last_time = now;

    const distance: f64 = @floatFromInt(@abs(target - self.scroll_px));
    self.animation_speed = distance / self.animation_lag;
}

fn update_scroll(self: *Self) bool {
    if (self.scroll_px == self.scroll_dest_px) return false;
    self.advance(root_mod.get_now().toMicroseconds());
    return self.scroll_px != self.scroll_dest_px;
}

/// Move towards the destination as far as the speed goes from the last move
/// to `now`, whatever the frame rate, keeping the fraction of a pixel; with
/// no speed, there at once
fn advance(self: *Self, now: i64) void {
    const dest = self.scroll_dest_px;
    // moved by something else, as a resize keeping it within the content
    if (self.scroll_px != self.animation_px) self.animation_pos = @floatFromInt(self.scroll_px);
    const elapsed: f64 = @as(f64, @floatFromInt(@max(0, now - self.animation_tick))) / std.time.us_per_s;
    self.animation_tick = now;
    const distance = self.animation_speed * elapsed;
    const target: f64 = @floatFromInt(dest);
    self.animation_pos = if (self.animation_speed <= 0)
        target
    else if (self.animation_pos < target)
        @min(target, self.animation_pos + distance)
    else
        @max(target, self.animation_pos - distance);
    self.scroll_px = if (self.animation_pos == target) dest else @intFromFloat(@floor(self.animation_pos));
    self.animation_px = self.scroll_px;
    self.layout_inner();
}

pub fn clipped_head(self: *const Self) bool {
    return self.scroll_px > 0;
}

pub fn clipped_tail(self: *const Self) bool {
    return self.scroll_px < self.max_scroll_px();
}

fn submit_fade(self: *Self, z_index: Layer.Level) void {
    const color = self.fade_color orelse return;
    self.fade.submit(self.allocator, self.region(), self.direction, .{
        .head = self.clipped_head(),
        .tail = self.clipped_tail(),
    }, self.fade_cells, color, z_index);
}

pub fn scroll_by_px(self: *Self, delta: i32) void {
    self.user_scrolled = true;
    self.scroll_to_px(self.scroll_px + delta, .destination);
}

pub fn is_drag_scrolling(self: *const Self) bool {
    return self.drag_anchor_px != null;
}

pub fn drag_scroll(self: *Self, coord: MouseEvent.Coord) void {
    const pos: i32 = switch (self.direction) {
        .horizontal => coord.x,
        .vertical => coord.y,
    };
    tui.rdr().request_mouse_cursor(switch (self.direction) {
        .horizontal => .@"ew-resize",
        .vertical => .@"ns-resize",
    }, true);
    const anchor = self.drag_anchor_px orelse {
        self.drag_anchor_px = pos;
        self.drag_origin_px = self.scroll_px;
        self.scroll_dest_px = self.scroll_px;
        return;
    };
    self.user_scrolled = true;
    self.scroll_to_px_now(self.drag_origin_px - (pos - anchor));
}

pub fn follow(self: *Self, token: u64, w: Widget) void {
    if (token != self.follow_token) {
        self.follow_token = token;
        self.user_scrolled = false;
    } else if (self.user_scrolled) return;
    self.scroll_into_view(w);
}

pub fn scroll_cells(self: *const Self) i32 {
    return @divFloor(self.scroll_px, self.cell_a());
}

/// Scroll so that `w` shows in full, with follow_margin cells before and
/// after it, which are not needed at the ends of the content; without them
/// when they do not fit, from its start when it does not fit either
pub fn scroll_into_view(self: *Self, w: Widget) void {
    const cell = self.cell_a();
    const start_cells: i32, const len_cells: i32 = switch (self.direction) {
        .horizontal => .{ w.plane.abs_x(), w.plane.dim_x() },
        .vertical => .{ w.plane.abs_y(), w.plane.dim_y() },
    };
    const start = start_cells * cell;
    const end = start + len_cells * cell;
    const view = self.viewport_px();
    const from = self.scroll_dest_px;
    const before: i32 = @intCast(self.follow_margin.head);
    const after: i32 = @intCast(self.follow_margin.tail);
    const speed = self.follow_speed;
    const margin_start = @max(0, start - before * cell);
    const margin_end = @min(self.content_px(), end + after * cell);
    if (margin_end - margin_start <= view) {
        if (margin_start < from) return self.scroll_to_px(margin_start, speed);
        if (margin_end > from + view) return self.scroll_to_px(margin_end - view, speed);
        return;
    }
    if (end - start >= view) return self.scroll_to_px(start, speed);
    if (start < from) return self.scroll_to_px(start, speed);
    if (end > from + view) return self.scroll_to_px(end - view, speed);
}

fn update_view(self: *Self) void {
    const cell = self.cell_a();
    const start: usize = @intCast(self.scroll_cells());
    const len: usize = @intCast(@divFloor(self.viewport_px() + cell - 1, cell) + 1);
    const visible: u16 = @intCast(@min(len, self.content_cells -| start));
    const first: u16 = @intCast(@min(start, self.content_cells));
    self.layer.view = switch (self.direction) {
        .horizontal => .{ .x = first, .w = visible, .h = self.layer.screen.height },
        .vertical => .{ .y = first, .w = self.layer.screen.width, .h = visible },
    };
}

pub fn render(self: *Self, theme: *const Widget.Theme) bool {
    if (self.drag_anchor_px != null) {
        const source, const button = tui.get_drag_source();
        if (source == null or button != .middle) {
            self.drag_anchor_px = null;
            tui.reset_hover(@src());
            tui.refresh_hover(@src());
        }
    }

    const animating = self.update_scroll();
    // the content moved under the mouse, which does not move, since the last
    // frame, here or as an animation changed course: what it is over changed
    if (self.scroll_px != self.drawn_px) tui.refresh_hover(@src());
    self.drawn_px = self.scroll_px;

    const ox, const oy = self.origin_px();
    if (ox != self.layer.origin_px_x or oy != self.layer.origin_px_y) self.layout_inner();
    self.layer.clip = self.region();
    const z_index = self.z();
    self.layer.z_index = z_index;
    self.update_view();

    var more = animating;
    if (self.inner) |*w| if (w.render(theme)) {
        more = true;
    };

    const root = tui.plane();
    const cw: i32 = root.cell_x();
    const ch: i32 = root.cell_y();
    _ = tui.submit_layer(.{
        .src = self.layer,
        .dst = root.window,
        .x = @divFloor(ox, cw),
        .y = @divFloor(oy, ch),
        .xoffset = @intCast(@mod(ox, cw)),
        .yoffset = @intCast(@mod(oy, ch)),
        .z_index = z_index,
        .blend = .replace,
        .clip = self.layer.clip,
    });
    self.submit_fade(z_index);
    return more;
}

pub fn receive(self: *Self, from: tp.pid_ref, m: tp.message) error{Exit}!bool {
    if (self.inner) |*w| return w.send(from, m);
    return false;
}

pub fn update(self: *Self) void {
    if (self.inner) |*w| w.update();
}

pub fn get(self: *const Self, name_: []const u8) ?Widget {
    if (self.inner) |w| return w.get(name_);
    return null;
}

pub fn walk(self: *Self, ctx: *anyopaque, f: Widget.WalkFn) bool {
    if (f(ctx, Widget.to(self), .begin)) return true;
    if (self.inner) |*w| if (w.walk(ctx, f)) return true;
    return f(ctx, Widget.to(self), .end);
}

pub fn focus(self: *Self) void {
    if (self.inner) |*w| w.focus();
}

pub fn unfocus(self: *Self) void {
    if (self.inner) |*w| w.unfocus();
}

pub fn hover(self: *Self) bool {
    return if (self.inner) |*w| w.hover() else false;
}
