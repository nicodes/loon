namespace loon_terminal;

import .events;

fn kind_of(value: i32) -> Interruption {
    return match value { 1 => Interruption.Interrupt, 2 => Interruption.Terminate, 3 => Interruption.Hangup,
                         4 => Interruption.Break, _ => Interruption.None };
}
