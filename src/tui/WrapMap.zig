//! How many screen rows every buffer line takes with soft wrapping, to go
//! between buffer lines and the rows of the whole text: where a line starts,
//! which line a row is in, how many rows there are.
//!
//! The counts are kept in chunks of lines, so that lines added or removed by
//! an edit only move the counts of one chunk, and the rows before a line are
//! summed over the chunks before it.
//!
//! It also keeps the rows of the lines looked at, where they begin, so that a
//! long line is not wrapped again for every use of it.

const std = @import("std");
const Buffer = @import("Buffer");
const wrap = Buffer.wrap;

const Self = @This();

const chunk_target = 512;
const chunk_max = 2 * chunk_target;

const Chunk = struct {
    counts: std.ArrayList(u32) = .empty,
    sum: usize = 0,

    fn resum(self: *Chunk) void {
        var sum: usize = 0;
        for (self.counts.items) |c| sum += c;
        self.sum = sum;
    }
};

chunks: std.ArrayList(Chunk) = .empty,
lines: usize = 0,
total: usize = 0,
/// the rows of the lines looked at, for the counts as they are: any change
/// drops them, and so does forget_rows
rows: std.AutoHashMapUnmanaged(usize, []wrap.Row) = .empty,

/// forget_rows lets go of the rows of the lines looked at past this many
pub const rows_kept = 1024;

pub fn deinit(self: *Self, allocator: std.mem.Allocator) void {
    for (self.chunks.items) |*c| c.counts.deinit(allocator);
    self.chunks.deinit(allocator);
    self.forget_rows(allocator);
    self.rows.deinit(allocator);
}

pub fn clear(self: *Self, allocator: std.mem.Allocator) void {
    for (self.chunks.items) |*c| c.counts.deinit(allocator);
    self.chunks.clearRetainingCapacity();
    self.lines = 0;
    self.total = 0;
    self.forget_rows(allocator);
}

/// Let go of the rows of the lines looked at: what line_rows returned is gone
pub fn forget_rows(self: *Self, allocator: std.mem.Allocator) void {
    var it = self.rows.valueIterator();
    while (it.next()) |rows| allocator.free(rows.*);
    self.rows.clearRetainingCapacity();
}

/// The rows of buffer line `line` of `root`, wrapped with `opts`, which are
/// what the counts are for. Kept until the counts change or forget_rows.
pub fn line_rows(self: *Self, allocator: std.mem.Allocator, root: Buffer.Root, line: usize, opts: wrap.Options, metrics: Buffer.Metrics) error{OutOfMemory}![]const wrap.Row {
    if (self.rows.get(line)) |rows| return rows;
    var rows: std.ArrayList(wrap.Row) = .empty;
    errdefer rows.deinit(allocator);
    try wrap.line_rows(allocator, root, line, opts, metrics, &rows);
    const owned = try rows.toOwnedSlice(allocator);
    errdefer allocator.free(owned);
    try self.rows.put(allocator, line, owned);
    return owned;
}

/// Replace all counts
pub fn set_all(self: *Self, allocator: std.mem.Allocator, counts: []const u32) error{OutOfMemory}!void {
    self.clear(allocator);
    var i: usize = 0;
    while (i < counts.len) {
        const n = @min(chunk_target, counts.len - i);
        var chunk: Chunk = .{};
        errdefer chunk.counts.deinit(allocator);
        try chunk.counts.appendSlice(allocator, counts[i .. i + n]);
        chunk.resum();
        try self.chunks.append(allocator, chunk);
        i += n;
    }
    self.recount();
}

fn recount(self: *Self) void {
    var lines: usize = 0;
    var total: usize = 0;
    for (self.chunks.items) |c| {
        lines += c.counts.items.len;
        total += c.sum;
    }
    self.lines = lines;
    self.total = total;
}

/// the chunk of `line` and the index of the line in it; `line == lines` is
/// after the last line of the last chunk
fn locate(self: *const Self, line: usize) struct { chunk: usize, index: usize } {
    var first: usize = 0;
    for (self.chunks.items, 0..) |c, i| {
        const n = c.counts.items.len;
        if (line < first + n) return .{ .chunk = i, .index = line - first };
        first += n;
    }
    const last = self.chunks.items.len -| 1;
    return .{ .chunk = last, .index = if (self.chunks.items.len > 0) self.chunks.items[last].counts.items.len else 0 };
}

pub fn get(self: *const Self, line: usize) u32 {
    if (line >= self.lines) return 1;
    const at = self.locate(line);
    return self.chunks.items[at.chunk].counts.items[at.index];
}

/// Set the count of one line, for tests: the rows of the lines looked at are kept
pub fn set(self: *Self, line: usize, count: u32) void {
    if (line >= self.lines) return;
    const at = self.locate(line);
    const chunk = &self.chunks.items[at.chunk];
    const old = chunk.counts.items[at.index];
    chunk.counts.items[at.index] = count;
    chunk.sum = chunk.sum - old + count;
    self.total = self.total - old + count;
}

/// The rows before line `line`, which is the row it starts at
pub fn row_of_line(self: *const Self, line: usize) usize {
    var rows: usize = 0;
    var first: usize = 0;
    for (self.chunks.items) |c| {
        const n = c.counts.items.len;
        if (line < first + n) {
            for (c.counts.items[0 .. line - first]) |count| rows += count;
            return rows;
        }
        rows += c.sum;
        first += n;
    }
    // past the end, rows of one row each
    return rows + (line - first);
}

/// The line that row `row` of the whole text is in, and which of its rows it is
pub fn line_of_row(self: *const Self, row: usize) struct { line: usize, row: usize } {
    var rows: usize = 0;
    var first: usize = 0;
    for (self.chunks.items) |c| {
        if (row < rows + c.sum) {
            for (c.counts.items, 0..) |count, i| {
                if (row < rows + count) return .{ .line = first + i, .row = row - rows };
                rows += count;
            }
        }
        rows += c.sum;
        first += c.counts.items.len;
    }
    return .{ .line = first + (row - rows), .row = 0 };
}

/// Replace the counts of `remove` lines from `line` with `insert`. Only the
/// chunks with those lines change.
pub fn splice(self: *Self, allocator: std.mem.Allocator, line: usize, remove: usize, insert: []const u32) error{OutOfMemory}!void {
    // the lines after it move: their rows are found again
    self.forget_rows(allocator);
    if (self.chunks.items.len == 0) {
        if (remove == 0) return self.set_all(allocator, insert);
        return;
    }
    const at = self.locate(line);
    // the lines removed can span chunks: removed chunk by chunk
    var left = remove;
    var last = at.chunk;
    var index = at.index;
    while (left > 0 and last < self.chunks.items.len) {
        const chunk = &self.chunks.items[last];
        const n = @min(left, chunk.counts.items.len - index);
        chunk.counts.replaceRangeAssumeCapacity(index, n, &.{});
        left -= n;
        if (left == 0) break;
        last += 1;
        index = 0;
    }
    last = @min(last, self.chunks.items.len - 1);
    try self.chunks.items[at.chunk].counts.insertSlice(allocator, at.index, insert);
    // the chunks changed: emptied ones go, one grown too large is split
    var i = at.chunk;
    var end = last + 1;
    while (i < end) {
        const c = &self.chunks.items[i];
        if (c.counts.items.len == 0 and self.chunks.items.len > 1) {
            c.counts.deinit(allocator);
            _ = self.chunks.orderedRemove(i);
            end -= 1;
            continue;
        }
        if (c.counts.items.len > chunk_max) {
            var rest: Chunk = .{};
            errdefer rest.counts.deinit(allocator);
            try rest.counts.appendSlice(allocator, c.counts.items[chunk_target..]);
            self.chunks.items[i].counts.shrinkRetainingCapacity(chunk_target);
            rest.resum();
            try self.chunks.insert(allocator, i + 1, rest);
            end += 1;
        }
        self.chunks.items[i].resum();
        i += 1;
    }
    self.recount();
}
