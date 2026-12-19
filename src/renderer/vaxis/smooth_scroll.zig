//! Smooth scroll regions of kitty's smooth scrolling protocol (OSC 2254)
//!
//! A widget that scrolls by pixels requests a region for its rectangle of the
//! screen every frame, with the absolute position of its content in pixels and
//! the content row it drew into the first row of the rectangle. The terminal
//! decides which row that is (see `top`), so widgets ask for it before drawing.
//!
//! Everything in a region moves with it, so layers drawn after the widget must
//! not cover any part of it. Layers that cover a strip along an edge of the
//! rectangle hide the cells under them anyway and the region leaves them out.
//! With any other overlap, the region is removed and the rectangle is drawn
//! unshifted.
//!
//! When the terminal moves the cells of a region, the copy of the last frame
//! that vaxis compares the next frame with is moved the same way, so only the
//! rows that moved into the region are drawn again.
//!
//! The row shown partially at the edge of a region is drawn by the terminal
//! from a row it kept when it moved out of the rectangle, so it must have been
//! drawn correctly before. A region is therefore defined at a whole row, which
//! is reported to the widget (see `snap`), which then continues from there.
//! When anything in a region changes while it shows part of a row, that row
//! can be stale until the region shows a whole row again: once it stops
//! moving, the widget is asked to move to one (see `settle`).
const std = @import("std");
const vaxis = @import("vaxis");
const Layer = @import("Layer.zig");

const Self = @This();

const max_regions = 8;

pub const Rect = struct {
    x: u16,
    y: u16,
    w: u16,
    h: u16,
};

pub const Request = struct {
    /// identifies the widget across frames
    key: usize,
    /// the layer the widget draws into, null for the root screen
    layer: ?*const Layer,
    /// in cells of the root screen
    rect: Rect,
    /// absolute position of the content in pixels, row n starts at n * cell_h
    pos: i64,
    /// the content row drawn into the first row of the rectangle, from `top`
    top: usize,
};

const Region = struct {
    defined: bool = false,
    /// the region was requested in the current frame
    requested: bool = false,
    key: usize = 0,
    rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    cell_h: u16 = 0,
    /// rows of the requested rectangle above the region, covered by a layer
    skip: i64 = 0,
    /// the position and first row the terminal keeps track of
    pos: i64 = 0,
    top: i64 = 0,
    /// the rows shown partially at the edges can be stale
    stale: bool = false,
};

const Shown = struct {
    key: usize,
    /// where content row 0 is drawn, in pixels relative to the top of the rectangle
    origin: i64,
    /// the position shown minus the position requested, in pixels
    snap: i64 = 0,
    /// the region stopped moving while it shows a part of a row that can be stale
    settle: bool = false,
};

/// maximum number of regions, zero while the terminal does not support them
max: u16 = 0,
/// the terminal supports scrolling to absolute positions, which is required
absolute: bool = false,
regions: [max_regions]Region = @splat(.{}),
requests: [max_regions]Request = undefined,
requests_len: usize = 0,
shown: [max_regions]Shown = undefined,
shown_len: usize = 0,

pub const queries = "\x1b]2254;a=q\x1b\\" ++ "\x1b]2254;a=q:e=s:P=0\x1b\\";
const remove_all = "\x1b]2254;a=r\x1b\\";

/// the first content row the terminal will show in the region of `key` at `pos`
pub fn top(self: *const Self, key: usize, pos: i64, cell_h: u16) usize {
    const h: i64 = @max(1, cell_h);
    for (&self.regions) |*r| {
        if (!r.defined or r.key != key or r.cell_h != cell_h) continue;
        return @intCast(@max(0, scroll_top(r.pos, r.top, pos + r.skip * h, h) - r.skip));
    }
    return @intCast(@divFloor(@max(0, pos), h));
}

/// request a region for the current frame
pub fn request(self: *Self, req: Request) void {
    if (self.requests_len >= @min(self.max, max_regions)) return;
    self.requests[self.requests_len] = req;
    self.requests_len += 1;
}

/// where content row 0 of the region of `key` was drawn in the last frame, in
/// pixels relative to the top of its rectangle, null if `key` has no region
pub fn origin(self: *const Self, key: usize) ?i64 {
    for (self.shown[0..self.shown_len]) |s| if (s.key == key) return s.origin;
    return null;
}

/// The position shown in the last frame minus the position requested for the
/// region of `key`, in pixels: non-zero when it was shown at a whole row
/// instead, the widget should move its content by as much to continue from there
pub fn snap(self: *const Self, key: usize) i64 {
    for (self.shown[0..self.shown_len]) |s| if (s.key == key) return s.snap;
    return 0;
}

/// The region of `key` stopped moving in the last frame while it shows a part
/// of a row at an edge that can be stale: the widget should move to a whole row
pub fn settle(self: *const Self, key: usize) bool {
    for (self.shown[0..self.shown_len]) |s| if (s.key == key) return s.settle;
    return false;
}

/// the terminal removed all regions, on resize
pub fn forget(self: *Self) void {
    for (&self.regions) |*r| r.defined = false;
    self.shown_len = 0;
}

/// remove all regions before exiting
pub fn remove_all_regions(self: *Self, writer: *std.Io.Writer) void {
    if (self.max == 0) return;
    writer.writeAll(remove_all) catch {};
    self.forget();
}

/// The first row of a region after scrolling it to the absolute position `p`,
/// from the position `q` and first row `s`, as specified by the protocol
fn scroll_top(q: i64, s: i64, p: i64, h: i64) i64 {
    const ceil = std.math.divCeil(i64, p, h) catch unreachable;
    const floor = @divFloor(p, h);
    if (p > q) return ceil;
    if (p < q) return floor;
    return if (s >= ceil) ceil else floor;
}

/// Emit the commands for the requests of this frame and move the cells of
/// `last` like the terminal moves them. `screen` is the frame to be drawn.
/// Returns true if anything was written.
pub fn apply(
    self: *Self,
    writer: *std.Io.Writer,
    screen: *const vaxis.Screen,
    last: *vaxis.AllocatingScreen,
    targets: []const Layer.Target,
    order: []const u32,
    cell_h: u16,
) std.Io.Writer.Error!bool {
    defer self.requests_len = 0;
    var wrote = false;
    for (&self.regions) |*r| r.requested = false;
    self.shown_len = 0;
    const h: i64 = @max(1, cell_h);

    // the requests for the visible parts of their rectangles, null where no
    // region can be used
    const requests = self.requests[0..self.requests_len];
    var visible_reqs: [max_regions]?Request = undefined;
    var skips: [max_regions]i64 = undefined;
    for (requests, 0..) |full_req, i| {
        const in_screen = full_req.rect.w > 0 and full_req.rect.h > 0 and
            @as(u32, full_req.rect.x) + full_req.rect.w <= last.width and
            @as(u32, full_req.rect.y) + full_req.rect.h <= last.height;
        skips[i] = 0;
        const visible = (if (self.absolute and cell_h > 1 and in_screen) visible_rect(full_req, targets, order) else null) orelse {
            visible_reqs[i] = null;
            continue;
        };
        skips[i] = visible.y - full_req.rect.y;
        visible_reqs[i] = .{
            .key = full_req.key,
            .layer = full_req.layer,
            .rect = visible,
            .pos = full_req.pos + skips[i] * h,
            .top = full_req.top + @as(usize, @intCast(skips[i])),
        };
    }

    // remove the regions that are not requested or change their rectangles
    // before defining any, as the terminal rejects regions that overlap others
    for (&self.regions) |*r| if (r.defined) {
        const keep = for (visible_reqs[0..requests.len]) |maybe_req| {
            const req = maybe_req orelse continue;
            if (req.key == r.key) break std.meta.eql(req.rect, r.rect) and r.cell_h == cell_h;
        } else false;
        if (!keep) {
            try self.remove(writer, r);
            wrote = true;
        }
    };

    for (requests, visible_reqs[0..requests.len], skips[0..requests.len]) |full_req, maybe_req, skip| {
        const unshifted = -@as(i64, @intCast(full_req.top)) * h;
        const req = maybe_req orelse {
            self.show(full_req.key, unshifted, 0, false);
            continue;
        };
        const r = self.find(req.key) orelse self.free_slot() orelse {
            self.show(full_req.key, unshifted, 0, false);
            continue;
        };
        r.requested = true;
        r.key = req.key;
        const req_top: i64 = @intCast(req.top);

        // the position at the top of the row drawn first, which shows no part
        // of a row at the edges
        const whole = req_top * h;
        if (r.defined and scroll_top(r.pos, r.top, req.pos, h) == req_top) {
            shift_rows(last, r.rect, req_top - r.top);
            // nothing partial is shown at a whole row, and the partial rows
            // shown after moving from one were drawn in the rectangle
            if (req.pos == whole)
                r.stale = false
            else if (changed(screen, last, r.rect))
                r.stale = true;
            const moved = req.pos != r.pos;
            if (moved) {
                try writer.print("\x1b]2254;a=s:i={d}:P={d}\x1b\\", .{ id(self, r), req.pos });
                wrote = true;
            }
            r.pos = req.pos;
            r.top = req_top;
            self.show(req.key, -full_req.pos, 0, r.stale and !moved);
            continue;
        }

        // a new region, at the whole row the widget drew first, as the rows kept
        // by the terminal for the edges would be from the last frame
        const rect = req.rect;
        try writer.print("\x1b]2254;a=d:i={d}:x={d}:y={d}:w={d}:h={d}:P={d}\x1b\\", .{
            id(self, r), rect.x + 1, rect.y + 1, rect.w, rect.h, whole,
        });
        wrote = true;
        r.* = .{
            .defined = true,
            .requested = true,
            .key = req.key,
            .rect = rect,
            .cell_h = cell_h,
            .skip = skip,
            .pos = whole,
            .top = req_top,
        };
        self.show(req.key, -full_req.pos - (whole - req.pos), whole - req.pos, false);
    }
    return wrote;
}

fn find(self: *Self, key: usize) ?*Region {
    for (&self.regions) |*r| if (r.defined and r.key == key) return r;
    return null;
}

fn free_slot(self: *Self) ?*Region {
    for (self.regions[0..@min(self.max, max_regions)]) |*r| if (!r.defined and !r.requested) return r;
    return null;
}

fn id(self: *const Self, r: *const Region) usize {
    const index = (@intFromPtr(r) - @intFromPtr(&self.regions[0])) / @sizeOf(Region);
    return index + 1;
}

fn remove(self: *const Self, writer: *std.Io.Writer, r: *Region) std.Io.Writer.Error!void {
    r.defined = false;
    try writer.print("\x1b]2254;a=r:i={d}\x1b\\", .{id(self, r)});
}

fn show(self: *Self, key: usize, origin_px: i64, snap_px: i64, settle_: bool) void {
    if (self.shown_len >= self.shown.len) return;
    self.shown[self.shown_len] = .{ .key = key, .origin = origin_px, .snap = snap_px, .settle = settle_ };
    self.shown_len += 1;
}

/// The part of the rectangle of the request that is not covered by layers
/// drawn after the layer of the request. Layers covering a strip along an edge
/// of the rectangle make it smaller, null if any other layer covers part of it.
fn visible_rect(req: Request, targets: []const Layer.Target, order: []const u32) ?Rect {
    var x0: i32 = req.rect.x;
    var y0: i32 = req.rect.y;
    var x1: i32 = x0 + req.rect.w;
    var y1: i32 = y0 + req.rect.h;
    var after = req.layer == null;
    for (order) |idx| {
        const t = &targets[idx];
        if (!after) {
            if (req.layer) |layer| if (t.src == layer) {
                after = true;
            };
            continue;
        }
        if (t.alpha == 0) continue;
        const b = bounds(t) orelse continue;
        if (b[2] <= x0 or x1 <= b[0] or b[3] <= y0 or y1 <= b[1]) continue;
        const full_height = b[1] <= y0 and b[3] >= y1;
        const full_width = b[0] <= x0 and b[2] >= x1;
        if (full_height and b[0] <= x0) {
            x0 = b[2];
        } else if (full_height and b[2] >= x1) {
            x1 = b[0];
        } else if (full_width and b[1] <= y0) {
            y0 = b[3];
        } else if (full_width and b[3] >= y1) {
            y1 = b[1];
        } else return null;
        if (x1 <= x0 or y1 <= y0) return null;
    }
    // the layer of the request was not drawn
    if (!after) return null;
    return .{ .x = @intCast(x0), .y = @intCast(y0), .w = @intCast(x1 - x0), .h = @intCast(y1 - y0) };
}

/// the cells of the root screen a target is drawn to: x0, y0, x1, y1
fn bounds(t: *const Layer.Target) ?[4]i32 {
    var x0: i32 = t.x;
    var y0: i32 = t.y;
    var x1: i32 = t.x + @as(i32, t.src.screen.width);
    var y1: i32 = t.y + @as(i32, t.src.screen.height);
    if (t.clip) |c| {
        const cell = Layer.cell_size_px(t.dst.screen) orelse Layer.CellSize{ .w = 1, .h = 1 };
        const cw: i32 = @max(1, cell.w);
        const ch: i32 = @max(1, cell.h);
        x0 = @max(x0, @divFloor(c.x, cw));
        y0 = @max(y0, @divFloor(c.y, ch));
        x1 = @min(x1, @divFloor(c.x + c.w, cw));
        y1 = @min(y1, @divFloor(c.y + c.h, ch));
    }
    if (x1 <= x0 or y1 <= y0) return null;
    return .{ x0, y0, x1, y1 };
}

/// Whether the frame to be drawn differs from the last frame in `rect`, after
/// its rows were moved, not counting the rows that moved in, which are marked
fn changed(screen: *const vaxis.Screen, last: *const vaxis.AllocatingScreen, rect: Rect) bool {
    const w: usize = last.width;
    for (rect.y..@as(usize, rect.y) + rect.h) |y| for (rect.x..@as(usize, rect.x) + rect.w) |x| {
        const old = last.buf[y * w + x];
        if (!old.skipped and !old.eql(screen.buf[y * w + x])) return true;
    };
    return false;
}

/// Move the rows of `rect` in `last` up by `n` rows (down when negative), as
/// the terminal moves the cells of a region, and mark the rows that moved into
/// it and the columns at its edges for drawing.
fn shift_rows(last: *vaxis.AllocatingScreen, rect: Rect, n: i64) void {
    if (n == 0) return;
    const w: usize = last.width;
    const rows: usize = rect.h;
    const k: usize = @intCast(@min(@abs(n), rows));
    const x0: usize = rect.x;
    const x1: usize = x0 + rect.w;
    const y0: usize = rect.y;
    // swapping each row with the row k further rotates the rows by k
    const Cell = vaxis.AllocatingScreen.InternalCell;
    if (k < rows) {
        if (n > 0) {
            for (0..rows - k) |r| for (x0..x1) |x|
                std.mem.swap(Cell, &last.buf[(y0 + r) * w + x], &last.buf[(y0 + r + k) * w + x]);
        } else {
            var r: usize = rows - 1;
            while (r >= k) : (r -= 1) for (x0..x1) |x|
                std.mem.swap(Cell, &last.buf[(y0 + r) * w + x], &last.buf[(y0 + r - k) * w + x]);
        }
    }
    const first_new: usize = if (n > 0) rows - k else 0;
    for (first_new..first_new + k) |r| {
        for (last.buf[(y0 + r) * w + x0 ..][0..rect.w]) |*cell| cell.skipped = true;
    }
    // characters crossing the edges of the rectangle are removed by the terminal
    for (y0..y0 + rows) |y| {
        if (x0 > 0) last.buf[y * w + x0 - 1].skipped = true;
        last.buf[y * w + x0].skipped = true;
        last.buf[y * w + x1 - 1].skipped = true;
        if (x1 < w) last.buf[y * w + x1].skipped = true;
    }
}

test "scroll_top follows the protocol" {
    // forward to a fractional position shows the next row in the rectangle
    try std.testing.expectEqual(@as(i64, 1), scroll_top(0, 0, 7, 20));
    // backward shows the row the position is in
    try std.testing.expectEqual(@as(i64, 0), scroll_top(20, 1, 13, 20));
    // a single pixel back after a pixel forward moves the cells back
    try std.testing.expectEqual(@as(i64, 0), scroll_top(1, 1, 0, 20));
    // unchanged position keeps the row
    try std.testing.expectEqual(@as(i64, 1), scroll_top(7, 1, 7, 20));
    try std.testing.expectEqual(@as(i64, 0), scroll_top(7, 0, 7, 20));
}

test "apply defines, scrolls and removes regions" {
    const allocator = std.testing.allocator;
    var last = try vaxis.AllocatingScreen.init(allocator, 10, 10);
    defer last.deinit(allocator);
    var screen = try vaxis.Screen.init(allocator, .{ .rows = 10, .cols = 10, .x_pixel = 0, .y_pixel = 0 });
    defer screen.deinit(allocator);
    var out: std.Io.Writer.Allocating = .init(allocator);
    defer out.deinit();
    var self: Self = .{ .max = 4, .absolute = true };
    const rect: Rect = .{ .x = 0, .y = 2, .w = 10, .h = 5 };
    const cell_h = 20;

    // a new region shows the row the position is in, at a whole row
    try std.testing.expectEqual(@as(usize, 0), self.top(1, 7, cell_h));
    self.request(.{ .key = 1, .layer = null, .rect = rect, .pos = 7, .top = 0 });
    try std.testing.expect(try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h));
    try std.testing.expectEqualStrings("\x1b]2254;a=d:i=1:x=1:y=3:w=10:h=5:P=0\x1b\\", out.written());
    try std.testing.expectEqual(@as(?i64, 0), self.origin(1));
    try std.testing.expectEqual(@as(i64, -7), self.snap(1));

    // scrolling forward moves the next rows in
    out.clearRetainingCapacity();
    const top_row = self.top(1, 47, cell_h);
    try std.testing.expectEqual(@as(usize, 3), top_row);
    self.request(.{ .key = 1, .layer = null, .rect = rect, .pos = 47, .top = top_row });
    try std.testing.expect(try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h));
    try std.testing.expectEqualStrings("\x1b]2254;a=s:i=1:P=47\x1b\\", out.written());
    try std.testing.expectEqual(@as(?i64, -47), self.origin(1));
    try std.testing.expectEqual(@as(i64, 0), self.snap(1));
    // the cells moved up by three rows, the bottom three rows are drawn again
    try std.testing.expect(!last.buf[3 * 10 + 5].skipped);
    try std.testing.expect(last.buf[4 * 10 + 5].skipped);

    // an unchanged position writes nothing
    out.clearRetainingCapacity();
    self.request(.{ .key = 1, .layer = null, .rect = rect, .pos = 47, .top = self.top(1, 47, cell_h) });
    try std.testing.expect(!try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h));

    // a region that is no longer requested is removed
    out.clearRetainingCapacity();
    try std.testing.expect(try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h));
    try std.testing.expectEqualStrings("\x1b]2254;a=r:i=1\x1b\\", out.written());
    try std.testing.expectEqual(@as(?i64, null), self.origin(1));
}

test "apply asks to settle a region that changed while showing part of a row once it stops" {
    const allocator = std.testing.allocator;
    var last = try vaxis.AllocatingScreen.init(allocator, 10, 10);
    defer last.deinit(allocator);
    var screen = try vaxis.Screen.init(allocator, .{ .rows = 10, .cols = 10, .x_pixel = 0, .y_pixel = 0 });
    defer screen.deinit(allocator);
    var out: std.Io.Writer.Allocating = .init(allocator);
    defer out.deinit();
    var self: Self = .{ .max = 4, .absolute = true };
    const rect: Rect = .{ .x = 0, .y = 2, .w = 10, .h = 5 };
    const cell_h = 20;

    self.request(.{ .key = 1, .layer = null, .rect = rect, .pos = 40, .top = 2 });
    _ = try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h);
    self.request(.{ .key = 1, .layer = null, .rect = rect, .pos = 45, .top = self.top(1, 45, cell_h) });
    _ = try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h);
    try std.testing.expect(!self.settle(1));

    // a row that stayed in the rectangle changed while it moves: it keeps moving
    out.clearRetainingCapacity();
    screen.writeCell(5, 3, .{ .char = .{ .grapheme = "x", .width = 1 } });
    self.request(.{ .key = 1, .layer = null, .rect = rect, .pos = 50, .top = self.top(1, 50, cell_h) });
    _ = try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h);
    try std.testing.expectEqualStrings("\x1b]2254;a=s:i=1:P=50\x1b\\", out.written());
    try std.testing.expectEqual(@as(i64, 0), self.snap(1));
    try std.testing.expect(!self.settle(1));

    // once it stops, it is asked to settle
    self.request(.{ .key = 1, .layer = null, .rect = rect, .pos = 50, .top = self.top(1, 50, cell_h) });
    _ = try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h);
    try std.testing.expect(self.settle(1));

    // until it shows a whole row
    self.request(.{ .key = 1, .layer = null, .rect = rect, .pos = 60, .top = self.top(1, 60, cell_h) });
    _ = try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h);
    self.request(.{ .key = 1, .layer = null, .rect = rect, .pos = 60, .top = self.top(1, 60, cell_h) });
    _ = try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h);
    try std.testing.expect(!self.settle(1));
}

test "apply removes regions before defining the ones replacing them" {
    const allocator = std.testing.allocator;
    var last = try vaxis.AllocatingScreen.init(allocator, 20, 10);
    defer last.deinit(allocator);
    var screen = try vaxis.Screen.init(allocator, .{ .rows = 10, .cols = 20, .x_pixel = 0, .y_pixel = 0 });
    defer screen.deinit(allocator);
    var out: std.Io.Writer.Allocating = .init(allocator);
    defer out.deinit();
    var self: Self = .{ .max = 4, .absolute = true };
    const cell_h = 20;

    // two splits side by side
    self.request(.{ .key = 1, .layer = null, .rect = .{ .x = 0, .y = 0, .w = 10, .h = 5 }, .pos = 0, .top = 0 });
    self.request(.{ .key = 2, .layer = null, .rect = .{ .x = 10, .y = 0, .w = 10, .h = 5 }, .pos = 0, .top = 0 });
    _ = try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h);

    // the left split closes and the right one takes its space
    out.clearRetainingCapacity();
    self.request(.{ .key = 2, .layer = null, .rect = .{ .x = 0, .y = 0, .w = 20, .h = 5 }, .pos = 0, .top = 0 });
    _ = try self.apply(&out.writer, &screen, &last, &.{}, &.{}, cell_h);
    try std.testing.expectEqualStrings("\x1b]2254;a=r:i=1\x1b\\\x1b]2254;a=r:i=2\x1b\\" ++
        "\x1b]2254;a=d:i=1:x=1:y=1:w=20:h=5:P=0\x1b\\", out.written());
}
