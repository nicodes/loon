namespace loon;

// Live terminal sessions: `loon_terminal::options`, `run`, `run_attached` and the interruption trap. Import
// it after the application's generated `platform/loon.goose` (`import platform.loon;`), which selects the
// operating-system backend this file names. Programs that only draw frames, test headlessly or compare
// output import `loon` alone.
import .src.terminal.live;
