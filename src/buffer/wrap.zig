//! Soft wrapping: where the screen rows of a buffer line begin when it is
//! wider than the view. The text is not changed, a row is only a range of
//! the display columns of its line (as in `Cursor.col`).
//!
//! Rules:
//! - A row holds at most `width - 1` columns of text: the last column is kept
//!   for the cursor after a full row and for the end of line mark.
//! - Rows break after whitespace. A word wider than the row is split where it
//!   reaches the edge. A grapheme is never split, a wide one that does not fit
//!   goes to the next row, one wider than the whole row is drawn cut off.
//! - Whitespace that does not fit stays at the end of its row, in the kept
//!   column, and the next row starts after it. So the cursor after any text
//!   of a row is always on the screen.
//! - Tabs keep their tab stops in the line, as without wrapping.
//! - Continued rows can start indented, see `Indent`.

const std = @import("std");
const Buffer = @import("Buffer.zig");

pub const Indent = enum {
    /// continued rows start at the left edge
    none,
    /// under the first character after the leading whitespace of the line
    same,
    /// as `same`, `Options.extra_indent` columns further
    extra,
};

pub const Options = struct {
    /// the screen columns of the text
    width: usize,
    indent: Indent = .same,
    extra_indent: usize = 4,
};

/// A screen row of a line
pub const Row = struct {
    /// the display column of the line the row starts at
    begin_col: usize,
    /// the byte offset in the line the row starts at
    begin_byte: usize,
    /// the screen column `begin_col` is drawn at
    x: usize,
};

/// Feed the graphemes of a line, in order, with `feed`. The rows after the
/// first one come out of it as they begin. Starts with `.avail` the columns of
/// the first row, `@max(1, opts.width -| 1)`.
pub const Wrapper = struct {
    opts: Options,
    /// the columns for text on the current row
    avail: usize,
    row_begin_col: usize = 0,
    col: usize = 0,
    byte: usize = 0,
    /// the last place a row can begin at, after whitespace
    break_col: usize = 0,
    break_byte: usize = 0,
    leading: bool = true,
    leading_cols: usize = 0,
    /// where continued rows start
    indent: usize = 0,

    /// the rows that begin at or before a grapheme, at most two: one where
    /// the row breaks and one where the rest of a word too wide for the new
    /// row is split
    pub const NewRows = struct {
        rows: [2]Row = undefined,
        len: usize = 0,

        fn add(self: *NewRows, row: Row) void {
            self.rows[self.len] = row;
            self.len += 1;
        }
    };

    /// One grapheme of `bytes` bytes, `width` columns wide
    pub fn feed(self: *Wrapper, bytes: usize, width: usize, space: bool) NewRows {
        var out: NewRows = .{};
        if (self.leading and !space) {
            self.leading = false;
            self.indent = self.indent_for(self.leading_cols);
        }
        if (self.leading) self.leading_cols += width;
        var used = self.col - self.row_begin_col;
        var space_overflow = false;
        if (used > 0 and used + width > self.avail) {
            if (space) {
                space_overflow = true;
            } else {
                if (self.break_col > self.row_begin_col)
                    out.add(self.begin_row(self.break_col, self.break_byte))
                else
                    out.add(self.begin_row(self.col, self.byte));
                used = self.col - self.row_begin_col;
                // the rest of the word does not fit on the new row either
                if (used > 0 and used + width > self.avail)
                    out.add(self.begin_row(self.col, self.byte));
            }
        }
        self.col += width;
        self.byte += bytes;
        if (space) {
            self.break_col = self.col;
            self.break_byte = self.byte;
        }
        if (space_overflow) out.add(self.begin_row(self.col, self.byte));
        return out;
    }

    fn begin_row(self: *Wrapper, col: usize, byte: usize) Row {
        // leading whitespace wider than the row: indented as far as it went
        if (self.leading) self.indent = self.indent_for(self.leading_cols);
        self.row_begin_col = col;
        self.avail = self.opts.width -| 1 -| self.indent;
        if (self.avail == 0) self.avail = 1;
        return .{ .begin_col = col, .begin_byte = byte, .x = self.indent };
    }

    fn indent_for(self: *const Wrapper, leading_cols: usize) usize {
        const indent = switch (self.opts.indent) {
            .none => 0,
            .same => leading_cols,
            .extra => leading_cols + self.opts.extra_indent,
        };
        // at least half the row is left for text
        return @min(indent, (self.opts.width -| 1) / 2);
    }
};

/// The rows of buffer line `line`, the first one included, appended to `rows`
pub fn line_rows(allocator: std.mem.Allocator, root: Buffer.Root, line: usize, opts: Options, metrics: Buffer.Metrics, rows: *std.ArrayList(Row)) error{OutOfMemory}!void {
    try rows.append(allocator, .{ .begin_col = 0, .begin_byte = 0, .x = 0 });
    const Ctx = struct {
        allocator: std.mem.Allocator,
        wrapper: Wrapper,
        rows: *std.ArrayList(Row),
        fn walker(ctx_: *anyopaque, egc: []const u8, wcwidth: usize, _: Buffer.Metrics) Buffer.Walker {
            const ctx: *@This() = @ptrCast(@alignCast(ctx_));
            if (egc[0] == '\n') return Buffer.Walker.stop;
            const new = ctx.wrapper.feed(egc.len, wcwidth, (egc[0] == ' ' or egc[0] == '\t'));
            ctx.rows.appendSlice(ctx.allocator, new.rows[0..new.len]) catch |e| return .{ .err = e };
            return Buffer.Walker.keep_walking;
        }
    };
    var ctx: Ctx = .{ .allocator = allocator, .wrapper = .{ .opts = opts, .avail = @max(1, opts.width -| 1) }, .rows = rows };
    root.walk_egc_forward(line, Ctx.walker, &ctx, metrics) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {},
    };
}

/// How many screen rows buffer line `line` takes
pub fn line_row_count(root: Buffer.Root, line: usize, opts: Options, metrics: Buffer.Metrics) usize {
    const Ctx = struct {
        wrapper: Wrapper,
        count: usize = 1,
        fn walker(ctx_: *anyopaque, egc: []const u8, wcwidth: usize, _: Buffer.Metrics) Buffer.Walker {
            const ctx: *@This() = @ptrCast(@alignCast(ctx_));
            if (egc[0] == '\n') return Buffer.Walker.stop;
            ctx.count += ctx.wrapper.feed(egc.len, wcwidth, (egc[0] == ' ' or egc[0] == '\t')).len;
            return Buffer.Walker.keep_walking;
        }
    };
    var ctx: Ctx = .{ .wrapper = .{ .opts = opts, .avail = @max(1, opts.width -| 1) } };
    root.walk_egc_forward(line, Ctx.walker, &ctx, metrics) catch {};
    return ctx.count;
}

/// The rows of every line from `first`, the count of each in `counts`, in
/// one walk through the buffer. Stops after `counts.len` lines or at the end
/// of the buffer, returns the lines counted.
pub fn count_rows(root: Buffer.Root, first: usize, opts: Options, metrics: Buffer.Metrics, counts: []u32) usize {
    if (counts.len == 0) return 0;
    const Ctx = struct {
        opts: Options,
        wrapper: Wrapper,
        counts: []u32,
        line: usize = 0,
        count: u32 = 1,
        fn walker(ctx_: *anyopaque, egc: []const u8, wcwidth: usize, _: Buffer.Metrics) Buffer.Walker {
            const ctx: *@This() = @ptrCast(@alignCast(ctx_));
            if (egc[0] == '\n') {
                ctx.counts[ctx.line] = ctx.count;
                ctx.line += 1;
                if (ctx.line >= ctx.counts.len) return Buffer.Walker.stop;
                ctx.count = 1;
                ctx.wrapper = .{ .opts = ctx.opts, .avail = @max(1, ctx.opts.width -| 1) };
                return Buffer.Walker.keep_walking;
            }
            ctx.count += @intCast(ctx.wrapper.feed(egc.len, wcwidth, (egc[0] == ' ' or egc[0] == '\t')).len);
            return Buffer.Walker.keep_walking;
        }
    };
    var ctx: Ctx = .{ .opts = opts, .wrapper = .{ .opts = opts, .avail = @max(1, opts.width -| 1) }, .counts = counts };
    root.walk_egc_forward(first, Ctx.walker, &ctx, metrics) catch {};
    // the last line of the buffer has no end of line
    if (ctx.line < counts.len and first + ctx.line < root.lines()) {
        counts[ctx.line] = ctx.count;
        ctx.line += 1;
    }
    return ctx.line;
}

/// The row of `rows` (of one line) that shows column `col`: a column where
/// a row begins is shown at the beginning of that row
pub fn row_of_col(rows: []const Row, col: usize) usize {
    // the last row that begins at or before the column, by halving, for the
    // many rows of a long line
    var lo: usize = 0;
    var hi: usize = rows.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        if (rows[mid].begin_col <= col) lo = mid + 1 else hi = mid;
    }
    return lo -| 1;
}
