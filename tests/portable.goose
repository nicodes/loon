import platform;
import loon from "..";
import std;

fn main() {
    let options = loon_terminal::options();
    assert(options.size == loon::TerminalSize { 80, 24 });
    print("Portable Loon backend initialized");
}
