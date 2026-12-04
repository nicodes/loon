namespace loon_terminal;

import .events;
import os;
import std;

// Identifies a key independent of modifiers and letter case.
struct KeyId { code: KeyCode, scalar: i64 = 0, number: i32 = 0 }

fn key_id(code: KeyCode) -> KeyId { return KeyId { code: code, .. }; }
fn char_id(scalar: i64) -> KeyId { return KeyId { code: KeyCode.Character, scalar: detail_fold(scalar), .. }; }
fn function_id(number: i32) -> KeyId { return KeyId { code: KeyCode.Function, number: number, .. }; }

fn detail_fold(scalar: i64) -> i64 {
    return if scalar >= 'A' && scalar <= 'Z' { scalar - 'A' + 'a' } else { scalar };
}

fn detail_key_id(key: Key) -> KeyId {
    return KeyId { key.code, if key.code == KeyCode.Character { detail_fold(key.scalar) } else { 0 }, key.number };
}

// Terminals without release reporting never say when a key goes up, so a held key is dropped when
// nothing repeats it in time. `initial_ns` applies until the first repeat arrives and should cover the
// operating system's repeat delay (typically 250 to 600 ms); `repeat_ns` applies afterwards.
struct HeldTimeouts { initial_ns: i64 = 600000000, repeat_ns: i64 = 200000000 }

struct HeldKey { id: KeyId, last: i64, repeating: bool }

// Text keys and other keys are tracked separately because a terminal may report releases for one class
// (for example arrows with the kitty protocol) and not the other.
root struct KeyTracker {
    timeouts:     HeldTimeouts = HeldTimeouts { .. },
    held:         HeldKey[>..] = [],
    pressed:      KeyId[>..]   = [],
    released:     KeyId[>..]   = [],
    release_text: bool         = false,
    release_keys: bool         = false,
}

fn detail_find_key(list: const KeyId[:], id: KeyId) -> i64 {
    for i in list.len { if list[i] == id { return i; } }
    return -1;
}

fn detail_held_index(tracker: const KeyTracker&, id: KeyId) -> i64 {
    for i in tracker.held.len { if tracker.held[i].id == id { return i; } }
    return -1;
}

fn detail_reports_releases(tracker: const KeyTracker&, id: KeyId) -> bool {
    return if id.code == KeyCode.Character { tracker.release_text } else { tracker.release_keys };
}

fn detail_release(tracker: KeyTracker&, index: i64) {
    let id = tracker.held[index].id;
    remove_at(tracker.held, index);
    if detail_find_key(tracker.released, id) < 0 { tracker.released.push(id); }
}

// Feed any event. Key events update held state and edges, losing focus releases everything.
fn tracker_event(tracker: KeyTracker&, event: Event, now: i64 = clock_ns()) {
    match event {
        Focus focus => { if !focus.focused { tracker_release_all(tracker); } },
        Key value => {
            let key = value.key;
            let id = detail_key_id(key);
            let index = detail_held_index(tracker, id);
            let text = key.code == KeyCode.Character;
            if key.action == KeyAction.Release {
                if text { tracker.release_text = true; } else { tracker.release_keys = true; }
                if index >= 0 { detail_release(tracker, index); }
                return;
            }
            // Repeat actions only come from terminals that also report releases for the key.
            if key.action == KeyAction.Repeat {
                if text { tracker.release_text = true; } else { tracker.release_keys = true; }
            }
            if index < 0 {
                tracker.held.push(HeldKey { id, now, false });
                if detail_find_key(tracker.pressed, id) < 0 { tracker.pressed.push(id); }
            } else {
                // Terminals without event types report auto-repeat as another press.
                tracker.held[index].last = now;
                tracker.held[index].repeating = true;
            }
        },
        _ => {},
    }
}

// Release keys whose repeats stopped. Call once per frame before reading edges.
fn tracker_tick(tracker: KeyTracker&, now: i64 = clock_ns()) {
    var i = 0;
    while i < tracker.held.len {
        let held = tracker.held[i];
        let limit = if held.repeating { tracker.timeouts.repeat_ns } else { tracker.timeouts.initial_ns };
        if !detail_reports_releases(tracker, held.id) && now - held.last >= limit { detail_release(tracker, i); }
        else { i += 1; }
    }
}

fn tracker_release_all(tracker: KeyTracker&) {
    while tracker.held.len > 0 { detail_release(tracker, tracker.held.len - 1); }
}

// Forget this frame's pressed and released edges. Call after the frame has been handled.
fn tracker_end_frame(tracker: KeyTracker&) {
    tracker.pressed.clear();
    tracker.released.clear();
}

fn key_down(tracker: const KeyTracker&, id: KeyId) -> bool { return detail_held_index(tracker, id) >= 0; }
fn key_pressed(tracker: const KeyTracker&, id: KeyId) -> bool { return detail_find_key(tracker.pressed, id) >= 0; }
fn key_released(tracker: const KeyTracker&, id: KeyId) -> bool { return detail_find_key(tracker.released, id) >= 0; }

// True once the terminal has reported a key release, so held state is exact rather than inferred.
fn tracker_real_releases(tracker: const KeyTracker&) -> bool { return tracker.release_text || tracker.release_keys; }
