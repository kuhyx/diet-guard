// Ends with 1 when X may flip a window of this screen instead of copying it: a
// shown window over the whole screen that Composite does not redirect. A flip
// that does not wait for the monitor hangs the nouveau driver (Xid 56).
// Ends with 2 when no window covers the screen.
#include <X11/Xlib.h>
#include <X11/extensions/Xcomposite.h>
#include <stdio.h>

static int failed;

static int on_error(Display* display, XErrorEvent* event) {
  failed = 1;
  return 0;
}

int main(void) {
  Display* display = XOpenDisplay(NULL);
  if (!display) return 2;
  XSetErrorHandler(on_error);
  Window root = DefaultRootWindow(display), parent, *windows;
  XWindowAttributes screen, window;
  unsigned count;
  int covering = 0, direct = 0;
  XGetWindowAttributes(display, root, &screen);
  XQueryTree(display, root, &root, &parent, &windows, &count);
  for (unsigned i = 0; i < count; i++) {
    if (!XGetWindowAttributes(display, windows[i], &window)) continue;
    if (window.map_state != IsViewable || window.x > 0 || window.y > 0 ||
        window.x + window.width < screen.width ||
        window.y + window.height < screen.height) {
      continue;
    }
    covering++;
    failed = 0;
    // Only a redirected window has a picture of its own.
    XCompositeNameWindowPixmap(display, windows[i]);
    XSync(display, False);
    direct += failed;
  }
  printf("%d windows over the whole screen, X may flip %d\n", covering, direct);
  return covering ? direct > 0 : 2;
}
