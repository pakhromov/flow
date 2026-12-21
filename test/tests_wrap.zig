const std = @import("std");
const Buffer = @import("Buffer");
const wrap = Buffer.wrap;
const WrapMap = @import("tui").exports.WrapMap;
const TextLayout = @import("tui").exports.TextLayout;

const a = std.testing.allocator;
const eq = std.testing.expectEqual;

/// one column per byte, tabs to the next multiple of 4, bytes >= 0x80 start
/// a two column wide grapheme of 3 bytes
fn metrics() Buffer.Metrics {
    return .{
        .ctx = undefined,
        .egc_length = struct {
            fn f(self: Buffer.Metrics, egcs: []const u8, colcount: *usize, abs_col: usize) usize {
                if (egcs[0] == '\t') {
                    colcount.* = self.tab_width - (abs_col % self.tab_width);
                    return 1;
                }
                if (egcs[0] >= 0x80) {
                    colcount.* = 2;
                    return @min(3, egcs.len);
                }
                colcount.* = 1;
                return 1;
            }
        }.f,
        .egc_chunk_width = struct {
            fn f(self: Buffer.Metrics, chunk_: []const u8, abs_col_: usize) usize {
                var abs_col = abs_col_;
                var i: usize = 0;
                while (i < chunk_.len) {
                    var cols: usize = 0;
                    i += self.egc_length(self, chunk_[i..], &cols, abs_col);
                    abs_col += cols;
                }
                return abs_col - abs_col_;
            }
        }.f,
        .egc_last = struct {
            fn f(_: Buffer.Metrics, _: []const u8) []const u8 {
                @panic("not implemented");
            }
        }.f,
        .tab_width = 4,
    };
}

fn with_buffer(doc: []const u8, f: anytype, args: anytype) !void {
    const now = std.Io.Clock.real.now(std.testing.io);
    var eol_mode: Buffer.EolMode = .lf;
    var sanitized: bool = false;
    const buffer = try Buffer.create(a, now);
    defer buffer.deinit();
    buffer.update(try buffer.load_from_string(doc, &eol_mode, &sanitized), now);
    try @call(.auto, f, .{buffer.root} ++ args);
}

/// the begin columns and x of the rows of line 0 of `doc`
fn expect_rows(doc: []const u8, opts: wrap.Options, expected: []const [2]usize) !void {
    try with_buffer(doc, struct {
        fn f(root: Buffer.Root, opts_: wrap.Options, expected_: []const [2]usize) !void {
            var rows: std.ArrayList(wrap.Row) = .empty;
            defer rows.deinit(a);
            try wrap.line_rows(a, root, 0, opts_, metrics(), &rows);
            var got: std.ArrayList([2]usize) = .empty;
            defer got.deinit(a);
            for (rows.items) |r| try got.append(a, .{ r.begin_col, r.x });
            std.testing.expectEqualSlices([2]usize, expected_, got.items) catch |e| {
                std.debug.print("rows of \"{s}\": {any}\n", .{ "doc", got.items });
                return e;
            };
            try eq(expected_.len, wrap.line_row_count(root, 0, opts_, metrics()));
        }
    }.f, .{ opts, expected });
}

test "wrap: a short line is one row" {
    try expect_rows("hello", .{ .width = 10 }, &.{.{ 0, 0 }});
    try expect_rows("", .{ .width = 10 }, &.{.{ 0, 0 }});
}

test "wrap: a line filling width - 1 columns is one row, the last column is kept" {
    // 9 columns of text in a 10 column view
    try expect_rows("123456789", .{ .width = 10 }, &.{.{ 0, 0 }});
    try expect_rows("1234567890", .{ .width = 10 }, &.{ .{ 0, 0 }, .{ 9, 0 } });
}

test "wrap: breaks after whitespace" {
    // "aaa bbb ccc" in 8 columns: 7 for text
    try expect_rows("aaa bbb ccc", .{ .width = 8 }, &.{ .{ 0, 0 }, .{ 8, 0 } });
    try expect_rows("aaaa bbbb cccc", .{ .width = 8 }, &.{ .{ 0, 0 }, .{ 5, 0 }, .{ 10, 0 } });
}

test "wrap: a word wider than the row is split at the edge" {
    try expect_rows("abcdefghijklmnop", .{ .width = 6 }, &.{ .{ 0, 0 }, .{ 5, 0 }, .{ 10, 0 }, .{ 15, 0 } });
    // after a space, the long word starts on a row of its own and is split there
    try expect_rows("ab cdefghijklmn", .{ .width = 6 }, &.{ .{ 0, 0 }, .{ 3, 0 }, .{ 8, 0 }, .{ 13, 0 } });
}

test "wrap: whitespace that does not fit stays at the end of its row" {
    // "abcde fgh" in 6 columns: 5 for text, the space goes in the kept column
    try expect_rows("abcde fgh", .{ .width = 6 }, &.{ .{ 0, 0 }, .{ 6, 0 } });
    // a full row ending in a space at the end of the line: the cursor after it is on a row of its own
    try expect_rows("abcde ", .{ .width = 6 }, &.{ .{ 0, 0 }, .{ 6, 0 } });
}

test "wrap: continued rows keep the indent of the line" {
    try expect_rows("  aaaa bbbb cccc", .{ .width = 10 }, &.{ .{ 0, 0 }, .{ 7, 2 }, .{ 12, 2 } });
    // without the indent the second row has room for the rest
    try expect_rows("  aaaa bbbb cccc", .{ .width = 10, .indent = .none }, &.{ .{ 0, 0 }, .{ 7, 0 } });
    try expect_rows("  aaaa bbbb cccc", .{ .width = 12, .indent = .extra, .extra_indent = 2 }, &.{ .{ 0, 0 }, .{ 12, 4 } });
}

test "wrap: the indent leaves at least half the row for text" {
    // 8 columns of indent in a 10 column view: indent 4, 5 columns for text;
    // the word goes whole to the next row rather than split
    try expect_rows("        aaaa bbbb", .{ .width = 10 }, &.{ .{ 0, 0 }, .{ 8, 4 }, .{ 13, 4 } });
}

test "wrap: tabs keep their tab stops" {
    // tab stops every 4: "a\tb" is 5 columns
    try expect_rows("a\tb\tc\td", .{ .width = 7 }, &.{ .{ 0, 0 }, .{ 8, 0 } });
}

test "wrap: a wide grapheme that does not fit goes to the next row" {
    // "abc" then two wide graphemes of 2 columns in 6 columns: 5 for text, the
    // second one does not fit
    try expect_rows("abc\xe6\xbc\xa2\xe5\xad\x97", .{ .width = 6 }, &.{ .{ 0, 0 }, .{ 5, 0 } });
}

test "wrap: a grapheme wider than the row still makes progress" {
    // 2 columns wide graphemes in a 2 column view: 1 column for text
    try expect_rows("\xe6\xbc\xa2\xe5\xad\x97", .{ .width = 2 }, &.{ .{ 0, 0 }, .{ 2, 0 } });
    try expect_rows("abc", .{ .width = 1 }, &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 2, 0 } });
    try expect_rows("abc", .{ .width = 0 }, &.{ .{ 0, 0 }, .{ 1, 0 }, .{ 2, 0 } });
}

test "wrap: the rows begin at grapheme bytes" {
    try with_buffer("ab \xe6\xbc\xa2\xe5\xad\x97", struct {
        fn f(root: Buffer.Root) !void {
            var rows: std.ArrayList(wrap.Row) = .empty;
            defer rows.deinit(a);
            // "ab " then 2 wide graphemes in 6 columns: 5 for text
            try wrap.line_rows(a, root, 0, .{ .width = 6 }, metrics(), &rows);
            try eq(@as(usize, 2), rows.items.len);
            try eq(@as(usize, 3), rows.items[1].begin_col);
            try eq(@as(usize, 3), rows.items[1].begin_byte);
        }
    }.f, .{});
}

test "wrap: count_rows counts every line in one walk" {
    try with_buffer("short\nabcdefghijkl\n\nab cd ef gh\nlast line here", struct {
        fn f(root: Buffer.Root) !void {
            var counts: [5]u32 = undefined;
            const opts: wrap.Options = .{ .width = 6 };
            try eq(@as(usize, 5), wrap.count_rows(root, 0, opts, metrics(), &counts));
            for (counts, 0..) |count, line|
                try eq(@as(u32, @intCast(wrap.line_row_count(root, line, opts, metrics()))), count);
            try eq([5]u32{ 1, 3, 1, 2, 3 }, counts);
            var some: [2]u32 = undefined;
            try eq(@as(usize, 2), wrap.count_rows(root, 3, opts, metrics(), &some));
            try eq([2]u32{ 2, 3 }, some);
        }
    }.f, .{});
}

test "wrap: row_of_col shows a column where a row begins at the beginning of that row" {
    const rows = [_]wrap.Row{ .{ .begin_col = 0, .begin_byte = 0, .x = 0 }, .{ .begin_col = 5, .begin_byte = 5, .x = 0 }, .{ .begin_col = 9, .begin_byte = 9, .x = 0 } };
    try eq(@as(usize, 0), wrap.row_of_col(&rows, 4));
    try eq(@as(usize, 1), wrap.row_of_col(&rows, 5));
    try eq(@as(usize, 1), wrap.row_of_col(&rows, 8));
    try eq(@as(usize, 2), wrap.row_of_col(&rows, 9));
    try eq(@as(usize, 2), wrap.row_of_col(&rows, 100));
}

fn expect_map(map: *const WrapMap, counts: []const u32) !void {
    try eq(counts.len, map.lines);
    var total: usize = 0;
    for (counts, 0..) |count, line| {
        try eq(count, map.get(line));
        try eq(total, map.row_of_line(line));
        for (0..count) |r| {
            const at = map.line_of_row(total + r);
            try eq(line, at.line);
            try eq(r, at.row);
        }
        total += count;
    }
    try eq(total, map.total);
}

test "wrap map: rows and lines both ways" {
    var map: WrapMap = .{};
    defer map.deinit(a);
    const counts = [_]u32{ 1, 3, 1, 2, 5, 1 };
    try map.set_all(a, &counts);
    try expect_map(&map, &counts);
    // past the end, one row per line
    try eq(@as(usize, 13 + 2), map.row_of_line(8));
    try eq(@as(usize, 8), map.line_of_row(15).line);
}

test "wrap map: splice matches counts made again, across chunks" {
    var prng = std.Random.DefaultPrng.init(42);
    const random = prng.random();
    var map: WrapMap = .{};
    defer map.deinit(a);
    var model: std.ArrayList(u32) = .empty;
    defer model.deinit(a);
    for (0..3000) |_| try model.append(a, random.intRangeAtMost(u32, 1, 4));
    try map.set_all(a, model.items);
    for (0..300) |_| {
        const line = random.uintLessThan(usize, model.items.len + 1);
        const remove = @min(model.items.len - line, random.uintLessThan(usize, 1200));
        var insert: [700]u32 = undefined;
        const n = random.uintLessThan(usize, insert.len);
        for (insert[0..n]) |*c| c.* = random.intRangeAtMost(u32, 1, 4);
        try map.splice(a, line, remove, insert[0..n]);
        try model.replaceRange(a, line, remove, insert[0..n]);
        if (model.items.len == 0) {
            try model.append(a, 1);
            try map.splice(a, 0, 0, &.{1});
        }
        try eq(model.items.len, map.lines);
    }
    try expect_map(&map, model.items);
    map.set(5, 9);
    model.items[5] = 9;
    try expect_map(&map, model.items);
}

/// a layout of `doc` wrapped at `width` from row `top` of the whole text
fn wrapped_layout(root: Buffer.Root, map: *WrapMap, layout: *TextLayout, opts: wrap.Options, top: usize, rows: usize) !void {
    const counts = try a.alloc(u32, root.lines());
    defer a.free(counts);
    _ = wrap.count_rows(root, 0, opts, metrics(), counts);
    try map.set_all(a, counts);
    try layout.make_wrapped(a, .{ .lines = root.lines(), .top = top, .rows = rows, .cols = opts.width, .wrap_generation = 1 }, root, map, opts, metrics());
}

test "text layout: every position on the screen maps back to itself" {
    try with_buffer("short\n  aaaa bbbb cccc dddd eeee\nab\tcd\tef\tgh ij\n\nabc\xe6\xbc\xa2\xe5\xad\x97\xe6\xbc\xa2 xyz\nlast", struct {
        fn f(root: Buffer.Root) !void {
            var map: WrapMap = .{};
            defer map.deinit(a);
            var layout: TextLayout = .{};
            defer layout.rows.deinit(a);
            const opts: wrap.Options = .{ .width = 10 };
            for (0..4) |top| {
                try wrapped_layout(root, &map, &layout, opts, top, 30);
                for (layout.rows.items) |r| {
                    const width = try root.line_width(r.line, metrics());
                    // every grapheme start of the line, and its end
                    var col: usize = 0;
                    while (col <= width) {
                        const pos = layout.to_screen(r.line, col) orelse {
                            // before the first row shown of the line
                            try std.testing.expect(r.line == layout.rows.items[0].line);
                            col += 1;
                            continue;
                        };
                        try std.testing.expect(pos.x < opts.width);
                        const back = layout.to_buffer(pos.y, pos.x).?;
                        try eq(r.line, back.row);
                        try eq(col, back.col);
                        if (col == width) break;
                        _, const egc_width, _ = try root.egc_at(r.line, col, metrics());
                        col += egc_width;
                    }
                }
            }
        }
    }.f, .{});
}

test "text layout: a column where a row begins is shown at the beginning of that row" {
    try with_buffer("aaaa bbbb cccc", struct {
        fn f(root: Buffer.Root) !void {
            var map: WrapMap = .{};
            defer map.deinit(a);
            var layout: TextLayout = .{};
            defer layout.rows.deinit(a);
            // rows begin at 0, 5, 10
            try wrapped_layout(root, &map, &layout, .{ .width = 8 }, 0, 10);
            try eq(@as(usize, 3), layout.rows.items.len);
            try eq(TextLayout.Pos{ .y = 1, .x = 0 }, layout.to_screen(0, 5).?);
            try eq(TextLayout.Pos{ .y = 0, .x = 4 }, layout.to_screen(0, 4).?);
            // the end of the line is after the last row's text
            try eq(TextLayout.Pos{ .y = 2, .x = 4 }, layout.to_screen(0, 14).?);
            // right of a row's text the last column of that row
            try eq(@as(usize, 4), layout.to_buffer(0, 7).?.col);
            // right of the last row's text past the end of the line, callers clamp
            try eq(@as(usize, 17), layout.to_buffer(2, 7).?.col);
        }
    }.f, .{});
}

test "text layout: spans of a range cover its cells on every row" {
    try with_buffer("aaaa bbbb cccc\nxy", struct {
        fn f(root: Buffer.Root) !void {
            var map: WrapMap = .{};
            defer map.deinit(a);
            var layout: TextLayout = .{};
            defer layout.rows.deinit(a);
            try wrapped_layout(root, &map, &layout, .{ .width = 8 }, 0, 10);
            var spans: TextLayout.SpanIterator = .{ .layout = &layout, .begin = .{ .row = 0, .col = 2 }, .end = .{ .row = 1, .col = 1 } };
            try eq(TextLayout.Span{ .y = 0, .x_begin = 2, .x_end = 5 }, spans.next().?);
            try eq(TextLayout.Span{ .y = 1, .x_begin = 0, .x_end = 5 }, spans.next().?);
            // the last row of a line goes to the edge, the line goes on
            try eq(TextLayout.Span{ .y = 2, .x_begin = 0, .x_end = 8 }, spans.next().?);
            try eq(TextLayout.Span{ .y = 3, .x_begin = 0, .x_end = 1 }, spans.next().?);
            try eq(@as(?TextLayout.Span, null), spans.next());
            // from the middle of the line: the rows above are not shown
            try wrapped_layout(root, &map, &layout, .{ .width = 8 }, 1, 10);
            var from_middle: TextLayout.SpanIterator = .{ .layout = &layout, .begin = .{ .row = 0, .col = 2 }, .end = .{ .row = 0, .col = 12 } };
            try eq(TextLayout.Span{ .y = 0, .x_begin = 0, .x_end = 5 }, from_middle.next().?);
            try eq(TextLayout.Span{ .y = 1, .x_begin = 0, .x_end = 2 }, from_middle.next().?);
            try eq(@as(?TextLayout.Span, null), from_middle.next());
            try eq(@as(?TextLayout.Pos, null), layout.to_screen(0, 3));
        }
    }.f, .{});
}

const EditSet = @import("EditSet");
const position_after_edits = @import("tui").exports.editor.Editor.test_internal.position_after_edits;

test "view anchor: text inserted or removed before it moves it" {
    const anchor = EditSet.Position{ .row = 5, .pos = 10 };
    // inserted earlier on its line
    try eq(EditSet.Position{ .row = 5, .pos = 14 }, position_after_edits(anchor, &.{.{ .begin = EditSet.Position{ .row = 5, .pos = 2 }, .end = EditSet.Position{ .row = 5, .pos = 2 }, .text = "abcd" }}));
    // a line inserted above
    try eq(EditSet.Position{ .row = 6, .pos = 10 }, position_after_edits(anchor, &.{.{ .begin = EditSet.Position{ .row = 1, .pos = 0 }, .end = EditSet.Position{ .row = 1, .pos = 0 }, .text = "new\n" }}));
    // a line break inserted before it on its line
    try eq(EditSet.Position{ .row = 6, .pos = 7 }, position_after_edits(anchor, &.{.{ .begin = EditSet.Position{ .row = 5, .pos = 3 }, .end = EditSet.Position{ .row = 5, .pos = 3 }, .text = "\n" }}));
    // lines removed above, ending on its line
    try eq(EditSet.Position{ .row = 3, .pos = 8 }, position_after_edits(anchor, &.{.{ .begin = EditSet.Position{ .row = 3, .pos = 4 }, .end = EditSet.Position{ .row = 5, .pos = 6 }, .text = "" }}));
    // after it, or inserted right at it: it stays
    try eq(anchor, position_after_edits(anchor, &.{.{ .begin = EditSet.Position{ .row = 5, .pos = 12 }, .end = EditSet.Position{ .row = 7, .pos = 0 }, .text = "x" }}));
    try eq(anchor, position_after_edits(anchor, &.{.{ .begin = EditSet.Position{ .row = 5, .pos = 10 }, .end = EditSet.Position{ .row = 5, .pos = 10 }, .text = "inserted" }}));
    // removed with the text around it: where that began
    try eq(EditSet.Position{ .row = 5, .pos = 8 }, position_after_edits(anchor, &.{.{ .begin = EditSet.Position{ .row = 5, .pos = 8 }, .end = EditSet.Position{ .row = 5, .pos = 12 }, .text = "yy" }}));
    // several edits, in order, before and after it
    try eq(EditSet.Position{ .row = 7, .pos = 11 }, position_after_edits(anchor, &.{
        .{ .begin = EditSet.Position{ .row = 0, .pos = 0 }, .end = EditSet.Position{ .row = 0, .pos = 0 }, .text = "a\nb\n" },
        .{ .begin = EditSet.Position{ .row = 5, .pos = 0 }, .end = EditSet.Position{ .row = 5, .pos = 1 }, .text = "xy" },
        .{ .begin = EditSet.Position{ .row = 9, .pos = 0 }, .end = EditSet.Position{ .row = 9, .pos = 0 }, .text = "after\n" },
    }));
}
