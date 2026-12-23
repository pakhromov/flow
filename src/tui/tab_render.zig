const Plane = @import("renderer").Plane;

const Widget = @import("Widget.zig");
const Tabs = @import("status/tabs.zig");

const Style = Tabs.Style;
const put_glyph = Tabs.put_glyph;

pub const State = struct {
    hover: bool = false,
    active: bool = false,
    focused: bool = true,
    dragging: bool = false,
};

pub const Indicator = enum {
    clean,
    dirty,
    changed_on_disk,
    deleted_on_disk,
    alt_screen,
    activity,
    bell,
    busy,
    blocked,
    exited,
    exited_error,
};

pub const Glyph = struct {
    glyph: []const u8,
    fg: ?Tabs.colors,
    transparent: bool,
};

pub fn indicator_glyph(s: *const Style, indicator: Indicator) Glyph {
    return switch (indicator) {
        inline else => |tag| .{
            .glyph = @field(s, @tagName(tag) ++ "_indicator"),
            .fg = @field(s, @tagName(tag) ++ "_indicator_fg"),
            .transparent = @field(s, @tagName(tag) ++ "_indicator_fg_transparent"),
        },
    };
}

pub const Content = struct {
    icon: []const u8 = "",
    icon_color: ?u24 = null,
    label: []const u8,
    indicator: Indicator = .clean,
    hover_action: enum { close, save } = .close,
    /// the indicator, and the close or save icon on hover, see
    /// Style.show_indicators: without them no column, gap or click target
    slot: bool = true,
    /// the left and right separators of the tab, see Style.tab_mode and
    /// Style.first_tab_left_separator
    left_cap: bool = true,
    right_cap: bool = true,
    /// columns left free at the start, for a shared separator the tab draws there
    left_space: usize = 0,
    /// all of the tab in the colors of its mode, see Style.tab_mode "shared"
    own_fill: bool = false,
};

pub const Hit = struct {
    close_pos: ?i32 = null,
    save_pos: ?i32 = null,
};

const Mode = enum { selected, active, inactive, unfocused_active, unfocused_inactive };

/// the colors of a tab in a state that has its own, see Style.dirty_fg
const StateColors = struct { fg: ?Tabs.colors = null, bg: ?Tabs.colors = null };

pub fn render(plane: *Plane, s: *const Style, theme: *const Widget.Theme, state: State, c: Content) Hit {
    const mode: Mode = if (state.hover or state.dragging)
        .selected
    else if (state.active)
        if (state.focused) .active else .unfocused_active
    else if (state.focused) .inactive else .unfocused_inactive;

    plane.set_base_style(theme.editor);
    plane.erase();
    plane.home();
    fill(plane, s.inactive_fg, s.inactive_bg, theme);
    if (c.own_fill) switch (mode) {
        .selected => fill(plane, s.selected_fg, s.selected_bg, theme),
        .active => fill(plane, s.active_fg, s.active_bg, theme),
        .inactive => {},
        .unfocused_active => fill(plane, s.unfocused_active_fg, s.unfocused_active_bg, theme),
        .unfocused_inactive => fill(plane, s.unfocused_inactive_fg, s.unfocused_inactive_bg, theme),
    } else switch (mode) {
        .selected => if (state.active) fill(plane, s.selected_fg, s.selected_bg, theme),
        .active, .unfocused_active => fill(plane, s.active_fg, s.active_bg, theme),
        .inactive, .unfocused_inactive => {},
    }
    // the colors of the state of the buffer go over those of the mode
    const state_colors: StateColors = switch (c.indicator) {
        .dirty => .{ .fg = s.dirty_fg, .bg = s.dirty_bg },
        .changed_on_disk => .{ .fg = s.changed_on_disk_fg, .bg = s.changed_on_disk_bg },
        .deleted_on_disk => .{ .fg = s.deleted_on_disk_fg, .bg = s.deleted_on_disk_bg },
        else => .{},
    };
    if (state_colors.bg) |bg| fill(plane, state_colors.fg orelse s.inactive_fg, bg, theme);
    plane.cursor_move_yx(0, @intCast(c.left_space));
    const corner_bg: Tabs.GlyphBackground = if (state.dragging) .transparent else .normal;
    const hover = state.hover and !state.dragging;
    return switch (mode) {
        inline else => |m| render_mode(m, plane, s, theme, corner_bg, hover, state_colors, c),
    };
}

/// Width of everything except the icon and label
pub fn chrome_width(plane: Plane, s: *const Style, active: bool, indicator_width: usize) usize {
    const len_padding = plane.egc_chunk_width(s.padding, 0, 1) * (s.padding_left + s.padding_right);
    const len_indicator = indicator_width + 1; // +1 for the leading space
    return len_padding + len_indicator + if (active)
        plane.egc_chunk_width(s.active_left, 0, 1) +
            plane.egc_chunk_width(s.active_right, 0, 1)
    else
        plane.egc_chunk_width(s.inactive_left, 0, 1) +
            plane.egc_chunk_width(s.inactive_right, 0, 1);
}

fn fill(plane: *Plane, fg: Tabs.colors, bg: Tabs.colors, theme: *const Widget.Theme) void {
    plane.set_style(.{ .fg = fg.from_theme(theme), .bg = bg.from_theme(theme) });
    plane.fill(" ");
    plane.home();
}

fn render_mode(
    comptime mode: Mode,
    plane: *Plane,
    s: *const Style,
    theme: *const Widget.Theme,
    corner_bg: Tabs.GlyphBackground,
    hover: bool,
    state_colors: StateColors,
    c: Content,
) Hit {
    const p = @tagName(mode);
    // a separator drawn in the color of the tab, its shape in the glyph or
    // around it, takes the color of the state with it
    const mode_bg: Tabs.colors = @field(s, p ++ "_bg");
    const left_fg: Tabs.colors = @field(s, p ++ "_left_fg");
    const left_bg: Tabs.colors = @field(s, p ++ "_left_bg");
    const right_fg: Tabs.colors = @field(s, p ++ "_right_fg");
    const right_bg: Tabs.colors = @field(s, p ++ "_right_bg");
    plane.set_style(.{
        .fg = (if (left_fg == mode_bg) state_colors.bg orelse left_fg else left_fg).from_theme(theme),
        .bg = (if (left_bg == mode_bg) state_colors.bg orelse left_bg else left_bg).from_theme(theme),
    });
    if (c.left_cap) put_glyph(plane, @field(s, p ++ "_left"), @field(s, p ++ "_left_fg_transparent"), corner_bg);

    const fg = (state_colors.fg orelse @field(s, p ++ "_fg")).from_theme(theme);
    plane.set_base_style(.{ .fg = theme.editor.fg, .bg = (state_colors.bg orelse mode_bg).from_theme(theme) });
    plane.set_style(.{ .fg = fg });
    const hit = render_content(plane, s, theme, hover, fg, c);

    plane.set_base_style(theme.editor);
    plane.set_style(.{
        .fg = (if (right_fg == mode_bg) state_colors.bg orelse right_fg else right_fg).from_theme(theme),
        .bg = (if (right_bg == mode_bg) state_colors.bg orelse right_bg else right_bg).from_theme(theme),
    });
    if (c.right_cap) put_glyph(plane, @field(s, p ++ "_right"), @field(s, p ++ "_right_fg_transparent"), corner_bg);
    return hit;
}

fn render_content(plane: *Plane, s: *const Style, theme: *const Widget.Theme, hover: bool, fg: ?Widget.Theme.Color, c: Content) Hit {
    var hit: Hit = .{};
    render_padding(plane, s, .left);
    if (c.icon.len > 0) {
        if (c.icon_color) |color|
            plane.set_style(.{ .fg = .{ .color = color } });
        _ = plane.putstr(c.icon) catch {};
        if (c.icon_color) |_|
            plane.set_style(.{ .fg = fg });
        // the second cell of the icon
        _ = plane.putstr(" ") catch {};
        _ = plane.putstr(s.padding_center) catch {};
    }
    _ = plane.putstr(c.label) catch {};
    if (c.slot) render_slot(plane, s, theme, hover, c, &hit);
    plane.set_style(.{ .fg = fg });
    render_padding(plane, s, .right);
    return hit;
}

fn render_slot(plane: *Plane, s: *const Style, theme: *const Widget.Theme, hover: bool, c: Content, hit: *Hit) void {
    _ = plane.putstr(" ") catch {};
    if (hover) switch (c.hover_action) {
        .save => {
            if (s.save_icon_fg) |color|
                plane.set_style(.{ .fg = color.from_theme(theme) });
            hit.save_pos = plane.cursor_x();
            put_glyph(plane, s.save_icon, s.save_icon_fg_transparent, .normal);
        },
        .close => {
            plane.set_style(.{ .fg = s.close_icon_fg.from_theme(theme) });
            hit.close_pos = plane.cursor_x();
            put_glyph(plane, s.close_icon, s.close_icon_fg_transparent, .normal);
        },
    } else {
        const indicator = indicator_glyph(s, c.indicator);
        if (indicator.fg) |color|
            plane.set_style(.{ .fg = color.from_theme(theme) });
        put_glyph(plane, indicator.glyph, indicator.transparent, .normal);
    }
}

fn render_padding(plane: *Plane, s: *const Style, side: enum { left, right }) void {
    var padding: usize = switch (side) {
        .left => s.padding_left,
        .right => s.padding_right,
    };
    const old_fgt = plane.style.glyph_alpha_from_bg;
    defer plane.style.glyph_alpha_from_bg = old_fgt;
    plane.style.glyph_alpha_from_bg = s.padding_fg_transparent;
    while (padding > 0) : (padding -= 1) _ = plane.putstr(s.padding) catch {};
}
