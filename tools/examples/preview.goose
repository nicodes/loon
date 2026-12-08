import platform;
import loon from "../..";
import .native;

// Print a headless preview of an example: goose run tools/examples/preview.goose -- widgets map --ansi
fn main() { native_examples::preview(); }
