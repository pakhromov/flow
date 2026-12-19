//! Parser for the terminal replies and mouse events of kitty's smooth scrolling
//! protocol (OSC 2254) and detailed mouse events (private mode 5523), which
//! libvaxis does not know about. These are handled before the vaxis parser.
const std = @import("std");

pub const detailed_mouse_mode = 5523;

pub const Mouse = struct {
    type: u32,
    x: i64,
    y: i64,
    px: i64,
    py: i64,
    buttons: u32,
    mods: u32,
    /// the parameters specific to the type of the event
    extra: [6]i64 = .{ 0, 0, 0, 0, 0, 0 },
    /// for scroll events, the scroll multiplier configured in the terminal,
    /// in thousandths, 0 if not reported
    multiplier: u32 = 0,
};

pub const SmoothScrollReply = struct {
    /// maximum number of regions, from plain queries
    n: u32 = 0,
    /// the action of a feature query, 0 if none
    e: u8 = 0,
    /// the reply has the P key
    has_P: bool = false,
};

pub const ModeReport = struct {
    mode: u32,
    value: u32,
};

pub const Event = union(enum) {
    mouse: Mouse,
    smooth_scroll: SmoothScrollReply,
    mode_report: ModeReport,
};

pub const Result = union(enum) {
    /// not a sequence handled here
    none,
    /// the start of a sequence handled here, more input is needed
    incomplete,
    event: struct { n: usize, event: Event },
};

const mouse_prefix = "\x1b[>";
const osc_prefix = "\x1b]2254;";
const mode_report_prefix = "\x1b[?5523;";

pub fn parse(buf: []const u8) Result {
    if (std.mem.startsWith(u8, buf, osc_prefix)) return parse_osc(buf);
    if (std.mem.startsWith(u8, buf, mode_report_prefix)) return parse_mode_report(buf);
    if (std.mem.startsWith(u8, buf, mouse_prefix)) return parse_mouse(buf);
    return .none;
}

fn parse_osc(buf: []const u8) Result {
    var i: usize = osc_prefix.len;
    const end, const n = while (i < buf.len) : (i += 1) {
        if (buf[i] == 0x07) break .{ i, i + 1 };
        if (buf[i] == 0x1b) {
            if (i + 1 >= buf.len) return .incomplete;
            if (buf[i + 1] == '\\') break .{ i, i + 2 };
            // a broken sequence, drop it up to the next escape
            break .{ i, i };
        }
    } else return .incomplete;
    var reply: SmoothScrollReply = .{};
    var keys = std.mem.splitScalar(u8, buf[osc_prefix.len..end], ':');
    while (keys.next()) |kv| {
        if (kv.len < 2 or kv[1] != '=') continue;
        const value = kv[2..];
        switch (kv[0]) {
            'n' => reply.n = std.fmt.parseInt(u32, value, 10) catch 0,
            'e' => reply.e = if (value.len > 0) value[0] else 0,
            'P' => reply.has_P = true,
            else => {},
        }
    }
    return .{ .event = .{ .n = n, .event = .{ .smooth_scroll = reply } } };
}

fn parse_mode_report(buf: []const u8) Result {
    // CSI ? 5523 ; Ps $ y
    var i: usize = mode_report_prefix.len;
    while (i < buf.len and std.ascii.isDigit(buf[i])) i += 1;
    if (i + 2 > buf.len) return .incomplete;
    if (buf[i] != '$' or buf[i + 1] != 'y') return .none;
    const value = std.fmt.parseInt(u32, buf[mode_report_prefix.len..i], 10) catch 0;
    return .{ .event = .{ .n = i + 2, .event = .{ .mode_report = .{ .mode = detailed_mouse_mode, .value = value } } } };
}

const max_params = 16;

fn parse_mouse(buf: []const u8) Result {
    var i: usize = mouse_prefix.len;
    const final = while (i < buf.len) : (i += 1) {
        const c = buf[i];
        if (c >= 0x40 and c <= 0x7e) break i;
        if (c < 0x20) return .none;
    } else return .incomplete;
    if (buf[final] != 'M') return .none;

    // each parameter is a magnitude, followed by optional sub-parameters
    var params: [max_params][2]u32 = undefined;
    var count: usize = 0;
    var it = std.mem.splitScalar(u8, buf[mouse_prefix.len..final], ';');
    while (it.next()) |param| {
        if (count >= max_params) break;
        var subs = std.mem.splitScalar(u8, param, ':');
        const first = subs.next() orelse "";
        const second = subs.next() orelse "";
        params[count] = .{
            std.fmt.parseInt(u32, first, 10) catch 0,
            std.fmt.parseInt(u32, second, 10) catch 0,
        };
        count += 1;
    }
    // CSI > type:serial ; x ; y ; px ; py ; buttons ; mods ; t ; ... M
    // too short to be valid, consume it as an event of an unknown type
    if (count < 8) return .{ .event = .{ .n = final + 1, .event = .{ .mouse = std.mem.zeroes(Mouse) } } };
    var mouse: Mouse = .{
        .type = params[0][0],
        .x = params[1][0],
        .y = params[2][0],
        .px = signed(params[3]),
        .py = signed(params[4]),
        .buttons = params[5][0],
        .mods = params[6][0],
    };
    // scroll deltas are signed, the other values are not
    for (8..@min(count, 8 + mouse.extra.len)) |p| {
        const is_delta = mouse.type == 4 and p < 10;
        mouse.extra[p - 8] = if (is_delta) signed(params[p]) else params[p][0];
    }
    // the unit of scroll events has the multiplier as a sub-parameter
    if (mouse.type == 4 and count > 10) mouse.multiplier = params[10][1];
    return .{ .event = .{ .n = final + 1, .event = .{ .mouse = mouse } } };
}

/// a magnitude followed by the sub-parameter 1 is negative
fn signed(param: [2]u32) i64 {
    const magnitude: i64 = param[0];
    return if (param[1] == 1) -magnitude else magnitude;
}

test "parse scroll event" {
    const seq = "\x1b[>4:113;10;5;95;83;0;1;12:8000;0;42:1;2:1000;2;2;0M";
    const ev = parse(seq ++ "rest").event;
    try std.testing.expectEqual(seq.len, ev.n);
    const m = ev.event.mouse;
    try std.testing.expectEqual(@as(u32, 4), m.type);
    try std.testing.expectEqual(@as(i64, 95), m.px);
    try std.testing.expectEqual(@as(i64, 0), m.extra[0]);
    try std.testing.expectEqual(@as(i64, -42), m.extra[1]);
    try std.testing.expectEqual(@as(i64, 2), m.extra[2]);
    try std.testing.expectEqual(@as(i64, 2), m.extra[3]);
    try std.testing.expectEqual(@as(i64, 2), m.extra[4]);
    try std.testing.expectEqual(@as(u32, 1000), m.multiplier);
}

test "parse negative position" {
    const m = parse("\x1b[>3:103;1;5;30:1;83;1;1;4:40000M").event.event.mouse;
    try std.testing.expectEqual(@as(i64, -30), m.px);
    try std.testing.expectEqual(@as(u32, 1), m.buttons);
}

test "parse incomplete and foreign sequences" {
    try std.testing.expect(parse("\x1b[>4:113;10;5") == .incomplete);
    try std.testing.expect(parse("\x1b[>1;2c") == .none);
    try std.testing.expect(parse("\x1b[A") == .none);
    try std.testing.expect(parse("\x1b]2254;a=q:n=4") == .incomplete);
    try std.testing.expect(parse("\x1b]2254;a=q:n=4\x1b") == .incomplete);
}

test "parse smooth scroll replies" {
    const seq = "\x1b]2254;a=q:n=4\x1b\\";
    const plain = parse(seq ++ "\x1b[c").event;
    try std.testing.expectEqual(seq.len, plain.n);
    try std.testing.expectEqual(@as(u32, 4), plain.event.smooth_scroll.n);
    const feature = parse("\x1b]2254;a=q:e=s:P=0\x07").event.event.smooth_scroll;
    try std.testing.expectEqual(@as(u8, 's'), feature.e);
    try std.testing.expect(feature.has_P);
}

test "parse mode report" {
    const r = parse("\x1b[?5523;2$y").event;
    try std.testing.expectEqual(@as(usize, 11), r.n);
    try std.testing.expectEqual(@as(u32, 2), r.event.mode_report.value);
}
