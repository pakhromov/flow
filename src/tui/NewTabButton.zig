//! The button in the top right corner that opens a new tab, a new file, drawn
//! as the menu button. Shown with `new_tab_button right_edge` in the tab
//! style, status.tabs.style.config, with its `new_tab_icon`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Plane = @import("renderer").Plane;
const command = @import("command");

const Widget = @import("Widget.zig");
const Button = @import("Button.zig");
const MenuButton = @import("MenuButton.zig");

normal: ?MenuButton.NormalStyle,

pub const ButtonType = Button.Options(@This()).ButtonType;

pub const default_icon = "\u{f0415}";

/// `icon` between spaces, as the menu button's label
pub fn create(allocator: Allocator, parent: Plane, icon: []const u8, normal: ?MenuButton.NormalStyle) error{OutOfMemory}!Widget {
    const label = try std.fmt.allocPrint(allocator, " {s} ", .{icon});
    defer allocator.free(label);
    return Button.create_widget(@This(), allocator, parent, .{
        .ctx = .{ .normal = normal },
        .label = label,
        .on_click = on_click,
        .on_layout = layout,
        .on_render = render,
    });
}

fn on_click(_: *@This(), _: *ButtonType, _: Widget.Pos) void {
    command.executeName("create_new_file", .empty()) catch |e| std.log.err("new tab: {t}", .{e});
}

pub fn layout(_: *@This(), btn: *ButtonType) Widget.Layout {
    return .{ .static = btn.plane.egc_chunk_width(btn.opts.label, 0, 1) };
}

/// The columns of the button with its label
pub fn width_of(btn_widget: Widget) usize {
    const btn = btn_widget.dynamic_cast(ButtonType) orelse return 0;
    return btn.plane.egc_chunk_width(btn.opts.label, 0, 1);
}

pub fn render(self: *@This(), btn: *ButtonType, theme: *const Widget.Theme) bool {
    const normal = if (self.normal) |n| n.get(n.ctx, theme) else theme.tab_inactive;
    return MenuButton.render_button(btn, theme, normal);
}
