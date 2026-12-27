#include "my_application.h"

#ifdef __GLIBC__
#include <malloc.h>
#endif

int main(int argc, char** argv) {
#ifdef __GLIBC__
  // Every video brings a dozen threads, and each may get a heap of its own
  // that is never given back: 50 videos cost over 500 MB that way.
  mallopt(M_ARENA_MAX, 2);
#endif
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
