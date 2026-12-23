const std = @import("std");
const builtin = @import("builtin");
const cbor = @import("cbor");
const tp = @import("thespian");
const root = @import("soft_root").root;

const EventHandler = @import("EventHandler");
const Plane = @import("renderer").Plane;
const styles = @import("renderer").styles;
const Buffer = @import("Buffer");
const input = @import("input");
const MouseEvent = @import("MouseEvent");
const command = @import("command");

const tui = @import("../tui.zig");
const Widget = @import("../Widget.zig");
const WidgetList = @import("../WidgetList.zig");
const WidgetScrollBox = @import("../WidgetScrollBox.zig");
const Button = @import("../Button.zig");
const MenuButton = @import("../MenuButton.zig");
const NewTabButton = @import("../NewTabButton.zig");
const main_menu = @import("../menu/Main.zig");
const Menu = @import("../Menu.zig");
const tab_render = @import("../tab_render.zig");

const @"style.config" = struct {
    default_minimum_tabs_shown: usize = 1,

    padding: []const u8 = "\u{00A0}", // nbsp
    padding_fg_transparent: bool = true,
    padding_left: usize = 2,
    padding_right: usize = 1,
    /// between the file type icon, which takes two cells, and the label
    padding_center: []const u8 = "",

    clean_indicator: []const u8 = " ",
    clean_indicator_fg: ?colors = null,
    clean_indicator_fg_transparent: bool = false,
    dirty_indicator: []const u8 = "",
    dirty_indicator_fg: ?colors = null,
    dirty_indicator_fg_transparent: bool = false,
    changed_on_disk_indicator: []const u8 = "󰳻",
    changed_on_disk_indicator_fg: ?colors = null,
    changed_on_disk_indicator_fg_transparent: bool = false,
    deleted_on_disk_indicator: []const u8 = "󱂥",
    deleted_on_disk_indicator_fg: ?colors = null,
    deleted_on_disk_indicator_fg_transparent: bool = false,
    alt_screen_indicator: []const u8 = "󰣆",
    alt_screen_indicator_fg: ?colors = null,
    alt_screen_indicator_fg_transparent: bool = false,
    activity_indicator: []const u8 = "•",
    activity_indicator_fg: ?colors = null,
    activity_indicator_fg_transparent: bool = false,
    bell_indicator: []const u8 = "󰂚",
    bell_indicator_fg: ?colors = .Warning,
    bell_indicator_fg_transparent: bool = false,
    busy_indicator: []const u8 = "",
    busy_indicator_fg: ?colors = .Information,
    busy_indicator_fg_transparent: bool = false,
    blocked_indicator: []const u8 = "󰀨",
    blocked_indicator_fg: ?colors = .Warning,
    blocked_indicator_fg_transparent: bool = false,
    exited_indicator: []const u8 = "✓",
    exited_indicator_fg: ?colors = .Information,
    exited_indicator_fg_transparent: bool = false,
    exited_error_indicator: []const u8 = "",
    exited_error_indicator_fg: ?colors = .Error,
    exited_error_indicator_fg_transparent: bool = false,
    close_icon: []const u8 = "󰅖",
    close_icon_fg: colors = .Error,
    close_icon_fg_transparent: bool = false,
    save_icon: []const u8 = "󰆓",
    save_icon_fg: ?colors = null,
    save_icon_fg_transparent: bool = false,

    /// the colors of a tab with unsaved changes, changed on disk or deleted
    /// on disk, over those of an active, selected or unfocused tab, null to
    /// keep them
    dirty_fg: ?colors = null,
    dirty_bg: ?colors = null,
    changed_on_disk_fg: ?colors = null,
    changed_on_disk_bg: ?colors = null,
    deleted_on_disk_fg: ?colors = null,
    deleted_on_disk_bg: ?colors = null,
    clipping_fade_cells: usize = 5,

    /// where the button that opens a new tab goes: after the last tab of
    /// every split, drawn as a selected tab, or in the right corner of the
    /// tab bar, drawn as the menu button
    new_tab_button: NewTabButtonPlacement = .right_edge,
    new_tab_icon: []const u8 = NewTabButton.default_icon,

    /// how tabs are separated: "caps", the left and right separators of
    /// every tab with the spacer between them, or "shared", one separator
    /// between two tabs, see shared_left
    tab_mode: TabMode = .caps,
    /// a separator left of the first tab of every split, in both modes
    first_tab_left_separator: bool = false,
    /// the indicator, and the close or save icon on hover, in both modes;
    /// false for none of them, whatever their settings
    show_indicators: bool = true,
    /// shared: between tabs of different backgrounds, in the background of
    /// the tab before it on that of the tab after it
    shared_left: []const u8 = "\u{e0b0}",
    /// shared: instead of shared_left before the active or hovered tab, in
    /// its background on that of the tab before it; "" for shared_left there
    shared_right: []const u8 = "\u{e0d7}",
    /// shared: between tabs of the same background, and after the last tab
    shared_spacer: []const u8 = "\u{e0b1}",
    /// shared: the color of shared_spacer, unfocused_spacer_fg in unfocused splits
    shared_spacer_fg: colors = .inactive_fg,
    /// shared: the tab that the separator between two tabs is part of, hovered
    /// and clicked with it: the one on its left, on its right, or none; the
    /// one after the last tab is always part of it
    shared_spacer_part_of: SharedSpacerPartOf = .none,

    spacer: []const u8 = "|",
    spacer_fg: colors = .active_bg,
    spacer_fg_transparent: bool = true,
    spacer_bg: colors = .bar_bg,
    unfocused_spacer_fg: colors = .unfocused_active_bg,
    unfocused_spacer_bg: colors = .bar_bg,

    bar_fg: colors = .bar_fg,
    bar_bg: colors = .bar_bg,
    unfocused_bar_fg: colors = .bar_fg,
    unfocused_bar_bg: colors = .bar_bg,

    active_fg: colors = .active_fg,
    active_bg: colors = .active_bg,
    active_left: []const u8 = "🭅",
    active_left_fg: colors = .active_bg,
    active_left_fg_transparent: bool = true,
    active_left_bg: colors = .bar_bg,
    active_right: []const u8 = "🭐",
    active_right_fg: colors = .active_bg,
    active_right_fg_transparent: bool = true,
    active_right_bg: colors = .bar_bg,

    inactive_fg: colors = .inactive_fg,
    inactive_bg: colors = .inactive_bg,
    inactive_left: []const u8 = "🭅",
    inactive_left_fg: colors = .inactive_bg,
    inactive_left_fg_transparent: bool = true,
    inactive_left_bg: colors = .bar_bg,
    inactive_right: []const u8 = "🭐",
    inactive_right_fg: colors = .inactive_bg,
    inactive_right_fg_transparent: bool = true,
    inactive_right_bg: colors = .bar_bg,

    selected_fg: colors = .active_fg,
    selected_bg: colors = .active_bg,
    selected_left: []const u8 = "🭅",
    selected_left_fg: colors = .active_bg,
    selected_left_fg_transparent: bool = true,
    selected_left_bg: colors = .bar_bg,
    selected_right: []const u8 = "🭐",
    selected_right_fg: colors = .active_bg,
    selected_right_fg_transparent: bool = true,
    selected_right_bg: colors = .bar_bg,

    unfocused_active_fg: colors = .unfocused_active_fg,
    unfocused_active_bg: colors = .unfocused_active_bg,
    unfocused_active_left: []const u8 = "🭅",
    unfocused_active_left_fg: colors = .unfocused_active_bg,
    unfocused_active_left_fg_transparent: bool = true,
    unfocused_active_left_bg: colors = .bar_bg,
    unfocused_active_right: []const u8 = "🭐",
    unfocused_active_right_fg: colors = .unfocused_active_bg,
    unfocused_active_right_fg_transparent: bool = true,
    unfocused_active_right_bg: colors = .bar_bg,

    unfocused_inactive_fg: colors = .unfocused_inactive_fg,
    unfocused_inactive_bg: colors = .unfocused_inactive_bg,
    unfocused_inactive_left: []const u8 = "🭅",
    unfocused_inactive_left_fg: colors = .unfocused_inactive_bg,
    unfocused_inactive_left_fg_transparent: bool = true,
    unfocused_inactive_left_bg: colors = .bar_bg,
    unfocused_inactive_right: []const u8 = "🭐",
    unfocused_inactive_right_fg: colors = .unfocused_inactive_bg,
    unfocused_inactive_right_fg_transparent: bool = true,
    unfocused_inactive_right_bg: colors = .bar_bg,

    file_type_icon: bool = true,

    include_files: []const u8 = "",
};
pub const Style = @"style.config";

pub const NewTabButtonPlacement = enum { after_last_tab, right_edge, none };

pub const TabMode = enum { caps, shared };

pub const SharedSpacerPartOf = enum { left, right, none };

pub fn create(allocator: std.mem.Allocator, parent: Plane, event_handler: ?EventHandler, arg: ?[]const u8) @import("widget.zig").CreateError!Widget {
    const min_tabs = if (arg) |str_size| std.fmt.parseInt(usize, str_size, 10) catch null else null;
    const self = try allocator.create(TabBar);
    errdefer allocator.destroy(self);
    self.* = try TabBar.init(allocator, parent, event_handler, min_tabs);
    errdefer {
        root.free_config(allocator, self.tab_style_bufs);
        self.splits_list_widget.deinit(allocator);
    }
    self.menu_button = try MenuButton.create(allocator, self.splits_list.plane, &main_menu.menu, .{
        .ctx = self,
        .get = TabBar.menu_button_style,
    });
    errdefer self.menu_button.deinit(allocator);
    self.new_tab_button = try NewTabButton.create(allocator, self.splits_list.plane, self.tab_style.new_tab_icon, .{
        .ctx = self,
        .get = TabBar.new_tab_button_style,
    });
    self.splits_list.ctx = self;
    self.splits_list.prepare_resize = TabBar.prepare_splits_resize;
    return Widget.to(self);
}

/// Where a tab or the new tab button is in its split, and the shared
/// separators it draws in its own width, see Style.shared_spacer_part_of
const OwnBoundaries = struct {
    /// the first one of its split, see Style.first_tab_left_separator
    first: bool = false,
    /// the separator on its left, after the bar when first
    left: bool = false,
    /// the separator on its right, before the bar when last
    right: bool = false,
    last: bool = false,
    /// where it is in the widgets of its split, for the ones beside it
    index: usize = 0,
};

/// The tab or the bar on one side of a shared boundary
const BoundarySide = struct {
    bg: colors,
    stands_out: bool = false,
    bar: bool = false,
};

pub const TabBar = struct {
    allocator: std.mem.Allocator,
    plane: Plane,
    splits_list: *WidgetList,
    splits_list_widget: Widget,
    menu_button: Widget,
    /// in the top right corner, the menu button left of it when that is right
    new_tab_button: Widget,
    event_handler: ?EventHandler,
    tabs: []TabBarTab = &[_]TabBarTab{},
    active_focused_buffer_ref: ?Buffer.Ref = null,
    minimum_tabs_shown: usize,
    place_next: Placement = .atend,
    /// the tab being dragged, which is dropped where editor_drop is on release
    dragging_ref: ?Buffer.Ref = null,
    /// the tab clicked to show it, until it is, see scroll_active_into_view
    clicked_ref: ?Buffer.Ref = null,
    /// the shown buffer of the tab being dragged that moved to another split:
    /// it is shown there when the drag ends, as opening it there while dragging
    /// would end the drag
    drag_moved_shown: ?Buffer.Ref = null,
    /// where in the splits the tab being dragged would be dropped
    editor_drop: ?@import("../mainview.zig").SplitDrop = null,
    /// what scrolling the tab bar of the split scroll_rest_view by pixels left
    /// of a whole cell
    scroll_rest_px: f32 = 0,
    scroll_rest_view: usize = 0,
    /// the color the drop indicator is painted in, to paint it again only
    /// when it changes
    drop_indicator_color: ?Widget.Theme.Color = null,

    tab_style: Style,
    tab_style_bufs: ?*std.heap.ArenaAllocator,

    const Self = @This();

    const Placement = union(enum) {
        atend,
        before: usize,
        after: usize,
    };

    const TabBarTab = struct {
        buffer_ref: Buffer.Ref,
        widget: Widget,
        view: ?usize,
    };

    fn destroy_tab_widget(self: *Self, widget: Widget) void {
        for (self.splits_list.widgets.items) |*split_widget| if (split_of(split_widget.widget)) |split| {
            _ = split.detach(widget);
        };
        widget.deinit(self.allocator);
    }

    fn split_of(w: Widget) ?*WidgetList {
        const scroll = w.dynamic_cast(WidgetScrollBox) orelse return null;
        const inner = scroll.inner orelse return null;
        return inner.dynamic_cast(WidgetList);
    }

    fn scroll_at(self: *const Self, view: usize) ?*WidgetScrollBox {
        if (view >= self.splits_list.widgets.items.len) return null;
        return self.splits_list.widgets.items[view].widget.dynamic_cast(WidgetScrollBox);
    }

    fn split_at(self: *const Self, view: usize) ?*WidgetList {
        if (view >= self.splits_list.widgets.items.len) return null;
        return split_of(self.splits_list.widgets.items[view].widget);
    }

    fn fit_splits(self: *Self, views: usize) !void {
        while (self.splits_list.widgets.items.len > views) {
            const scroll_widget = self.splits_list.pop() orelse break;
            if (split_of(scroll_widget)) |split|
                while (split.pop()) |widget| if (widget.dynamic_cast(Tab.ButtonType) == null)
                    widget.deinit(self.allocator);
            scroll_widget.deinit(self.allocator);
        }
        while (self.splits_list.widgets.items.len < views) {
            const scroll = try WidgetScrollBox.create(self.allocator, self.splits_list.plane, .{ .name = "split_scroll" });
            {
                errdefer scroll.deinit(self.allocator);
                try self.splits_list.add(scroll.widget());
            }
            const split = try WidgetList.createH(self.allocator, scroll.inner_plane(), "split", .dynamic);
            split.render_decoration = null;
            scroll.set(split.widget());
        }
    }

    fn init(allocator: std.mem.Allocator, parent: Plane, event_handler: ?EventHandler, min_tabs: ?usize) !Self {
        const tab_style, const tab_style_bufs = root.read_config(Style, allocator);
        errdefer root.free_config(allocator, tab_style_bufs);
        var w = try WidgetList.createH(allocator, parent, "tabs", .dynamic);
        errdefer w.deinit(allocator);
        w.render_decoration = null;
        return .{
            .allocator = allocator,
            .plane = w.plane,
            .splits_list = w,
            .splits_list_widget = w.widget(),
            .menu_button = undefined,
            .new_tab_button = undefined,
            .event_handler = event_handler,
            .tab_style = tab_style,
            .tab_style_bufs = tab_style_bufs,
            .minimum_tabs_shown = min_tabs orelse tab_style.default_minimum_tabs_shown,
        };
    }

    fn prepare_splits_resize(ctx: ?*anyopaque, splits_list: *WidgetList, box: Widget.Box) Widget.Box {
        const self: *Self = @ptrCast(@alignCast(ctx.?));
        const show_menu = tui.config().show_menu;
        // the new tab button in the corner, the menu button left of it
        const new_tab_w: usize = if (self.tab_style.new_tab_button == .right_edge) @min(NewTabButton.width_of(self.new_tab_button), box.w) else 0;
        var new_tab_box = box;
        new_tab_box.w = new_tab_w;
        new_tab_box.frame = .{};
        new_tab_box.x = box.x + box.w - new_tab_w;
        self.new_tab_button.resize(new_tab_box);
        const button_w: usize = switch (show_menu) {
            .left, .right => @min(MenuButton.width, box.w - new_tab_w),
            .bar, .none => 0,
        };
        var button_box = box;
        button_box.w = button_w;
        button_box.frame = .{};
        if (show_menu == .right) button_box.x = box.x + box.w - new_tab_w - button_w;
        self.menu_button.resize(button_box);

        const items = splits_list.widgets.items;
        const right_w = new_tab_w + if (show_menu == .right) button_w else 0;
        for (items, 0..) |*w, idx| if (w.widget.dynamic_cast(WidgetScrollBox)) |scroll| {
            scroll.inset = .{
                .head = if (show_menu == .left and idx == 0) button_w else 0,
                .tail = if (idx == items.len - 1) right_w else 0,
            };
        };
        return box;
    }

    pub fn deinit(self: *Self, allocator: std.mem.Allocator) void {
        root.free_config(self.allocator, self.tab_style_bufs);
        for (self.tabs) |tab| self.destroy_tab_widget(tab.widget);
        self.allocator.free(self.tabs);
        self.menu_button.deinit(allocator);
        self.new_tab_button.deinit(allocator);
        self.splits_list_widget.deinit(allocator);
        allocator.destroy(self);
    }

    pub fn layout(self: *Self) Widget.Layout {
        return if (self.tabs.len >= self.minimum_tabs_shown)
            self.splits_list_widget.layout()
        else
            .{ .static = 0 };
    }

    pub fn update(self: *Self) void {
        self.end_interrupted_drag();
        const drag_source, _ = tui.get_drag_source();
        const tab_update = self.update_tabs(drag_source) catch true;
        self.splits_list_widget.resize(Widget.Box.from(self.plane));
        self.splits_list_widget.update();
        self.scroll_active_into_view();
        if (!tab_update) return;
        tui.refresh_hover(@src());
    }

    /// A drag of a tab goes on only while the tab is the drag source: a drag
    /// that ended without its release reaching the tab bar, or whose drag
    /// context was reset, as by navigating, is finished here
    fn end_interrupted_drag(self: *Self) void {
        const drag_source, _ = tui.get_drag_source();
        var dragging = false;
        for (self.tabs) |*tab| if (tab.widget.dynamic_cast(Tab.ButtonType)) |btn| if (btn.drag_pos) |_| {
            if (drag_source) |source| if (source.ptr == tab.widget.ptr) {
                dragging = true;
                continue;
            };
            btn.drag_pos = null;
            btn.drag_pos_offset = null;
            btn.drag_anchor = null;
            btn.drag_anchor_offset = null;
            btn.left_press = null;
            tui.need_render(@src());
        };
        if (dragging or self.dragging_ref == null) return;
        self.dragging_ref = null;
        self.editor_drop = null;
        self.show_drag_moved();
    }

    fn drag_scroll(self: *Self, coord: MouseEvent.Coord) void {
        for (self.splits_list.widgets.items) |*w|
            if (w.widget.dynamic_cast(WidgetScrollBox)) |scroll|
                if (scroll.is_drag_scrolling()) return scroll.drag_scroll(coord);
        for (self.splits_list.widgets.items) |*w|
            if (w.widget.dynamic_cast(WidgetScrollBox)) |scroll|
                if (scroll.region().contains(coord.x, coord.y)) return scroll.drag_scroll(coord);
    }

    fn scroll_active_into_view(self: *Self) void {
        const mv = tui.mainview() orelse return;
        const buffer_manager = tui.get_buffer_manager() orelse return;
        for (self.tabs) |*tab| {
            // a dragged tab is shown in its split until it is dropped, its tab
            // bar would follow both it and the tab shown there, undoing scrolls
            if (self.dragging_ref == tab.buffer_ref) continue;
            const buffer = buffer_manager.buffer_from_ref(tab.buffer_ref) orelse continue;
            if (mv.get_editor_for_buffer(buffer) == null) continue;
            const view = tab.view orelse 0;
            const scroll = self.scroll_at(view) orelse continue;
            // the tab and its separators in the opaque part of the tab bar,
            // the tabs beside it from where it fades out
            const fade = self.tab_style.clipping_fade_cells;
            const before, const after = self.separator_widths(view, tab.widget);
            scroll.follow_margin = .{ .head = fade + before, .tail = fade + after };
            // a clicked tab as fast as a wheel click after a pause, one shown
            // in any other way in the time of it, however far it is
            const token = @backingInt(tab.buffer_ref);
            const clicked = self.clicked_ref == tab.buffer_ref;
            if (clicked) self.clicked_ref = null;
            const cell_w: f64 = @floatFromInt(@max(1, self.plane.cell_x()));
            const max_lag_s: f64 = @as(f64, @floatFromInt(@max(1, tui.config().animation_max_lag))) / std.time.ms_per_s;
            const click_speed = cell_w * tab_scroll_step_cells / max_lag_s;
            const revealing = token == scroll.follow_token and scroll.scroll_px != scroll.scroll_dest_px;
            scroll.follow_speed = if (clicked)
                .{ .fixed = click_speed }
            else if (revealing)
                // the tab moved while it is being revealed, on at the speed it
                // goes, which is next to none when it had only a little to go
                .{ .fixed = @max(scroll.animation_speed, click_speed) }
            else
                .{ .duration = max_lag_s };
            scroll.follow(token, tab.widget);
        }
    }

    /// The columns of the separators before and after the tab `w` in split
    /// `view` that are not part of it: the spacers, or the shared separators
    /// of no tab, or of the tabs beside it, see Style.shared_spacer_part_of
    fn separator_widths(self: *const Self, view: usize, w: Widget) struct { usize, usize } {
        const split = self.split_at(view) orelse return .{ 0, 0 };
        const items = split.widgets.items;
        const idx = for (items, 0..) |item, i| {
            if (item.widget.ptr == w.ptr) break i;
        } else return .{ 0, 0 };
        const before = if (idx > 0) self.separator_width(items[idx - 1].widget, .right) else 0;
        const after = if (idx + 1 < items.len) self.separator_width(items[idx + 1].widget, .left) else 0;
        return .{ before, after };
    }

    /// The columns of the separator `w` is, or of the one on its `side`
    /// that it draws: none for the drop target and the rest
    fn separator_width(self: *const Self, w: Widget, side: enum { left, right }) usize {
        if (w.dynamic_cast(spacer)) |sp| return sp.plane.dim_x();
        const boundaries: OwnBoundaries = if (w.dynamic_cast(Tab.ButtonType)) |btn|
            btn.opts.ctx.boundaries
        else if (w.dynamic_cast(new_tab.ButtonType)) |btn|
            btn.opts.ctx.boundaries
        else
            return 0;
        const own = switch (side) {
            .left => boundaries.left,
            .right => boundaries.right,
        };
        return if (own) self.boundary_width(w.plane.*) else 0;
    }

    pub fn render(self: *Self, theme: *const Widget.Theme) bool {
        self.render_drop_indicator(theme);
        self.plane.set_base_style(theme.editor);
        self.plane.erase();
        self.plane.home();
        self.plane.set_style(.{
            .fg = self.tab_style.bar_fg.from_theme(theme),
            .bg = self.tab_style.bar_bg.from_theme(theme),
        });
        self.plane.fill(" ");
        self.plane.home();
        for (self.splits_list.widgets.items, 0..) |*w, view|
            if (w.widget.dynamic_cast(WidgetScrollBox)) |scroll| {
                scroll.fade_cells = @intCast(self.tab_style.clipping_fade_cells);
                scroll.fade_color = self.bar_bg(view).from_theme(theme);
            };
        const more = self.splits_list_widget.render(theme);
        const menu_more = self.menu_button.render(theme);
        return self.new_tab_button.render(theme) or menu_more or more;
    }

    fn menu_button_style(ctx: ?*anyopaque, theme: *const Widget.Theme) Widget.Theme.Style {
        const self: *Self = @ptrCast(@alignCast(ctx.?));
        const views = self.splits_list.widgets.items.len;
        const view = if (tui.config().show_menu == .right and views > 0) views - 1 else 0;
        return .{
            .fg = self.bar_fg(view).from_theme(theme),
            .bg = self.bar_bg(view).from_theme(theme),
        };
    }

    /// as the menu button on the right, at the end of the last split
    fn new_tab_button_style(ctx: ?*anyopaque, theme: *const Widget.Theme) Widget.Theme.Style {
        const self: *Self = @ptrCast(@alignCast(ctx.?));
        const views = self.splits_list.widgets.items.len;
        const view = if (views > 0) views - 1 else 0;
        return .{
            .fg = self.bar_fg(view).from_theme(theme),
            .bg = self.bar_bg(view).from_theme(theme),
        };
    }

    fn bar_fg(self: *const Self, view: usize) colors {
        return if (is_active_view(view)) self.tab_style.bar_fg else self.tab_style.unfocused_bar_fg;
    }

    fn bar_bg(self: *const Self, view: usize) colors {
        return if (is_active_view(view)) self.tab_style.bar_bg else self.tab_style.unfocused_bar_bg;
    }

    pub fn receive(self: *Self, _: tp.pid_ref, m: tp.message) error{Exit}!bool {
        var buffer_ref: Buffer.Ref = undefined;
        var tab_idx: usize = 0;
        if (try m.match(.{"next_tab"})) {
            self.select_next_tab();
        } else if (try m.match(.{"previous_tab"})) {
            self.select_previous_tab();
        } else if (try m.match(.{ "goto_tab", tp.extract(&tab_idx) })) {
            self.select_tab_index(tab_idx);
        } else if (try m.match(.{"goto_last_tab"})) {
            self.select_last_tab();
        } else if (try m.match(.{"move_tab_next"})) {
            self.move_tab_next();
        } else if (try m.match(.{"move_tab_previous"})) {
            self.move_tab_previous();
        } else if (try m.match(.{"move_tab_next_split"})) {
            self.move_tab_next_split();
        } else if (try m.match(.{"move_tab_previous_split"})) {
            self.move_tab_previous_split();
        } else if (try m.match(.{ "place_next_tab", "after", tp.extract(&buffer_ref) })) {
            self.place_next_tab(.after, buffer_ref);
        } else if (try m.match(.{ "place_next_tab", "before", tp.extract(&buffer_ref) })) {
            self.place_next_tab(.before, buffer_ref);
        } else if (try m.match(.{ "place_next_tab", "atend" })) {
            self.place_next = .atend;
        } else if (try m.match(.{ "E", "open", tp.more })) {
            self.refresh_active_buffer();
            self.resize_if_visibility_changed();
        } else if (try m.match(.{ "E", "close" })) {
            self.refresh_active_buffer();
            self.resize_if_visibility_changed();
        } else if (try m.match(.{"splits_updated"})) {
            self.refresh_active_buffer();
            const drag_source, _ = tui.get_drag_source();
            self.update_tab_widgets(drag_source) catch {};
        }
        return false;
    }

    fn refresh_active_buffer(self: *Self) void {
        const mv = tui.mainview() orelse @panic("tabs no main view");
        const buffer = mv.get_active_buffer();
        self.active_focused_buffer_ref = if (buffer) |buf| buf.to_ref() else null;
    }

    fn resize_if_visibility_changed(self: *Self) void {
        const was_shown = self.tabs.len >= self.minimum_tabs_shown;
        const drag_source, _ = tui.get_drag_source();
        _ = self.update_tabs(drag_source) catch return;
        const now_shown = self.tabs.len >= self.minimum_tabs_shown;
        if (was_shown != now_shown) tui.resize();
    }

    fn handle_event(self: *Self, from: tp.pid_ref, m: tp.message) tp.result {
        if (self.event_handler) |event_handler| try event_handler.send(from, m);
        var coord: MouseEvent.Coord = undefined;
        if (try m.match(.{ MouseEvent.Type.drag, MouseEvent.Button.middle, tp.extract(&coord), tp.any }))
            return self.drag_scroll(coord);
        if (try m.match(.{ MouseEvent.Type.release, MouseEvent.Button.left, tp.more })) {
            const dragged = self.dragging_ref;
            const drop = self.editor_drop;
            self.dragging_ref = null;
            self.editor_drop = null;
            if (drop) |d| if (dragged) |buffer_ref| self.drop_tab_on_split(buffer_ref, d);
            self.show_drag_moved();
            return;
        }
        if (try m.match(.{ MouseEvent.Type.drag, MouseEvent.Button.left, tp.extract(&coord), tp.any })) {
            const dragging = for (self.tabs, 0..) |*tab, idx| {
                if (tab.widget.dynamic_cast(Tab.ButtonType)) |btn|
                    if (btn.drag_pos) |_| break idx;
            } else return;
            self.dragging_ref = self.tabs[dragging].buffer_ref;
            // below the tab bar: into the splits, wherever it is
            const cell = coord.to_cell(.{ .cell_width = self.plane.cell_x(), .cell_height = self.plane.cell_y() });
            const bar_y, _ = self.plane.global_yx();
            if (cell.row >= bar_y + @as(i32, @intCast(self.plane.dim_y())))
                return self.set_editor_drop(self.split_drop_at(dragging, cell.col));
            const hover_ = for (self.tabs, 0..) |*tab, idx| {
                if (tab.widget.dynamic_cast(Tab.ButtonType)) |btn|
                    if (btn.hover) break idx;
            } else return self.handle_event_drop_target(dragging);
            self.set_editor_drop(null);
            if (dragging != hover_) {
                self.move_tab_to(hover_, dragging);
                if (self.tabs[dragging].widget.dynamic_cast(Tab.ButtonType)) |btn| btn.hover = false;
                self.update();
            }
        }
    }

    fn handle_event_drop_target(self: *Self, dragging: usize) tp.result {
        var hover_view: ?usize = null;
        for (self.splits_list.widgets.items, 0..) |*split_widgetstate, idx|
            if (split_of(split_widgetstate.widget)) |split| {
                for (split.widgets.items) |*widgetstate| {
                    // the new tab button after the tabs is part of the strip
                    if (widgetstate.widget.dynamic_cast(drop_target.ButtonType)) |btn| {
                        if (btn.hover) hover_view = idx;
                    } else if (widgetstate.widget.dynamic_cast(new_tab.ButtonType)) |btn| {
                        if (btn.hover) hover_view = idx;
                    }
                }
            };
        self.set_editor_drop(null);
        if (hover_view) |view| {
            self.move_tab_to_view(view, dragging);
            self.update();
        }
    }

    /// Where the tab being dragged would be dropped below the tab bar, in the
    /// screen column x: near the edges of another split into a new split
    /// beside it, otherwise into it, and into a new split on either side of
    /// its own split, which needs another tab to stay there
    fn split_drop_at(self: *const Self, dragging: usize, x: i32) ?@import("../mainview.zig").SplitDrop {
        const mv = tui.mainview() orelse return null;
        const view, const area = mv.split_at_column(x) orelse return null;
        const src_view = self.tabs[dragging].view orelse return null;
        const col: usize = @intCast(@max(0, x));
        const half = @max(1, area.w / 2);
        const side: @FieldType(@import("../mainview.zig").SplitDrop, "side") = if (view == src_view) blk: {
            var tabs_in_view: usize = 0;
            for (self.tabs) |*tab| if (tab.view == src_view) {
                tabs_in_view += 1;
            };
            if (tabs_in_view < 2) return null;
            break :blk if (col < area.x + half) .left else .right;
        } else blk: {
            const edge = @max(1, area.w / 4);
            break :blk if (col < area.x + edge) .left else if (col >= area.x + area.w - edge) .right else .center;
        };
        var box = area;
        switch (side) {
            .left => box.w = half,
            .right => {
                box.w = half;
                box.x = area.x + area.w - half;
            },
            .center => {},
        }
        return .{ .view = view, .side = side, .box = box };
    }

    fn set_editor_drop(self: *Self, drop: ?@import("../mainview.zig").SplitDrop) void {
        if (std.meta.eql(drop, self.editor_drop)) return;
        self.editor_drop = drop;
        tui.need_render(@src());
    }

    /// Move the tab of buffer_ref into the split of drop, or into a new split
    /// beside it, and show it there
    fn drop_tab_on_split(self: *Self, buffer_ref: Buffer.Ref, drop: @import("../mainview.zig").SplitDrop) void {
        const mv = tui.mainview() orelse return;
        const view = switch (drop.side) {
            .center => drop.view,
            .left, .right => blk: {
                const at = if (drop.side == .left) drop.view else drop.view + 1;
                mv.insert_home_split(at) catch return;
                // the tabs of the splits after the new one moved with them
                for (self.tabs) |*tab| if (tab.view) |tab_view| if (tab_view >= at) {
                    tab.view = tab_view + 1;
                };
                break :blk at;
            },
        };
        const idx = for (self.tabs, 0..) |*tab, idx| {
            if (tab.buffer_ref == buffer_ref) break idx;
        } else return;
        // the drop shows the buffer, the show deferred while dragging is not needed
        if (self.drag_moved_shown == buffer_ref) self.drag_moved_shown = null;
        // moving a buffer that is shown into another split shows it there
        const buffer_manager = tui.get_buffer_manager() orelse return;
        const shown = if (buffer_manager.buffer_from_ref(buffer_ref)) |buf| mv.get_editor_for_buffer(buf) != null else false;
        const moved_shown = shown and self.tabs[idx].view != view;
        self.move_tab_to_view(view, idx);
        if (!moved_shown) self.show_in_its_split(buffer_ref);
        self.update();
    }

    fn render_drop_indicator(self: *Self, theme: *const Widget.Theme) void {
        const drop = self.editor_drop orelse return;
        // the drag ended without a release here
        const dragging = for (self.tabs) |*tab| {
            if (tab.widget.dynamic_cast(Tab.ButtonType)) |btn|
                if (btn.drag_pos) |_| break true;
        } else false;
        if (!dragging) {
            self.editor_drop = null;
            return;
        }
        const indicator = tui.drop_indicator_layer(drop.box) orelse return;
        const color = theme.editor_selection.bg;
        if (!indicator.fresh and std.meta.eql(color, self.drop_indicator_color)) return;
        self.drop_indicator_color = color;
        var plane = indicator.plane;
        plane.set_base_style(.{ .bg = color });
        plane.erase();
        plane.home();
        plane.set_style(.{ .bg = color });
        _ = plane.fill(" ");
    }

    /// the split whose tab bar is at the mouse position coord
    fn view_at(self: *const Self, coord: MouseEvent.Coord) ?usize {
        for (self.splits_list.widgets.items, 0..) |*w, view|
            if (w.widget.dynamic_cast(WidgetScrollBox)) |scroll|
                if (scroll.region().contains(coord.x, coord.y)) return view;
        return null;
    }

    /// the columns the tab bar scrolls by for a click of the mouse wheel
    const tab_scroll_step_cells = 15;

    /// Scroll the tab bar of a split sideways with the mouse wheel or the
    /// touchpad, as text scrolls sideways
    fn scroll_tabs(self: *Self, widget_view: usize, m: tp.message) error{Exit}!bool {
        var event: MouseEvent.Scroll = undefined;
        var btn: MouseEvent.Button = .none;
        var mods: MouseEvent.Modifiers = .{};
        var coord: MouseEvent.Coord = undefined;
        // the tab bar under the mouse, which is not the one of the widget for a
        // tab being dragged over another split
        const has_coord = try m.match(.{ "scroll", tp.extract(&event) }) and blk: {
            coord = event.coord;
            break :blk true;
        } or try m.match(.{ MouseEvent.Type.press, tp.any, tp.extract(&coord), tp.any });
        const view = if (has_coord) self.view_at(coord) orelse widget_view else widget_view;
        const scroll = self.scroll_at(view) orelse return false;
        const cell_w: f32 = @floatFromInt(@max(1, self.plane.cell_x()));
        const step_px = cell_w * tab_scroll_step_cells;
        // a wheel click cut short at an end of the tabs goes as fast as the
        // others, the touchpad goes as far as it moves
        var speed_from: WidgetScrollBox.SpeedFrom = .request;
        const px: f32 = if (try m.match(.{ "scroll", tp.extract(&event) })) blk: {
            const fast: f32 = if (tui.mouse_actions(event.mods).fast_scroll) 5 else 1;
            if (event.source == .finger or event.source == .continuous) speed_from = .destination;
            break :blk switch (event.source) {
                .finger, .continuous => @floatFromInt(event.amount.delta.x + event.amount.delta.y),
                .wheel, .unknown => @as(f32, @floatFromInt(event.amount.step.x + event.amount.step.y)) * step_px * fast,
            };
        } else if (try m.match(.{ MouseEvent.Type.press, tp.extract(&btn), tp.any, tp.extract(&mods) })) blk: {
            const fast: f32 = if (tui.mouse_actions(mods).fast_scroll) 5 else 1;
            break :blk switch (btn) {
                .wheel_down, .wheel_left => step_px * fast,
                .wheel_up, .wheel_right => -step_px * fast,
                else => return false,
            };
        } else return false;
        // whole cells, the rest is kept for the next scroll of the same split
        if (view != self.scroll_rest_view) {
            self.scroll_rest_view = view;
            self.scroll_rest_px = 0;
        }
        const total = px + self.scroll_rest_px;
        const whole = @trunc(total / cell_w) * cell_w;
        self.scroll_rest_px = total - whole;
        // from where it is going, quick wheel clicks add up
        if (whole != 0) {
            scroll.user_scrolled = true;
            scroll.scroll_to_px(scroll.scroll_dest_px + @as(i32, @intFromFloat(whole)), speed_from);
        }
        return true;
    }

    pub fn handle_resize(self: *Self, pos: Widget.Box) void {
        self.splits_list_widget.resize(pos);
        self.plane = self.splits_list.plane;
    }

    pub fn get(self: *const Self, name: []const u8) ?Widget {
        return self.splits_list_widget.get(name);
    }

    pub fn walk(self: *Self, ctx: *anyopaque, f: Widget.WalkFn) bool {
        if (f(ctx, Widget.to(self), .begin)) return true;
        if (self.menu_button.walk(ctx, f)) return true;
        if (self.new_tab_button.walk(ctx, f)) return true;
        if (self.splits_list_widget.walk(ctx, f)) return true;
        return f(ctx, Widget.to(self), .end);
    }

    pub fn hover(self: *Self) bool {
        return self.splits_list_widget.hover() or self.menu_button.hover() or self.new_tab_button.hover();
    }

    fn update_tabs(self: *Self, drag_source: ?Widget) !bool {
        const buffers_changed = try self.update_tab_buffers();
        const dragging = for (self.tabs) |*tab| {
            if (tab.widget.dynamic_cast(Tab.ButtonType)) |btn|
                if (btn.drag_pos) |_| break true;
        } else false;
        if (!dragging and !buffers_changed and self.splits_list.widgets.items.len > 0) return false;
        try self.update_tab_widgets(drag_source);
        return true;
    }

    fn update_tab_widgets(self: *Self, drag_source_: ?Widget) !void {
        tp.trace(tp.channel.debug, .{"update_tab_widgets"});
        const mv = tui.mainview() orelse @panic("tabs no main view");
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");

        // the widgets of the splits are made again, except for the tabs: a tab
        // being dragged stays the drag source, otherwise the next drag event
        // would make whatever is where the drag started the drag source
        if (drag_source_) |drag_source|
            for (self.splits_list.widgets.items) |*split_widget| if (split_of(split_widget.widget)) |split| {
                for (split.widgets.items) |widget|
                    if (widget.widget.ptr == drag_source.ptr and widget.widget.dynamic_cast(Tab.ButtonType) == null)
                        tui.reset_drag_context();
            };
        const views = mv.get_view_count();

        try self.fit_splits(views);

        for (0..views) |view| if (self.split_at(view)) |split|
            while (split.pop()) |widget| if (widget.dynamic_cast(Tab.ButtonType) == null)
                widget.deinit(self.allocator);

        const s = &self.tab_style;
        const shared = s.tab_mode == .shared;
        for (0..views) |view| {
            // the tabs, then the new tab button, with what separates them
            var prev: ?*OwnBoundaries = null;
            const scroll = self.scroll_at(view) orelse continue;
            const view_widget_list = self.split_at(view) orelse continue;
            for (self.tabs) |*tab| {
                const tab_view = tab.view orelse 0;
                if (tab_view != view) continue;
                scroll.adopt(tab.widget);
                const btn = tab.widget.dynamic_cast(Tab.ButtonType) orelse continue;
                try self.add_separator(view_widget_list, view, prev);
                btn.opts.ctx.boundaries = self.own_boundaries(view_widget_list, prev == null);
                prev = &btn.opts.ctx.boundaries;
                try view_widget_list.add(tab.widget);
                if (buffer_manager.buffer_from_ref(tab.buffer_ref)) |buffer| {
                    try btn.update_label(Tab.name_from_buffer(buffer));
                    btn.opts.ctx.view = view;
                }
            }
            if (s.new_tab_button == .after_last_tab) {
                try self.add_separator(view_widget_list, view, prev);
                const button = try new_tab.create(self, view_widget_list.plane, view);
                if (button.dynamic_cast(new_tab.ButtonType)) |btn| {
                    btn.opts.ctx.boundaries = self.own_boundaries(view_widget_list, prev == null);
                    // nothing after it
                    btn.opts.ctx.boundaries.last = true;
                }
                try view_widget_list.add(button);
            } else if (prev) |last| {
                // the separator after the last tab is part of it
                last.right = shared;
                last.last = true;
            }
            try view_widget_list.add(try self.make_drop_target(view_widget_list.plane, view));
        }
    }

    fn update_tab_buffers(self: *Self) !bool {
        const mv = tui.mainview() orelse @panic("tabs no main view");
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        const buffers = try buffer_manager.list_unordered(self.allocator);
        defer self.allocator.free(buffers);
        const existing_tabs = self.tabs;
        defer self.allocator.free(existing_tabs);
        var result: std.ArrayList(TabBarTab) = .empty;
        errdefer result.deinit(self.allocator);

        // add existing tabs in original order if they still exist
        // existing_tab is left untouched so that the change check below still
        // sees the view a tab had before this refresh
        outer: for (existing_tabs) |*existing_tab|
            for (buffers) |buffer| if (existing_tab.buffer_ref == buffer.to_ref()) {
                if (!buffer.hidden) {
                    const tab = try result.addOne(self.allocator);
                    tab.* = existing_tab.*;
                    tab.view = buffer.get_last_view() orelse mv.find_view_for_buffer(buffer.to_ref());
                }
                continue :outer;
            };

        // add new tabs
        outer: for (buffers) |buffer| {
            for (result.items) |result_tab| if (result_tab.buffer_ref == buffer.to_ref())
                continue :outer;
            if (!buffer.hidden)
                try self.place_new_tab(&result, buffer);
        }

        self.tabs = try result.toOwnedSlice(self.allocator);

        const drag_source, _ = tui.get_drag_source();
        for (existing_tabs) |existing_tab| {
            for (self.tabs) |tab| {
                if (tab.widget.ptr == existing_tab.widget.ptr) break;
            } else {
                if (drag_source) |source| if (source.ptr == existing_tab.widget.ptr) tui.reset_drag_context();
                self.destroy_tab_widget(existing_tab.widget);
            }
        }

        if (existing_tabs.len != self.tabs.len)
            return true;
        for (existing_tabs, self.tabs) |tab_a, tab_b| {
            if (tab_a.buffer_ref == tab_b.buffer_ref and
                tab_a.view == tab_b.view)
                continue;
            return true;
        }
        return false;
    }

    fn place_new_tab(self: *Self, result: *std.ArrayList(TabBarTab), buffer: *Buffer) !void {
        const buffer_ref = buffer.to_ref();
        const tab = try Tab.create(self, buffer_ref, &self.tab_style);
        const pos = switch (self.place_next) {
            .atend => try result.addOne(self.allocator),
            .before => |i| if (i < result.items.len)
                &(try result.addManyAt(self.allocator, i, 1))[0]
            else
                try result.addOne(self.allocator),
            .after => |i| if (i + 1 < result.items.len)
                &(try result.addManyAt(self.allocator, i + 1, 1))[0]
            else
                try result.addOne(self.allocator),
        };
        const mv = tui.mainview() orelse @panic("tabs no main view");
        pos.* = .{ .buffer_ref = buffer_ref, .widget = tab, .view = buffer.get_last_view() orelse mv.find_view_for_buffer(buffer_ref) };
        self.place_next = .atend;
    }

    fn make_spacer(self: *@This(), parent: Plane, view: usize) !Widget {
        return spacer.create(self.allocator, parent, &self.tab_style, view, null, self, null);
    }

    /// What goes next in `list`, the widgets of split `view`, between the
    /// tab or the new tab button `prev` and the next one: in caps mode the
    /// spacer, in shared mode a separator, part of one of them or of none,
    /// see Style.shared_spacer_part_of; nothing before the first
    fn add_separator(self: *Self, list: *WidgetList, view: usize, prev_: ?*OwnBoundaries) !void {
        const prev = prev_ orelse return;
        const s = &self.tab_style;
        if (s.tab_mode == .caps) return list.add(try self.make_spacer(list.plane, view));
        switch (s.shared_spacer_part_of) {
            .left => prev.right = true,
            .right => {},
            .none => try list.add(try spacer.create(self.allocator, list.plane, s, view, null, self, list.widgets.items.len)),
        }
    }

    /// Of the tab or the new tab button added next to `list`: the shared
    /// separator on its left that it draws, at the start of its split or
    /// after the one before it, see Style.shared_spacer_part_of
    fn own_boundaries(self: *const Self, list: *const WidgetList, first: bool) OwnBoundaries {
        const s = &self.tab_style;
        const shared = s.tab_mode == .shared;
        return .{
            .first = first,
            .left = shared and if (first) s.first_tab_left_separator else s.shared_spacer_part_of == .right,
            .index = list.widgets.items.len,
        };
    }

    /// How a widget of the tabs of split `view` is drawn, for the shared
    /// boundaries beside it: its background, and whether it stands out, as
    /// the active or hovered tab; null for none, as at the ends, the bar
    fn boundary_side(self: *Self, w_: ?Widget, view: usize) BoundarySide {
        const bar: BoundarySide = .{ .bg = self.bar_bg(view), .bar = true };
        const w = w_ orelse return bar;
        if (w.dynamic_cast(new_tab.ButtonType)) |_| return .{ .bg = self.tab_style.selected_bg, .stands_out = true };
        const btn = w.dynamic_cast(Tab.ButtonType) orelse return bar;
        const tab = &btn.opts.ctx;
        const s = &self.tab_style;
        // a tab being dragged leaves its place empty, see Tab.render_dragging
        if (btn.drag_pos) |_| return .{ .bg = s.inactive_bg };
        const buffer_manager = tui.get_buffer_manager() orelse return bar;
        const state_bg: ?colors = switch (Tab.indicator_for(buffer_manager.buffer_from_ref(tab.buffer_ref))) {
            .dirty => s.dirty_bg,
            .changed_on_disk => s.changed_on_disk_bg,
            .deleted_on_disk => s.deleted_on_disk_bg,
            else => null,
        };
        const active = tab.is_active();
        const mode_bg = if (btn.hover)
            s.selected_bg
        else if (active)
            (if (tab.is_focused()) s.active_bg else s.unfocused_active_bg)
        else if (tab.is_focused()) s.inactive_bg else s.unfocused_inactive_bg;
        return .{ .bg = state_bg orelse mode_bg, .stands_out = btn.hover or active };
    }

    /// The columns of a shared separator: the widest of its glyphs, which it
    /// changes between without a layout
    fn boundary_width(self: *const Self, plane: Plane) usize {
        const s = &self.tab_style;
        return @max(
            plane.egc_chunk_width(s.shared_left, 0, 1),
            plane.egc_chunk_width(s.shared_right, 0, 1),
            plane.egc_chunk_width(s.shared_spacer, 0, 1),
        );
    }

    /// The columns a tab or the new tab button keeps for the separators it draws
    fn own_boundaries_width(self: *const Self, plane: Plane, boundaries: OwnBoundaries) usize {
        const left = if (boundaries.left) self.boundary_width(plane) else 0;
        const right = if (boundaries.right) self.boundary_width(plane) else 0;
        return left + right;
    }

    /// The tab or the new tab button beside the one at `index` in split
    /// `view`, `w`, as it is drawn: null for the bar, also when `w` is no
    /// longer there
    fn side_at(self: *Self, w: Widget, index: usize, view: usize, side: enum { before, after }) ?Widget {
        const split = self.split_at(view) orelse return null;
        const items = split.widgets.items;
        if (index >= items.len or items[index].widget.ptr != w.ptr) return null;
        return switch (side) {
            .before => if (index > 0) items[index - 1].widget else null,
            .after => if (index + 1 < items.len) items[index + 1].widget else null,
        };
    }

    /// Draw the separators of `w`, a tab or the new tab button of split
    /// `view`, at the ends of its `plane`, from its background and those of
    /// the ones beside it, or of the bar
    fn draw_own_boundaries(self: *Self, plane: *Plane, w: Widget, boundaries: OwnBoundaries, view: usize, theme: *const Widget.Theme) void {
        const own = self.boundary_side(w, view);
        const width = self.boundary_width(plane.*);
        if (boundaries.left) {
            const before = if (boundaries.first) null else self.side_at(w, boundaries.index, view, .before);
            self.draw_boundary(plane, 0, width, self.boundary_side(before, view), own, view, theme);
        }
        if (boundaries.right) {
            const after = if (boundaries.last) null else self.side_at(w, boundaries.index, view, .after);
            self.draw_boundary(plane, plane.dim_x() -| width, width, own, self.boundary_side(after, view), view, theme);
        }
    }

    /// One shared separator, `width` columns from column `x` of `plane`,
    /// between `left` and `right` in split `view`: see Style.shared_left
    fn draw_boundary(self: *const Self, plane: *Plane, x: usize, width: usize, left: BoundarySide, right: BoundarySide, view: usize, theme: *const Widget.Theme) void {
        const s = &self.tab_style;
        const left_bg = left.bg.from_theme(theme);
        const right_bg = right.bg.from_theme(theme);
        // a glyph narrower than the widest in the background after it
        plane.set_style(.{ .fg = right_bg, .bg = right_bg });
        plane.cursor_move_yx(0, @intCast(x));
        for (0..width) |_| _ = plane.putstr(" ") catch break;
        plane.cursor_move_yx(0, @intCast(x));
        if (std.meta.eql(left_bg, right_bg)) {
            // nothing to separate from the bar at the start
            if (left.bar) return;
            const fg = if (is_active_view(view)) s.shared_spacer_fg else s.unfocused_spacer_fg;
            plane.set_style(.{ .fg = fg.from_theme(theme), .bg = left_bg });
            _ = plane.putstr(s.shared_spacer) catch {};
        } else if (right.stands_out and s.shared_right.len > 0) {
            plane.set_style(.{ .fg = right_bg, .bg = left_bg });
            _ = plane.putstr(s.shared_right) catch {};
        } else {
            plane.set_style(.{ .fg = left_bg, .bg = right_bg });
            _ = plane.putstr(s.shared_left) catch {};
        }
    }

    fn make_drop_target(self: *@This(), parent: Plane, view: usize) !Widget {
        return drop_target.create(self, parent, view);
    }

    fn find_buffer_tab(self: *Self, buffer_ref: Buffer.Ref) struct { ?usize, usize } {
        for (self.tabs, 0..) |*tab, idx|
            if (tab.widget.dynamic_cast(Tab.ButtonType)) |btn|
                if (btn.opts.ctx.buffer_ref == buffer_ref) return .{ idx, btn.opts.ctx.view };
        return .{ null, 0 };
    }

    fn find_first_tab_buffer(self: *Self) ?Buffer.Ref {
        for (self.splits_list.widgets.items) |*split_widget| if (split_of(split_widget.widget)) |split|
            for (split.widgets.items) |*widget_state| if (widget_state.widget.dynamic_cast(Tab.ButtonType)) |btn|
                return btn.opts.ctx.buffer_ref;
        return null;
    }

    fn find_last_tab_buffer(self: *Self) ?Buffer.Ref {
        var last: ?Buffer.Ref = null;
        for (self.splits_list.widgets.items) |*split_widget| if (split_of(split_widget.widget)) |split|
            for (split.widgets.items) |*widget_state| if (widget_state.widget.dynamic_cast(Tab.ButtonType)) |btn| {
                last = btn.opts.ctx.buffer_ref;
            };
        return last;
    }

    fn find_next_tab_buffer(self: *Self) struct { ?Buffer.Ref, usize } {
        var found_active: bool = false;
        for (self.splits_list.widgets.items) |*split_widget| if (split_of(split_widget.widget)) |split|
            for (split.widgets.items) |*widget_state| if (widget_state.widget.dynamic_cast(Tab.ButtonType)) |btn| {
                if (found_active)
                    return .{ btn.opts.ctx.buffer_ref, btn.opts.ctx.view };
                if (btn.opts.ctx.buffer_ref == self.active_focused_buffer_ref)
                    found_active = true;
            };
        return .{ null, 0 };
    }

    fn find_previous_tab_buffer(self: *Self) struct { ?Buffer.Ref, usize } {
        var previous: ?Buffer.Ref = null;
        var previous_view: usize = 0;
        for (self.splits_list.widgets.items) |*split_widget| if (split_of(split_widget.widget)) |split|
            for (split.widgets.items) |*widget_state| if (widget_state.widget.dynamic_cast(Tab.ButtonType)) |btn| {
                if (btn.opts.ctx.buffer_ref == self.active_focused_buffer_ref)
                    return .{ previous, previous_view };
                previous = btn.opts.ctx.buffer_ref;
                previous_view = btn.opts.ctx.view;
            };
        return .{ null, 0 };
    }

    fn select_next_tab(self: *Self) void {
        tp.trace(tp.channel.debug, .{"select_next_tab"});
        const buffer_ref, _ = self.find_next_tab_buffer();
        if (buffer_ref) |ref| return navigate_to_buffer(ref);
        if (self.find_first_tab_buffer()) |ref| return navigate_to_buffer(ref);
    }

    fn select_previous_tab(self: *Self) void {
        tp.trace(tp.channel.debug, .{"select_previous_tab"});
        const buffer_ref, _ = self.find_previous_tab_buffer();
        if (buffer_ref) |ref| return navigate_to_buffer(ref);
        if (self.find_last_tab_buffer()) |ref| return navigate_to_buffer(ref);
    }

    fn select_tab_index(self: *Self, tab_idx: usize) void {
        var idx: usize = 0;
        for (self.splits_list.widgets.items) |*split_widget| if (split_of(split_widget.widget)) |split|
            for (split.widgets.items) |*widget_state| if (widget_state.widget.dynamic_cast(Tab.ButtonType)) |btn| {
                if (idx == tab_idx) return navigate_to_buffer(btn.opts.ctx.buffer_ref);
                idx += 1;
            };
    }

    fn select_last_tab(self: *Self) void {
        if (self.find_last_tab_buffer()) |ref| navigate_to_buffer(ref);
    }

    fn move_tab_next(self: *Self) void {
        tp.trace(tp.channel.debug, .{"move_tab_next"});
        const this_idx_, const this_view = self.find_buffer_tab(self.active_focused_buffer_ref orelse return);
        const this_idx = this_idx_ orelse return;
        const other_buffer_ref_, const other_view = self.find_next_tab_buffer();
        const other_buffer_ref = other_buffer_ref_ orelse return self.move_tab_to_new_split(this_idx, this_view);
        if (other_view -| this_view > 1) return self.move_tab_to_view(this_view + 1, this_idx);
        const other_idx, _ = self.find_buffer_tab(other_buffer_ref);
        if (other_idx) |idx| self.move_tab_to(idx, this_idx);
    }

    fn move_tab_previous(self: *Self) void {
        tp.trace(tp.channel.debug, .{"move_tab_previous"});
        const this_idx_, const this_view = self.find_buffer_tab(self.active_focused_buffer_ref orelse return);
        const this_idx = this_idx_ orelse return;
        const other_buffer_ref_, const other_view = self.find_previous_tab_buffer();
        const other_buffer_ref = other_buffer_ref_ orelse return;
        if (this_view -| other_view > 1) return self.move_tab_to_view(this_view -| 1, this_idx);
        const other_idx, _ = self.find_buffer_tab(other_buffer_ref);
        if (other_idx) |idx| self.move_tab_to(idx, this_idx);
    }

    fn move_tab_next_split(self: *Self) void {
        const this_idx_, const this_view = self.find_buffer_tab(self.active_focused_buffer_ref orelse return);
        self.move_tab_to_new_split(this_idx_ orelse return, this_view);
    }

    fn move_tab_previous_split(self: *Self) void {
        const this_idx_, const this_view = self.find_buffer_tab(self.active_focused_buffer_ref orelse return);
        if (this_view > 0) self.move_tab_to_view(this_view - 1, this_idx_ orelse return);
    }

    /// Show the buffer of the dragged tab in the split it moved to, now that
    /// the drag ended
    fn show_drag_moved(self: *Self) void {
        const buffer_ref = self.drag_moved_shown orelse return;
        self.drag_moved_shown = null;
        self.show_in_its_split(buffer_ref);
    }

    /// Show a buffer in the split it belongs to, closing its editor in another split
    fn show_in_its_split(_: *Self, buffer_ref: Buffer.Ref) void {
        const buffer_manager = tui.get_buffer_manager() orelse return;
        const mv = tui.mainview() orelse return;
        const buffer = buffer_manager.buffer_from_ref(buffer_ref) orelse return;
        if (mv.get_editor_for_buffer(buffer)) |editor| {
            // dragged back to the split it is shown in
            if (mv.get_view_for_editor(editor) == buffer.get_last_view()) return;
            editor.close_editor() catch {};
        }
        navigate_to_buffer(buffer_ref);
    }

    /// The shown buffer of the dragged tab moved from the split from_view to
    /// another split: show it there when the drag ends. A split left without
    /// tabs closes now, closing its editor does not end the drag.
    fn defer_show(self: *Self, buffer_ref: Buffer.Ref, from_view: ?usize, shown: bool) void {
        if (!shown) return;
        if (self.drag_moved_shown == null) self.drag_moved_shown = buffer_ref;
        for (self.tabs) |*tab| if (tab.view == from_view) return;
        const buffer_manager = tui.get_buffer_manager() orelse return;
        const mv = tui.mainview() orelse return;
        const buffer = buffer_manager.buffer_from_ref(buffer_ref) orelse return;
        if (mv.get_editor_for_buffer(buffer)) |editor| editor.close_editor() catch {};
    }

    fn move_tab_to(self: *Self, dst_idx: usize, src_idx: usize) void {
        if (dst_idx == src_idx) return;
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        const mv = tui.mainview() orelse return;
        // dragged into another split, the tab goes where the mouse is
        const dragged = self.dragging_ref != null and self.dragging_ref == self.tabs[src_idx].buffer_ref;

        // self.tabs must be restored before anything that can re-enter this widget
        const old_view, const new_view, const src_buffer_ref = blk: {
            var tabs: std.ArrayList(TabBarTab) = .fromOwnedSlice(self.tabs);
            defer self.tabs = tabs.toOwnedSlice(self.allocator) catch @panic("OOM move_tab_to");

            const old_view = tabs.items[src_idx].view;
            const new_view = tabs.items[dst_idx].view;

            var src_tab = tabs.orderedRemove(src_idx);
            src_tab.view = new_view;

            if (new_view == old_view) {
                tabs.insert(self.allocator, dst_idx, src_tab) catch @panic("OOM move_tab_to");
            } else if (dragged) {
                // before the tab it is dragged over, which moved down by one if it was after
                const at = if (src_idx < dst_idx) dst_idx - 1 else dst_idx;
                tabs.insert(self.allocator, at, src_tab) catch @panic("OOM move_tab_to");
            } else {
                if (new_view orelse 0 < old_view orelse 0)
                    tabs.append(self.allocator, src_tab) catch @panic("OOM move_tab_to")
                else
                    tabs.insert(self.allocator, 0, src_tab) catch @panic("OOM move_tab_to");
            }
            break :blk .{ old_view, new_view, src_tab.buffer_ref };
        };

        const buffer = buffer_manager.buffer_from_ref(src_buffer_ref);
        const active = if (buffer) |buf| if (mv.get_editor_for_buffer(buf)) |_| true else false else false;

        if (new_view != old_view) {
            if (buffer) |buf| {
                buf.set_last_view(new_view);
                if (dragged)
                    self.defer_show(src_buffer_ref, old_view, active)
                else if (mv.get_editor_for_buffer(buf)) |editor|
                    editor.close_editor() catch {};
            }
        }

        const drag_source, _ = tui.get_drag_source();
        self.update_tab_widgets(drag_source) catch {};
        if (active and !dragged)
            navigate_to_buffer(src_buffer_ref);
    }

    fn move_tab_to_view(self: *Self, new_view: usize, src_idx: usize) void {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        const mv = tui.mainview() orelse return;
        const dragged = self.dragging_ref != null and self.dragging_ref == self.tabs[src_idx].buffer_ref;

        // self.tabs must be restored before anything that can re-enter this widget
        const old_view, const src_buffer_ref = blk: {
            var tabs: std.ArrayList(TabBarTab) = .fromOwnedSlice(self.tabs);
            defer self.tabs = tabs.toOwnedSlice(self.allocator) catch @panic("OOM move_tab_to_view");

            const old_view = tabs.items[src_idx].view;
            tabs.items[src_idx].view = new_view;

            const src_tab = tabs.orderedRemove(src_idx);
            tabs.append(self.allocator, src_tab) catch @panic("OOM move_tab_to_view");
            break :blk .{ old_view, src_tab.buffer_ref };
        };

        const buffer = buffer_manager.buffer_from_ref(src_buffer_ref);
        const active = if (buffer) |buf| if (mv.get_editor_for_buffer(buf)) |_| true else false else false;

        if (new_view != old_view) {
            if (buffer) |buf| {
                buf.set_last_view(new_view);
                if (dragged)
                    self.defer_show(src_buffer_ref, old_view, active)
                else if (mv.get_editor_for_buffer(buf)) |editor|
                    editor.close_editor() catch {};
            }
        }

        const drag_source, _ = tui.get_drag_source();
        self.update_tab_widgets(drag_source) catch {};
        if (active and new_view != old_view and !dragged)
            navigate_to_buffer(src_buffer_ref);
    }

    fn move_tab_to_new_split(self: *Self, src_idx: usize, src_view: usize) void {
        const mv = tui.mainview() orelse return;
        var tabs_in_view: usize = 0;
        for (self.tabs) |*tab| if (tab.view) |view| {
            if (view == src_view)
                tabs_in_view += 1;
        };
        if (tabs_in_view > 1) {
            const view = mv.get_view_count();
            if (view -| src_view > 1) {
                self.move_tab_to_view(src_view + 1, src_idx);
            } else {
                mv.create_home_split() catch return;
                self.move_tab_to_view(view, src_idx);
            }
        }
    }

    fn place_next_tab(self: *Self, position: enum { before, after }, buffer_ref: Buffer.Ref) void {
        tp.trace(tp.channel.debug, .{ "place_next_tab", position, buffer_ref });
        const tab_idx = for (self.tabs, 0..) |*tab, idx| if (tab.buffer_ref == buffer_ref) break idx else continue else {
            tp.trace(tp.channel.debug, .{ "place_next_tab", "not_found", buffer_ref });
            return;
        };
        self.place_next = switch (position) {
            .before => .{ .before = tab_idx },
            .after => .{ .after = tab_idx },
        };
    }

    fn navigate_to_tab(tab: *const TabBarTab) void {
        return navigate_to_buffer(tab.buffer_ref);
    }

    fn navigate_to_buffer(buffer_ref: Buffer.Ref) void {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        if (buffer_manager.buffer_from_ref(buffer_ref)) |buffer|
            tp.self_pid().send(.{ "cmd", "navigate", .{ .file = buffer.get_file_path() } }) catch {};
    }

    pub fn write_state(self: *const Self, writer: *std.Io.Writer) error{WriteFailed}!void {
        try cbor.writeArrayHeader(writer, self.tabs.len);
        for (self.tabs) |tab| try cbor.writeValue(writer, ref_to_name(tab.buffer_ref));
    }

    fn ref_to_name(buffer_ref: Buffer.Ref) ?[]const u8 {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        return if (buffer_manager.buffer_from_ref(buffer_ref)) |buffer| buffer.get_file_path() else null;
    }

    pub fn extract_state(self: *Self, iter: *[]const u8) !void {
        var iter2 = iter.*;
        for (self.tabs) |tab| self.destroy_tab_widget(tab.widget);
        self.allocator.free(self.tabs);
        self.tabs = &.{};

        var result: std.ArrayList(TabBarTab) = .empty;
        errdefer result.deinit(self.allocator);

        var count = cbor.decodeArrayHeader(&iter2) catch return error.MatchTabArrayFailed;
        while (count > 0) : (count -= 1) {
            var buffer_name: ?[]const u8 = undefined;
            if (!(cbor.matchValue(&iter2, cbor.extract(&buffer_name)) catch false)) return error.MatchTabBufferNameFailed;
            if (buffer_name) |name| {
                const buffer_ref_, const buffer_view = name_to_ref_and_view(name);
                if (buffer_ref_) |buffer_ref|
                    (try result.addOne(self.allocator)).* = .{
                        .buffer_ref = buffer_ref,
                        .widget = try Tab.create(self, buffer_ref, &self.tab_style),
                        .view = buffer_view,
                    };
            }
        }

        self.tabs = try result.toOwnedSlice(self.allocator);
        iter.* = iter2;
    }

    fn name_to_ref_and_view(buffer_name: []const u8) struct { ?Buffer.Ref, ?usize } {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        return if (buffer_manager.get_buffer_for_file(buffer_name)) |buffer|
            .{ buffer.to_ref(), buffer.get_last_view() }
        else
            .{ null, null };
    }
};

const tab_menu: Menu = .{ .items = &.{
    .{ .command = .{ .command = "save_file" } },
    .{ .command = .{ .command = "save_as" } },
    .{ .command = .{ .command = "reload_file" } },
    .{ .command = .{ .command = "copy_file_name" } },
    .separator,
    .{ .command = .{ .command = "move_tab_previous" } },
    .{ .command = .{ .command = "move_tab_next" } },
    .{ .command = .{ .command = "add_split" } },
    .separator,
    .{ .command = .{ .command = "close_file" } },
    .{ .command = .{ .command = "close_file_without_saving" } },
    .{ .command = .{ .command = "restore_closed_tab" } },
} };

const Tab = struct {
    tabbar: *TabBar,
    buffer_ref: Buffer.Ref,
    view: usize,
    tab_style: *const Style,
    close_pos: ?i32 = null,
    save_pos: ?i32 = null,
    on_event: ?EventHandler = null,
    boundaries: OwnBoundaries = .{},

    const ButtonType = Button.Options(@This()).ButtonType;

    fn create(
        tabbar: *TabBar,
        buffer_ref: Buffer.Ref,
        tab_style: *const Style,
    ) !Widget {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        const buffer = buffer_manager.buffer_from_ref(buffer_ref);
        return Button.create_widget(Tab, tabbar.allocator, tabbar.splits_list.plane, .{
            .ctx = .{ .tabbar = tabbar, .buffer_ref = buffer_ref, .view = if (buffer) |buf| buf.get_last_view() orelse 0 else 0, .tab_style = tab_style },
            .label = if (buffer) |buf| name_from_buffer(buf) else "???",
            .on_click = Tab.on_click,
            .on_click2 = Tab.on_click2,
            .on_click3 = Tab.on_click3,
            .on_mouse = Tab.on_mouse,
            .on_layout = Tab.layout,
            .on_render = Tab.render,
            .on_event = EventHandler.bind(tabbar, TabBar.handle_event),
        });
    }

    fn on_click(self: *@This(), _: *ButtonType, pos: Widget.Pos) void {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        if (buffer_manager.buffer_from_ref(self.buffer_ref)) |buffer| {
            if (self.close_pos) |close_pos| if (pos.x == close_pos) {
                tp.self_pid().send(.{ "cmd", "close_buffer", .{buffer.get_file_path()} }) catch {};
                return;
            };
            if (self.save_pos) |save_pos| if (pos.x == save_pos) {
                tp.self_pid().send(.{ "cmd", "save_buffer", .{buffer.get_file_path()} }) catch {};
                return;
            };
            self.tabbar.clicked_ref = self.buffer_ref;
            tp.self_pid().send(.{ "cmd", "navigate", .{ .file = buffer.get_file_path() } }) catch {};
        }
    }

    fn on_mouse(self: *@This(), btn: *ButtonType, m: tp.message) error{Exit}!bool {
        // a drag starts with a press on the tab, not with drag events reaching it
        // because it is where an interrupted drag started
        if (btn.left_press == null and try m.match(.{ MouseEvent.Type.drag, MouseEvent.Button.left, tp.more }))
            return true;
        return self.tabbar.scroll_tabs(self.view, m);
    }

    fn on_click2(self: *@This(), _: *ButtonType, _: Widget.Pos) void {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        if (buffer_manager.buffer_from_ref(self.buffer_ref)) |buffer|
            tp.self_pid().send(.{ "cmd", "close_buffer", .{buffer.get_file_path()} }) catch {};
    }

    fn on_click3(self: *@This(), btn: *ButtonType, pos: Widget.Pos) void {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        const buffer = buffer_manager.buffer_from_ref(self.buffer_ref) orelse return;
        var buf: [std.fs.max_path_bytes + 16]u8 = undefined;
        command.executeName("navigate", .init(.{ .buf = cbor.fmt(&buf, .{ .file = buffer.get_file_path() }) })) catch return;
        const y, const x = btn.plane.global_yx();
        tui.open_menu(&tab_menu, .below(.{ .y = y + pos.y, .x = x + pos.x }), null) catch |e|
            std.log.err("tab menu: {t}", .{e});
    }

    fn is_active(self: *@This()) bool {
        const mv = tui.mainview() orelse @panic("tabs no main view");
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        const buffer = buffer_manager.buffer_from_ref(self.buffer_ref) orelse return false;
        return if (mv.get_editor_for_buffer(buffer)) |_| true else false;
    }

    fn is_focused(self: *@This()) bool {
        return is_active_view(self.view);
    }

    fn render(self: *@This(), btn: *ButtonType, theme: *const Widget.Theme) bool {
        if (btn.drag_pos) |pos| {
            self.render_dragging(&btn.plane, theme);
            const anchor: Widget.Pos = btn.drag_anchor orelse .{};
            var box = Widget.Box.from(btn.plane);
            box.y = @intCast(@max(pos.y, anchor.y) - anchor.y);
            box.x = @intCast(@max(pos.x, anchor.x) - anchor.x);
            // in shared mode a separator on both sides, those it does not
            // draw in the tab bar added around it
            const shared = self.tab_style.tab_mode == .shared;
            const width = self.tabbar.boundary_width(btn.plane);
            const add_left: usize = if (shared and !self.boundaries.left) width else 0;
            const add_right: usize = if (shared and !self.boundaries.right) width else 0;
            // the text where it is, the separator added on the left cut off
            // at the left edge of the screen
            const shown_left = @min(add_left, box.x);
            const clipped_left = add_left - shown_left;
            box.x -= shown_left;
            box.w += shown_left + add_right;
            const xoffset, const yoffset = if (btn.drag_pos_offset) |offset| .{ offset.x, offset.y } else .{ 0, 0 };
            if (tui.top_layer(box, xoffset, yoffset, .solid)) |top_layer_| {
                var top_layer = top_layer_;
                const left_space = if (shared) width - clipped_left else 0;
                const hit = self.render_tab(&top_layer, btn.opts.label, .{ .active = self.is_active(), .dragging = true }, theme, left_space);
                self.close_pos = hit.close_pos;
                self.save_pos = hit.save_pos;
                self.draw_floating_boundaries(&top_layer, theme, clipped_left == 0);
                tui.rdr().request_mouse_cursor_pointer(true);
            }
        } else {
            const hit = self.render_tab(&btn.plane, btn.opts.label, .{
                .hover = btn.hover,
                .active = self.is_active(),
                .focused = self.is_focused(),
            }, theme, if (self.boundaries.left) self.tabbar.boundary_width(btn.plane) else 0);
            self.close_pos = hit.close_pos;
            self.save_pos = hit.save_pos;
        }
        // its shared boundaries, part of it: hovered and clicked with it
        self.tabbar.draw_own_boundaries(&btn.plane, Widget.to(btn), self.boundaries, self.view, theme);
        return false;
    }

    fn indicator_for(buffer_: ?*Buffer) tab_render.Indicator {
        const buffer = buffer_ orelse return .clean;
        return switch (buffer.file_state) {
            .changed_on_disk => .changed_on_disk,
            .deleted_on_disk => .deleted_on_disk,
            .in_sync => blk: {
                if (!buffer.is_dirty()) break :blk .clean;
                const auto_save = if (buffer.is_auto_save()) switch (tui.config().auto_save_mode) {
                    .on_input_idle, .on_document_change => true,
                    .on_focus_change => false,
                } else false;
                break :blk if (auto_save) .clean else .dirty;
            },
        };
    }

    /// with `left_space` columns before it for the shared separator on its left
    fn render_tab(self: *@This(), plane: *Plane, label: []const u8, state: tab_render.State, theme: *const Widget.Theme, left_space: usize) tab_render.Hit {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        const buffer_ = buffer_manager.buffer_from_ref(self.buffer_ref);
        const is_dirty = if (buffer_) |buffer| buffer.is_dirty() else false;
        const indicator = indicator_for(buffer_);
        const caps = self.tab_style.tab_mode == .caps;
        var content: tab_render.Content = .{
            .label = label,
            .indicator = indicator,
            .hover_action = if (is_dirty) .save else .close,
            .slot = self.tab_style.show_indicators,
            .left_cap = caps and (!self.boundaries.first or self.tab_style.first_tab_left_separator),
            .right_cap = caps,
            .left_space = left_space,
            .own_fill = !caps,
        };
        if (self.tab_style.file_type_icon) if (buffer_) |buffer| if (buffer.file_type_icon) |icon| {
            content.icon = icon;
            content.icon_color = if (buffer.file_type_color) |color| if (!(color == 0xFFFFFF or color == 0x000000 or color == 0x000001)) color else null else null;
        };
        return tab_render.render(plane, self.tab_style, theme, state, content);
    }

    /// The shared separators on both sides of the tab where it floats while
    /// dragged, with the bar on both sides, in the colors it is drawn in then,
    /// selected or those of its state; the left one when it is not cut off
    fn draw_floating_boundaries(self: *@This(), plane: *Plane, theme: *const Widget.Theme, left: bool) void {
        const s = self.tab_style;
        const buffer_manager = tui.get_buffer_manager() orelse return;
        const state_bg: ?colors = switch (indicator_for(buffer_manager.buffer_from_ref(self.buffer_ref))) {
            .dirty => s.dirty_bg,
            .changed_on_disk => s.changed_on_disk_bg,
            .deleted_on_disk => s.deleted_on_disk_bg,
            else => null,
        };
        const floating: BoundarySide = .{ .bg = state_bg orelse s.selected_bg, .stands_out = true };
        const bar = self.tabbar.boundary_side(null, self.view);
        if (self.tab_style.tab_mode != .shared) return;
        const width = self.tabbar.boundary_width(plane.*);
        if (left) self.tabbar.draw_boundary(plane, 0, width, bar, floating, self.view, theme);
        self.tabbar.draw_boundary(plane, plane.dim_x() -| width, width, floating, bar, self.view, theme);
    }

    fn render_dragging(self: *@This(), plane: *Plane, theme: *const Widget.Theme) void {
        plane.set_base_style(theme.editor);
        plane.erase();
        plane.home();
        plane.set_style(.{
            .fg = self.tab_style.inactive_fg.from_theme(theme),
            .bg = self.tab_style.inactive_bg.from_theme(theme),
        });
        plane.fill(" ");
        plane.home();
    }

    fn layout(self: *@This(), btn: *ButtonType) Widget.Layout {
        const buffer_manager = tui.get_buffer_manager() orelse @panic("tabs no buffer manager");
        const buffer_ = buffer_manager.buffer_from_ref(self.buffer_ref);
        const indicator = indicator_for(buffer_);
        const icon = if (buffer_) |buffer| buffer.file_type_icon orelse "" else "";
        const active = self.is_active();
        const len = btn.plane.egc_chunk_width(btn.opts.label, 0, 1);
        const left_cap = !self.boundaries.first or self.tabbar.tab_style.first_tab_left_separator;
        const len_padding = padding_len(btn.plane, self.tabbar.tab_style, active, indicator, left_cap, icon.len > 0);
        return .{ .static = len + len_padding + self.tabbar.own_boundaries_width(btn.plane, self.boundaries) };
    }

    /// The columns of all but the label: as tab_render.chrome_width, without
    /// the indicator when not shown, and without the left and right
    /// separators in shared mode, or the left one when `left_cap` is false
    fn padding_len(plane: Plane, tab_style: Style, active: bool, indicator: tab_render.Indicator, left_cap: bool, has_icon: bool) usize {
        const len_file_icon: usize = if (tab_style.file_type_icon) 2 else 0;
        // drawn only after an icon
        const len_center = if (tab_style.file_type_icon and has_icon) plane.egc_chunk_width(tab_style.padding_center, 0, 1) else 0;
        const len_close_icon = plane.egc_chunk_width(tab_style.close_icon, 0, 1);
        const len_indicator = switch (indicator) {
            .clean => 0,
            else => plane.egc_chunk_width(tab_render.indicator_glyph(&tab_style, indicator).glyph, 0, 1),
        };
        const len_slot = if (tab_style.show_indicators) @max(len_close_icon, len_indicator) + 1 else 0; // +1 for the leading space
        const len_padding = plane.egc_chunk_width(tab_style.padding, 0, 1) * (tab_style.padding_left + tab_style.padding_right);
        const left = if (active) tab_style.active_left else tab_style.inactive_left;
        const right = if (active) tab_style.active_right else tab_style.inactive_right;
        const len_caps = if (tab_style.tab_mode == .caps)
            (if (left_cap) plane.egc_chunk_width(left, 0, 1) else 0) + plane.egc_chunk_width(right, 0, 1)
        else
            0;
        return len_file_icon + len_center + len_slot + len_padding + len_caps;
    }

    fn name_from_buffer(buffer: *Buffer) []const u8 {
        const file_path = buffer.get_file_path();
        if (file_path.len > 0 and file_path[0] == '*')
            return file_path;
        const basename_begin = std.mem.lastIndexOfScalar(u8, file_path, std.fs.path.sep);
        const basename = if (basename_begin) |begin| file_path[begin + 1 ..] else file_path;
        return basename;
    }

    fn write_state(self: *const @This(), writer: *std.Io.Writer) error{OutOfMemory}!void {
        try cbor.writeArrayHeader(writer, 9);
        try cbor.writeValue(writer, self.get_file_path());
        try cbor.writeValue(writer, self.file_exists);
        try cbor.writeValue(writer, self.file_eol_mode);
        try cbor.writeValue(writer, self.hidden);
        try cbor.writeValue(writer, self.ephemeral);
        try cbor.writeValue(writer, self.meta);
        try cbor.writeValue(writer, self.file_type_name);
    }
};

fn is_active_view(view: usize) bool {
    const mv = tui.mainview() orelse @panic("tabs no main view");
    return view == mv.get_active_view();
}

/// The button after the last tab of a split that opens a new tab there,
/// drawn as a selected tab: its separators and colors, the new_tab_icon
const new_tab = struct {
    tabbar: *TabBar,
    view: usize,
    on_event: ?EventHandler = null,
    boundaries: OwnBoundaries = .{},

    const ButtonType = Button.Options(@This()).ButtonType;

    fn create(tabbar: *TabBar, parent: Plane, view: usize) !Widget {
        return Button.create_widget(@This(), tabbar.allocator, parent, .{
            .ctx = .{ .tabbar = tabbar, .view = view },
            .label = tabbar.tab_style.new_tab_icon,
            .on_click = on_click,
            .on_layout = layout,
            .on_render = render,
            // the wheel scrolls the tabs and a dragged tab drops here, as
            // over the rest of the strip
            .on_mouse = on_mouse,
            .on_event = EventHandler.bind(tabbar, TabBar.handle_event),
        });
    }

    fn on_mouse(self: *@This(), _: *ButtonType, m: tp.message) error{Exit}!bool {
        return self.tabbar.scroll_tabs(self.view, m);
    }

    fn on_click(self: *@This(), _: *ButtonType, _: Widget.Pos) void {
        // in this split
        command.executeName("focus_split", command.fmt(.{self.view})) catch {};
        command.executeName("create_new_file", .empty()) catch |e| std.log.err("new tab: {t}", .{e});
    }

    fn layout(self: *@This(), btn: *ButtonType) Widget.Layout {
        const s = &self.tabbar.tab_style;
        const padding = btn.plane.egc_chunk_width(s.padding, 0, 1) * (s.padding_left + s.padding_right);
        // with shared separators no separators of its own
        // its left one in caps mode, see Style.first_tab_left_separator
        const left_cap = !self.boundaries.first or s.first_tab_left_separator;
        const caps = if (s.tab_mode == .caps)
            (if (left_cap) btn.plane.egc_chunk_width(s.selected_left, 0, 1) else 0) + btn.plane.egc_chunk_width(s.selected_right, 0, 1)
        else
            0;
        const boundaries = self.tabbar.own_boundaries_width(btn.plane, self.boundaries);
        return .{ .static = caps + padding + btn.plane.egc_chunk_width(btn.opts.label, 0, 1) + boundaries };
    }

    fn render(self: *@This(), btn: *ButtonType, theme: *const Widget.Theme) bool {
        const s = &self.tabbar.tab_style;
        const plane = &btn.plane;
        plane.set_base_style(theme.editor);
        plane.erase();
        plane.home();
        plane.set_style(.{ .fg = s.selected_fg.from_theme(theme), .bg = s.selected_bg.from_theme(theme) });
        plane.fill(" ");
        plane.home();
        // after its shared separator on the left
        if (self.boundaries.left) plane.cursor_move_yx(0, @intCast(self.tabbar.boundary_width(plane.*)));
        const caps = s.tab_mode == .caps;
        plane.set_style(.{ .fg = s.selected_left_fg.from_theme(theme), .bg = s.selected_left_bg.from_theme(theme) });
        if (caps and (!self.boundaries.first or s.first_tab_left_separator)) put_glyph(plane, s.selected_left, s.selected_left_fg_transparent, .normal);
        // hovered, as the menu button
        const fg = if (btn.hover) theme.statusbar_hover.fg orelse s.selected_fg.from_theme(theme) else s.selected_fg.from_theme(theme);
        plane.set_base_style(.{ .fg = theme.editor.fg, .bg = s.selected_bg.from_theme(theme) });
        plane.set_style(.{ .fg = fg });
        for (0..s.padding_left) |_| _ = plane.putstr(s.padding) catch {};
        _ = plane.putstr(btn.opts.label) catch {};
        for (0..s.padding_right) |_| _ = plane.putstr(s.padding) catch {};
        plane.set_base_style(theme.editor);
        plane.set_style(.{ .fg = s.selected_right_fg.from_theme(theme), .bg = s.selected_right_bg.from_theme(theme) });
        if (caps) put_glyph(plane, s.selected_right, s.selected_right_fg_transparent, .normal);
        self.tabbar.draw_own_boundaries(plane, Widget.to(btn), self.boundaries, self.view, theme);
        return false;
    }
};

const drop_target = struct {
    tabbar: *TabBar,
    view: usize,
    on_event: ?EventHandler = null,

    const ButtonType = Button.Options(@This()).ButtonType;

    fn create(
        tabbar: *TabBar,
        parent: Plane,
        view: usize,
    ) !Widget {
        return Button.create_widget(@This(), tabbar.allocator, parent, .{
            .ctx = .{ .tabbar = tabbar, .view = view },
            .label = &.{},
            .on_layout = @This().layout,
            .on_render = @This().render,
            .on_mouse = @This().on_mouse,
            .on_event = EventHandler.bind(tabbar, TabBar.handle_event),
            .cursor = .default,
            .drag_tolerance = .none,
        });
    }

    fn render(self: *@This(), btn: *ButtonType, theme: *const Widget.Theme) bool {
        btn.plane.set_base_style(theme.editor);
        btn.plane.erase();
        btn.plane.home();
        btn.plane.set_style(.{
            .fg = self.tabbar.bar_fg(self.view).from_theme(theme),
            .bg = self.tabbar.bar_bg(self.view).from_theme(theme),
        });
        btn.plane.fill(" ");
        btn.plane.home();
        return false;
    }

    fn layout(_: *@This(), _: *ButtonType) Widget.Layout {
        return .dynamic;
    }

    fn on_mouse(self: *@This(), _: *ButtonType, m: tp.message) error{Exit}!bool {
        return self.tabbar.scroll_tabs(self.view, m);
    }
};

const spacer = struct {
    plane: Plane,
    layout_: Widget.Layout,
    on_event: ?EventHandler,
    style: *const Style,
    view: usize,
    /// the tab bar it separates tabs of, which scrolls with the mouse wheel over it
    tabbar: ?*TabBar,
    /// in shared mode, a shared separator part of no tab, see
    /// Style.shared_spacer_part_of: where it is in the widgets of its split
    shared_index: ?usize,

    const Self = @This();

    fn create(
        allocator: std.mem.Allocator,
        parent: Plane,
        style: *const Style,
        view: usize,
        event_handler: ?EventHandler,
        tabbar: ?*TabBar,
        shared_index: ?usize,
    ) @import("widget.zig").CreateError!Widget {
        const self: *Self = try allocator.create(Self);
        errdefer allocator.destroy(self);
        self.* = .{
            .plane = try Plane.init(&(Widget.Box{}).opts(@typeName(Self)), parent),
            .layout_ = undefined,
            .on_event = event_handler,
            .style = style,
            .view = view,
            .tabbar = tabbar,
            .shared_index = shared_index,
        };
        // a shared separator as wide as those the tabs draw
        const shared_width: ?usize = if (shared_index != null) if (tabbar) |t| t.boundary_width(self.plane) else null else null;
        self.layout_ = .{ .static = shared_width orelse self.plane.egc_chunk_width(style.spacer, 0, 1) };
        return Widget.to(self);
    }

    pub fn deinit(self: *Self, allocator: std.mem.Allocator) void {
        self.plane.deinit();
        allocator.destroy(self);
    }

    pub fn layout(self: *Self) Widget.Layout {
        return self.layout_;
    }

    pub fn render(self: *Self, theme: *const Widget.Theme) bool {
        self.plane.set_base_style(theme.editor);
        self.plane.erase();
        self.plane.home();
        if (self.shared_index) |index| if (self.tabbar) |tabbar| {
            const w = Widget.to(self);
            const left = tabbar.boundary_side(tabbar.side_at(w, index, self.view, .before), self.view);
            const right = tabbar.boundary_side(tabbar.side_at(w, index, self.view, .after), self.view);
            tabbar.draw_boundary(&self.plane, 0, self.plane.dim_x(), left, right, self.view, theme);
            return false;
        };
        const focused = is_active_view(self.view);
        const fg = if (focused) self.style.spacer_fg else self.style.unfocused_spacer_fg;
        const bg = if (focused) self.style.spacer_bg else self.style.unfocused_spacer_bg;
        self.plane.set_style(.{
            .fg = fg.from_theme(theme),
            .bg = bg.from_theme(theme),
        });
        self.plane.fill(" ");
        self.plane.home();
        _ = self.plane.putstr(self.style.spacer) catch {};
        return false;
    }

    pub fn receive(self: *Self, from: tp.pid_ref, m: tp.message) error{Exit}!bool {
        if (try m.match(.{ MouseEvent.Type.drag, tp.more }) or try m.match(.{ MouseEvent.Type.release, tp.more })) {
            if (self.on_event) |h| h.send(from, m) catch {};
            return true;
        }
        if (self.tabbar) |tabbar| return tabbar.scroll_tabs(self.view, m);
        return false;
    }
};

pub const colors = enum {
    default_bg,
    default_fg,
    active_bg,
    active_fg,
    inactive_bg,
    inactive_fg,
    selected_bg,
    selected_fg,
    unfocused_active_bg,
    unfocused_active_fg,
    unfocused_inactive_bg,
    unfocused_inactive_fg,
    bar_bg,
    bar_fg,

    // the colors of the gutter, of the theme entries without editor_
    gutter_bg,
    gutter_fg,
    gutter_active_bg,
    gutter_active_fg,
    gutter_modified_bg,
    gutter_modified_fg,
    gutter_added_bg,
    gutter_added_fg,
    gutter_deleted_bg,
    gutter_deleted_fg,
    diff_gutter_inserted_line_bg,
    diff_gutter_inserted_line_fg,
    diff_gutter_removed_line_bg,
    diff_gutter_removed_line_fg,

    Error,
    Warning,
    Information,
    Hint,

    pub fn from_theme(color: colors, theme: *const Widget.Theme) ?Widget.Theme.Color {
        return switch (color) {
            .default_bg => theme.editor.bg,
            .default_fg => theme.editor.fg,
            .active_bg => theme.tab_active.bg,
            .active_fg => theme.tab_active.fg,
            .inactive_bg => theme.tab_inactive.bg,
            .inactive_fg => theme.tab_inactive.fg,
            .selected_bg => theme.tab_selected.bg,
            .selected_fg => theme.tab_selected.fg,
            .unfocused_active_bg => theme.tab_unfocused_active.bg,
            .unfocused_active_fg => theme.tab_unfocused_active.fg,
            .unfocused_inactive_bg => theme.tab_unfocused_inactive.bg,
            .unfocused_inactive_fg => theme.tab_unfocused_inactive.fg,
            .bar_bg => theme.tab_bar.bg,
            .bar_fg => theme.tab_bar.fg,
            .gutter_bg => theme.editor_gutter.bg,
            .gutter_fg => theme.editor_gutter.fg,
            .gutter_active_bg => theme.editor_gutter_active.bg,
            .gutter_active_fg => theme.editor_gutter_active.fg,
            .gutter_modified_bg => theme.editor_gutter_modified.bg,
            .gutter_modified_fg => theme.editor_gutter_modified.fg,
            .gutter_added_bg => theme.editor_gutter_added.bg,
            .gutter_added_fg => theme.editor_gutter_added.fg,
            .gutter_deleted_bg => theme.editor_gutter_deleted.bg,
            .gutter_deleted_fg => theme.editor_gutter_deleted.fg,
            .diff_gutter_inserted_line_bg => theme.diff_editor_gutter_inserted_line.bg,
            .diff_gutter_inserted_line_fg => theme.diff_editor_gutter_inserted_line.fg,
            .diff_gutter_removed_line_bg => theme.diff_editor_gutter_removed_line.bg,
            .diff_gutter_removed_line_fg => theme.diff_editor_gutter_removed_line.fg,
            .Error => theme.editor_error.fg,
            .Warning => theme.editor_warning.fg,
            .Information => theme.editor_information.fg,
            .Hint => theme.editor_hint.fg,
        };
    }
};

pub const GlyphBackground = enum { normal, transparent };

pub fn put_glyph(plane: *Plane, glyph: []const u8, fg_transparent: bool, background: GlyphBackground) void {
    const old_fgt = plane.style.glyph_alpha_from_bg;
    const old_bgt = plane.style.bg_transparent;
    defer plane.style.glyph_alpha_from_bg = old_fgt;
    defer plane.style.bg_transparent = old_bgt;
    plane.style.glyph_alpha_from_bg = fg_transparent;
    plane.style.bg_transparent = background == .transparent;
    _ = plane.putstr(glyph) catch {};
}
