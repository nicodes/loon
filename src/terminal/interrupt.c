/* Process-wide interrupt trap behind loon_terminal::interrupt_trap.
 *
 * POSIX: SIGINT, SIGTERM and SIGHUP. Windows: Ctrl+C, Ctrl+Break, console close, logoff and shutdown.
 * A handler only records the first interruption in a flag; the application polls it from its own
 * thread, so the handlers are safe to run on any thread and in any order relative to other threads
 * the application starts. A second interruption before the first was cleared restores the default
 * action, so an application that never polls can still be stopped.
 *
 * Kinds: 0 none, 1 interrupt, 2 terminate, 3 hangup, 4 break.
 */
#include <stdint.h>

#ifdef _WIN32
#include <windows.h>
static volatile LONG pending_kind = 0;
static volatile LONG reported_kind = 0;
static volatile LONG trap_depth = 0;
#else
#include <signal.h>
#include <string.h>
static volatile sig_atomic_t pending_kind = 0;
static volatile sig_atomic_t reported_kind = 0;
static int trap_depth = 0;
static struct sigaction previous_int, previous_term, previous_hup;
#endif

#ifdef _WIN32
static BOOL WINAPI on_control(DWORD type) {
    LONG kind;
    switch (type) {
    case CTRL_C_EVENT: kind = 1; break;
    case CTRL_BREAK_EVENT: kind = 4; break;
    case CTRL_CLOSE_EVENT: kind = 3; break;
    case CTRL_LOGOFF_EVENT:
    case CTRL_SHUTDOWN_EVENT: kind = 2; break;
    default: return FALSE;
    }
    if (pending_kind != 0) return FALSE;
    pending_kind = kind;
    if (kind == 3 || kind == 2) {
        /* Windows ends the process when this handler returns. Hold it until the application has
         * restored the console and released its trap, up to the system's own five second limit. */
        for (int waited = 0; waited < 4500 && trap_depth > 0; waited += 10) Sleep(10);
    }
    return TRUE;
}

int32_t loon_interrupt_trap(void) {
    if (trap_depth == 0) {
        pending_kind = 0;
        reported_kind = 0;
        if (!SetConsoleCtrlHandler(on_control, TRUE)) return 0;
    }
    trap_depth++;
    return 1;
}

void loon_interrupt_release(void) {
    if (trap_depth <= 0) return;
    if (--trap_depth == 0) SetConsoleCtrlHandler(on_control, FALSE);
}
#else
static void on_signal(int number) {
    int kind = number == SIGINT ? 1 : number == SIGTERM ? 2 : 3;
    if (pending_kind != 0) {
        signal(number, SIG_DFL);
        raise(number);
        return;
    }
    pending_kind = kind;
}

int32_t loon_interrupt_trap(void) {
    if (trap_depth == 0) {
        struct sigaction action;
        memset(&action, 0, sizeof action);
        action.sa_handler = on_signal;
        sigemptyset(&action.sa_mask);
        pending_kind = 0;
        reported_kind = 0;
        if (sigaction(SIGINT, &action, &previous_int) != 0) return 0;
        if (sigaction(SIGTERM, &action, &previous_term) != 0) {
            sigaction(SIGINT, &previous_int, NULL);
            return 0;
        }
        if (sigaction(SIGHUP, &action, &previous_hup) != 0) {
            sigaction(SIGINT, &previous_int, NULL);
            sigaction(SIGTERM, &previous_term, NULL);
            return 0;
        }
    }
    trap_depth++;
    return 1;
}

void loon_interrupt_release(void) {
    if (trap_depth <= 0) return;
    if (--trap_depth == 0) {
        sigaction(SIGINT, &previous_int, NULL);
        sigaction(SIGTERM, &previous_term, NULL);
        sigaction(SIGHUP, &previous_hup, NULL);
    }
}
#endif

/* The first interruption since the trap was last started, or 0. It stays set until cleared. */
int32_t loon_interrupt_pending(void) { return (int32_t)pending_kind; }

/* The pending interruption once, so an event loop reports it a single time. */
int32_t loon_interrupt_take(void) {
    if (pending_kind == 0 || reported_kind != 0) return 0;
    reported_kind = pending_kind;
    return (int32_t)pending_kind;
}

void loon_interrupt_clear(void) {
    pending_kind = 0;
    reported_kind = 0;
}

/* Record an interruption as if it had been signalled, for shutdown requests from the application. */
void loon_interrupt_request(int32_t kind) {
    if (kind >= 1 && kind <= 4 && pending_kind == 0) pending_kind = kind;
}

int32_t loon_interrupt_depth(void) { return (int32_t)trap_depth; }
