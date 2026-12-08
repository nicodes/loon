import platform.loon;
import loon from "../..";
import loon.terminal;
import os;
import std;

struct FileListing {
    success: bool,
    length:  i32,
    names:   u8[8192] = [0; 8192],
}

root struct Picker {
    entries: u8[>..]         = [],
    state:   loon::ListState = loon::ListState { .. },
    loading: bool            = false,
    success: bool            = false,
    chosen:  u8[>..]         = [],
}

thread_fn read_directory() {
    var found: u8[>..] = [];
    let success = list_dir(".", found);
    // Keep whole names within the example's result budget.
    var end = min(found.len, 8192);
    while end > 0 && found[end - 1] != '\n' { end--; }
    var listing = FileListing { success: success, length: end as! i32, .. };
    for index in end { listing.names[index] = found[index]; }
    qput(listing);
}

fn poll() -> loon_terminal::EffectCompletion<FileListing> {
    let listing, ready = qpoll<FileListing>();
    return if ready { loon_terminal::EffectCompletion<FileListing>.Ready { listing } }
           else { loon_terminal::EffectCompletion<FileListing>.Pending };
}

fn load(picker: Picker&) {
    if picker.loading { return; }
    picker.loading = true;
    thread_spawn(read_directory);
}

fn names(text: const u8[:]) -> const u8[:][>..] {
    var entries: (const u8[:])[>..] = [];
    var start = 0;
    for byte, index in text {
        if byte == '\n' {
            entries.push(text[start..index]);
            start = index + 1;
        }
    }
    return entries;
}

fn update(picker: Picker&, _context: loon_terminal::EventLoop&, event: loon_terminal::AppEvent<FileListing>,
    _payload: const u8[:]) -> loon_terminal::LoopAction {
    match event {
        Effect listing => {
            picker.entries.clear();
            picker.entries.append(listing.value.names[..listing.value.length]);
            picker.state = loon::ListState { .. };
            picker.loading = false;
            picker.success = listing.value.success;
            return loon_terminal::LoopAction.Draw;
        },
        Terminal terminal => {
            match terminal.event {
                Key pressed => {
                    let key = pressed.key;
                    if key.action == loon_terminal::KeyAction.Release { return loon_terminal::LoopAction.Wait; }
                    if key.scalar == 'q' || key.code == loon_terminal::KeyCode.Escape { return loon_terminal::LoopAction.Quit; }
                    if key.scalar == 'r' { load(picker); return loon_terminal::LoopAction.Draw; }
                    let entries = names(picker.entries[..]);
                    if key.code == loon_terminal::KeyCode.Down || key.code == loon_terminal::KeyCode.Up {
                        loon::list_move(picker.state, entries.len, if key.code == loon_terminal::KeyCode.Up { -1 } else { 1 });
                        return loon_terminal::LoopAction.Draw;
                    }
                    if key.code == loon_terminal::KeyCode.Enter && picker.state.selected >= 0 && picker.state.selected < entries.len {
                        picker.chosen.clear();
                        picker.chosen.append(entries[picker.state.selected]);
                        return loon_terminal::LoopAction.Draw;
                    }
                },
                _ => {},
            }
            return loon_terminal::LoopAction.Wait;
        },
    }
}

fn paint(picker: Picker&, frame: loon::Frame&) {
    let body = loon::panel(frame, frame.area, " Files in this directory ");
    let status = if picker.loading { "Loading directory…" }
                 else if !picker.success { "Could not read directory." }
                 else if picker.chosen.len > 0 { picker.chosen[..] }
                 else { "↑/↓ select · Enter choose · r reload · q quit" };
    loon::text(frame, body, body.x, body.y, status);
    loon::list(frame, loon::Rect { body.x, body.y + 1, body.width, max(0, body.height - 1) },
        names(picker.entries[..]), picker.state);
}

fn main() {
    let arguments = args();
    if arguments.len == 2 && arguments[1] == "--check" {
        let worker = thread_spawn(read_directory);
        let listing, ready = qget<FileListing>(5000);
        assert(ready && listing.success && listing.length > 0 && thread_wait(worker));
        print("Picker worker returned a typed directory listing");
        return;
    }
    var picker = Picker { .. };
    var context = loon_terminal::EventLoop { .. };
    assert(loon_terminal::run() { session =>
        load(picker);
        loon_terminal::run_effects<FileListing>(session, picker, context, poll, update, paint)
    });
}
