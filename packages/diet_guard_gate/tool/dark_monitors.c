// Shows the gate what it gets while the monitors sleep, and the user nothing.
//
// Loaded into the gate by scripts/verify_dark_monitors.sh. The window is off
// the screen and takes no input. A frame that waits for the monitor gets
// every 120th tick of it, as X ticks once a second for a dark one.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>

enum { kAway = 12000, kTicks = 120, kAsync = 1, kBlinkMs = 500 };

typedef struct {
  unsigned sequence;
} Cookie;
typedef Cookie (*Present)(void*, uint32_t, uint32_t, uint32_t, uint32_t,
                          uint32_t, int16_t, int16_t, uint32_t, uint32_t,
                          uint32_t, uint32_t, uint64_t, uint64_t, uint64_t,
                          uint32_t, const void*);

extern void* gtk_window_list_toplevels(void);
extern void gtk_widget_queue_draw(void*);
extern unsigned g_timeout_add(unsigned, int (*)(void*), void*);

void gdk_window_move_resize(void* window, int x, int y, int width,
                            int height) {
  void (*real)(void*, int, int, int, int) =
      dlsym(RTLD_NEXT, "gdk_window_move_resize");
  real(window, x + kAway, y + kAway, width, height);
}

void gdk_window_raise(void* window) {}

int XSetInputFocus(void* display, unsigned long window, int revert,
                   unsigned long time) {
  return 1;
}

static double now_ms(void) {
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return now.tv_sec * 1e3 + now.tv_nsec / 1e6;
}

// The caret of a field does this, but only in a window that has the keys.
static int blink(void* window) {
  gtk_widget_queue_draw(window);
  return 1;
}

void gdk_window_end_draw_frame(void* window, void* context) {
  static int frames;
  void (*real)(void*, void*) = dlsym(RTLD_NEXT, "gdk_window_end_draw_frame");
  if (!frames++) {
    g_timeout_add(kBlinkMs, blink, *(void**)gtk_window_list_toplevels());
  }
  // The buffer swap is in here, and with it the wait for the monitor.
  double start = now_ms();
  real(window, context);
  fprintf(stderr, "FRAME %.0f ms\n", now_ms() - start);
}

static Cookie present(const char* name, void* link, uint32_t window,
                      uint32_t pixmap, uint32_t serial, uint32_t valid,
                      uint32_t update, int16_t x, int16_t y, uint32_t crtc,
                      uint32_t wait, uint32_t idle, uint32_t options,
                      uint64_t at, uint64_t divisor, uint64_t remainder,
                      uint32_t count, const void* notifies) {
  // Mesa loads it for itself, where RTLD_NEXT does not look.
  static void* library;
  if (!library) library = dlopen("libxcb-present.so.0", RTLD_NOW);
  Present real = dlsym(library, name);
  fprintf(stderr, options & kAsync ? "PRESENT now\n" : "PRESENT at a tick\n");
  if (!(options & kAsync)) at = 0, divisor = kTicks, remainder = 0;
  return real(link, window, pixmap, serial, valid, update, x, y, crtc, wait,
              idle, options, at, divisor, remainder, count, notifies);
}

#define WRAP(name)                                                             \
  Cookie name(void* link, uint32_t window, uint32_t pixmap, uint32_t serial,   \
              uint32_t valid, uint32_t update, int16_t x, int16_t y,           \
              uint32_t crtc, uint32_t wait, uint32_t idle, uint32_t options,   \
              uint64_t at, uint64_t divisor, uint64_t remainder,               \
              uint32_t count, const void* notifies) {                          \
    return present(#name, link, window, pixmap, serial, valid, update, x, y,   \
                   crtc, wait, idle, options, at, divisor, remainder, count,   \
                   notifies);                                                  \
  }

WRAP(xcb_present_pixmap)
WRAP(xcb_present_pixmap_checked)

// The same with explicit sync, which Mesa takes where X has it (Xwayland).
typedef Cookie (*PresentSynced)(void*, uint32_t, uint32_t, uint32_t, uint32_t,
                                uint32_t, int16_t, int16_t, uint32_t, uint32_t,
                                uint32_t, uint64_t, uint64_t, uint32_t,
                                uint64_t, uint64_t, uint64_t, uint32_t,
                                const void*);
Cookie xcb_present_pixmap_synced(
    void* link, uint32_t window, uint32_t pixmap, uint32_t serial,
    uint32_t valid, uint32_t update, int16_t x, int16_t y, uint32_t crtc,
    uint32_t acquire, uint32_t release, uint64_t acquire_at,
    uint64_t release_at, uint32_t options, uint64_t at, uint64_t divisor,
    uint64_t remainder, uint32_t count, const void* notifies) {
  static void* library;
  if (!library) library = dlopen("libxcb-present.so.0", RTLD_NOW);
  PresentSynced real = dlsym(library, "xcb_present_pixmap_synced");
  fprintf(stderr, options & kAsync ? "PRESENT now\n" : "PRESENT at a tick\n");
  if (!(options & kAsync)) at = 0, divisor = kTicks, remainder = 0;
  return real(link, window, pixmap, serial, valid, update, x, y, crtc, acquire,
              release, acquire_at, release_at, options, at, divisor, remainder,
              count, notifies);
}
