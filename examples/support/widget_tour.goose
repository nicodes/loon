namespace widget_tour;

import .release_planner;
import .site_map;
import .theme;
import std;

const DEFAULT_NODES: loon::TreeNode[8] = [
    loon::TreeNode { 0, "Production", true },
    loon::TreeNode { 1, "API gateway", true },
    loon::TreeNode { 1, "Job workers", true },
    loon::TreeNode { 1, "Search index", true },
    loon::TreeNode { 0, "Staging", false },
    loon::TreeNode { 1, "Canary gateway", true },
    loon::TreeNode { 1, "Shadow workers", true },
    loon::TreeNode { 0, "Development", true },
];

struct Model {
    page:        i64             = 0,
    expanded:    bool[8]         = [true, true, true, true, false, true, true, true],
    selection:   loon::ListState = loon::ListState { selected: 0, .. },
    year:        i32             = 2026,
    month:       u8              = 12,
    high_detail: bool            = true,
    show_routes: bool            = true,
}

fn nodes(model: const Model&) -> loon::TreeNode[8] {
    var outline = DEFAULT_NODES;
    for i in outline.len { outline[i].expanded = model.expanded[i]; }
    return outline;
}

fn update(model: Model&, _context: loon_terminal::EventLoop&, event: loon_terminal::Event,
          _payload: const u8[:]) -> loon_terminal::LoopAction {
    var key = loon_terminal::Key { loon_terminal::KeyCode.Character, .. };
    match event {
        Key value => { key = value.key; },
        Mouse value => {
            if value.mouse.button == loon_terminal::MouseButton.WheelUp { key.code = loon_terminal::KeyCode.Up; }
            else if value.mouse.button == loon_terminal::MouseButton.WheelDown { key.code = loon_terminal::KeyCode.Down; }
        },
        _ => {},
    }
    if key.action == loon_terminal::KeyAction.Release { return loon_terminal::LoopAction.Wait; }
    if key.code == loon_terminal::KeyCode.Escape || key.scalar == 'q' || (key.modifiers.control && key.scalar == 'c') {
        return loon_terminal::LoopAction.Quit;
    }
    if key.code == loon_terminal::KeyCode.Tab {
        model.page = (model.page + (if key.modifiers.shift { 2 } else { 1 })) % 3;
        return loon_terminal::LoopAction.Draw;
    }
    let active = match model.page {
        0 => {
            var outline = nodes(model);
            let handled = loon::tree_handle(outline, model.selection, key);
            for i in outline.len { model.expanded[i] = outline[i].expanded; }
            handled
        },
        1 => {
            if key.code == loon_terminal::KeyCode.Left || key.code == loon_terminal::KeyCode.Right {
                let delta = if key.code == loon_terminal::KeyCode.Left { -1 } else { 1 };
                let period = clamp((model.year as i64) * 12 + model.month - 1 + delta, 0, 119999);
                model.year = (period / 12) as i32;
                model.month = (period % 12 + 1) as u8;
                true
            } else { false }
        },
        _ => {
            if key.code == loon_terminal::KeyCode.Enter { model.high_detail = !model.high_detail; true }
            else if key.scalar == ' ' { model.show_routes = !model.show_routes; true }
            else { false }
        },
    };
    return if active { loon_terminal::LoopAction.Draw } else { loon_terminal::LoopAction.Wait };
}

fn outline(frame: loon::Frame&, area: loon::Rect, model: const Model&) {
    var tree_area = area;
    var brief = loon::Rect { .. };
    if area.width >= 62 {
        var panes: loon::Rect[>..] = [];
        let columns: loon::Constraint[2] = [loon::Constraint.Length { 27 }, loon::Constraint.Fill { 1 }];
        loon::arrange(area, loon::Axis.Horizontal, columns, panes, loon::Layout { spacing: 1, .. });
        tree_area = panes[0];
        brief = panes[1];
    }
    let tree = example_ui::box(frame, tree_area, "Environments");
    var state = model.selection;
    let rows = nodes(model);
    loon::tree(frame, tree, rows, state, example_ui::style(), example_ui::style(example_ui::CYAN, example_ui::SELECTED, true));
    if brief.width == 0 { return; }
    var visible: i64[>..] = [];
    loon::tree_visible(rows, visible);
    let selected = visible[clamp(state.selected, 0, visible.len - 1)];
    let descriptions = ["Public production services. Expand this environment to inspect running components.",
                        "Routes client requests and records upstream errors and response latency.",
                        "Consumes queued background jobs and retries transient failures.",
                        "Builds the query index and publishes it to regional replicas.",
                        "Release candidates run here before a production rollout.",
                        "Receives a small share of staged traffic for smoke tests.",
                        "Replays staging jobs to compare results with the stable build.",
                        "Developer builds and test fixtures run independently of staging and production."];
    let notes = example_ui::box(frame, brief, rows[selected].label, example_ui::VIOLET);
    loon::paragraph(frame, notes, descriptions[selected], loon::Paragraph { style: example_ui::style(), wrap: loon::Wrap.WordTrim, .. });
}

fn paint(model: const Model&, frame: loon::Frame&) {
    loon::fill(frame, frame.area, example_ui::style(example_ui::TEXT, example_ui::BACKGROUND));
    example_ui::bar(frame, example_ui::row(frame.area, 0), "Widget tour", "F1 examples", example_ui::CYAN);
    if frame.area.height < 4 { return; }
    loon::tabs(frame, example_ui::row(frame.area, 1), ["Tree", "Calendar", "Map"], model.page, loon::Tabs {
        style:     example_ui::style(example_ui::MUTED, example_ui::BACKGROUND),
        highlight: loon::StylePatch { fg: example_ui::color(example_ui::CYAN), bg: example_ui::color(example_ui::SELECTED), bold: loon::Toggle.On, .. },
        divider:   "  ", ..
    });
    let body = loon::inner(frame.area, loon::Insets { top: 2, bottom: 1, .. });
    let controls = match model.page {
        0 => "↑/↓ select  ·  ←/→ collapse or expand",
        1 => "←/→ change month",
        _ => "Enter map detail  ·  Space routes",
    };
    example_ui::bar(frame, example_ui::row(frame.area, frame.area.height - 1), "Tab switch panel  ·  q quit", controls, example_ui::MUTED);
    match model.page {
        0 => { outline(frame, body, model); },
        1 => { release_planner_demo::paint(frame, body, model.year, model.month); },
        _ => { site_map_demo::paint(frame, body, model.high_detail, model.show_routes); },
    }
}

fn preview(page: i64) {
    var frame = loon::Frame { .. };
    assert(loon::begin(frame, 88, 22));
    let model = Model { page: page, .. };
    paint(model, frame);
    example_ui::print_preview(frame);
}
