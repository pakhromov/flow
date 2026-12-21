//! Which part of the buffer each screen row of an editor shows. Rendering,
//! mouse input, the gutter and popups all go through it, so that a buffer line
//! can take more than one screen row.
//!
//! Columns are display columns of a buffer line, as in `Cursor.col`. A row
//! shows the columns from `begin_col` up to `end_col` of its line, starting at
//! screen column `x`.

const std = @import("std");
const Buffer = @import("Buffer");
const Cursor = Buffer.Cursor;
const wrap = Buffer.wrap;
const WrapMap = @import("WrapMap.zig");

const Self = @This();

pub const Row = struct {
    line: usize,
    begin_col: usize,
    /// the columns from here on are on the next row of the line, or past
    /// the right edge of the view on its last row
    end_col: usize = no_end,
    /// where `begin_col` is drawn, after the indent of a continued line
    x: usize = 0,
    /// the byte of the line `begin_col` is at with wrapping, 0 without it,
    /// where drawing a long line can start
    begin_byte: usize = 0,
    first: bool = true,
    last: bool = true,

    pub const no_end = std.math.maxInt(usize);
};

pub const Pos = struct { y: usize, x: usize };

pub const Span = struct { y: usize, x_begin: usize, x_end: usize };

/// what the rows were made for: when it changes they are made again
pub const Key = struct {
    root: usize = 0,
    lines: usize = 0,
    /// the row of the whole text at the top: the buffer line without wrapping
    top: usize = 0,
    left_col: usize = 0,
    rows: usize = 0,
    cols: usize = 0,
    /// 0 without wrapping
    wrap_generation: usize = 0,
};

/// the rows shown, in buffer order, at most one per screen row; rows past the
/// end of the buffer have none
rows: std.ArrayList(Row) = .empty,
/// screen columns of the text
cols: usize = 0,
key: ?Key = null,
/// counts the times the rows were made, things that remember where the text
/// was compare it
generation: usize = 0,

/// One row per buffer line from `key.top`, scrolled sideways to `key.left_col`
pub fn make_unwrapped(self: *Self, allocator: std.mem.Allocator, key: Key) error{OutOfMemory}!void {
    self.rows.clearRetainingCapacity();
    self.cols = key.cols;
    const end = @min(key.lines, key.top +| key.rows);
    if (end > key.top) try self.rows.ensureTotalCapacity(allocator, end - key.top);
    for (key.top..@max(key.top, end)) |line|
        self.rows.appendAssumeCapacity(.{ .line = line, .begin_col = key.left_col });
    self.key = key;
    self.generation +%= 1;
}

/// The rows of the lines wrapped by `map`, from row `key.top` of the whole text
pub fn make_wrapped(self: *Self, allocator: std.mem.Allocator, key: Key, root: Buffer.Root, map: *WrapMap, opts: wrap.Options, metrics: Buffer.Metrics) error{OutOfMemory}!void {
    self.rows.clearRetainingCapacity();
    self.cols = key.cols;
    self.key = null;
    const at = map.line_of_row(key.top);
    var line = at.line;
    var skip = at.row;
    while (self.rows.items.len < key.rows and line < key.lines) : (line += 1) {
        const items = try map.line_rows(allocator, root, line, opts, metrics);
        for (items[@min(skip, items.len - 1)..], @min(skip, items.len - 1)..) |r, i| {
            if (self.rows.items.len >= key.rows) break;
            try self.rows.append(allocator, .{
                .line = line,
                .begin_col = r.begin_col,
                .end_col = if (i + 1 < items.len) items[i + 1].begin_col else Row.no_end,
                .x = r.x,
                .begin_byte = r.begin_byte,
                .first = i == 0,
                .last = i + 1 == items.len,
            });
        }
        skip = 0;
    }
    self.key = key;
    self.generation +%= 1;
}

/// the buffer line after the last one shown
pub fn end_line(self: *const Self) usize {
    const items = self.rows.items;
    if (items.len > 0) return items[items.len - 1].line + 1;
    return if (self.key) |key| key.top else 0;
}

/// the screen rows of buffer line `line`, those shown
pub fn line_rows(self: *const Self, line: usize) ?struct { first: usize, end: usize } {
    const items = self.rows.items;
    const first = std.sort.lowerBound(Row, items, line, order_line);
    if (first >= items.len or items[first].line != line) return null;
    var end = first + 1;
    while (end < items.len and items[end].line == line) end += 1;
    return .{ .first = first, .end = end };
}

/// orders rows by line, for finding the first row of a line or of a line
/// after it with std.sort.lowerBound
pub fn order_line(line: usize, r: Row) std.math.Order {
    return std.math.order(line, r.line);
}

/// Where `line` `col` is on the screen, null where it is not shown, as
/// left of the view. The column can be right of the view, callers check.
/// A column where a row begins is shown at the beginning of that row.
pub fn to_screen(self: *const Self, line: usize, col: usize) ?Pos {
    const range = self.line_rows(line) orelse return null;
    for (self.rows.items[range.first..range.end], range.first..) |r, y| {
        if (col < r.begin_col) return null;
        if (col < r.end_col or r.last) return .{ .y = y, .x = r.x + (col - r.begin_col) };
    }
    return null;
}

/// The buffer position shown at screen row `y`, column `x`: past the end of
/// the text of the last row of a line it is past the end of the line, which
/// callers clamp; past the end of another row in its last column, which
/// callers move to the beginning of its grapheme; left of the text of a
/// continued row it is where the row begins
pub fn to_buffer(self: *const Self, y: usize, x: usize) ?Cursor {
    if (y >= self.rows.items.len) return null;
    const r = self.rows.items[y];
    const col = r.begin_col + (x -| r.x);
    return .{ .row = r.line, .col = if (r.last) col else @min(col, r.end_col - 1) };
}

/// The parts of the screen rows that show the buffer positions from `begin`
/// up to `end`, cut at the edges of the view
pub const SpanIterator = struct {
    layout: *const Self,
    begin: Cursor,
    end: Cursor,
    /// the next row looked at, from the first row of the line of `begin`
    y: ?usize = null,

    pub fn next(self: *SpanIterator) ?Span {
        const items = self.layout.rows.items;
        var y = self.y orelse std.sort.lowerBound(Row, items, self.begin.row, order_line);
        defer self.y = y;
        while (y < items.len) {
            const r = items[y];
            if (r.line > self.end.row) return null;
            const this_y = y;
            y += 1;
            const lo = if (r.line == self.begin.row) @max(self.begin.col, r.begin_col) else r.begin_col;
            const hi_col = if (r.line == self.end.row) self.end.col else Row.no_end;
            const hi = if (r.last) hi_col else @min(hi_col, r.end_col);
            if (hi <= lo) continue;
            const x_begin = r.x + (lo - r.begin_col);
            if (x_begin >= self.layout.cols) continue;
            const x_end = if (hi == Row.no_end) self.layout.cols else @min(self.layout.cols, r.x +| (hi - r.begin_col));
            return .{ .y = this_y, .x_begin = x_begin, .x_end = x_end };
        }
        return null;
    }
};
