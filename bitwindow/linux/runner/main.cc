#include <dlfcn.h>
#include <fcntl.h>
#include <glib/gstdio.h>
#include <string.h>
#include <unistd.h>

#include "my_application.h"

// Flutter's libepoxy opens libGLESv2.so.2 by name and aborts if it is absent.
// A loaded copy satisfies that lookup, so try the system copy, then the bundle.
static gboolean load_gles() {
  if (dlopen("libGLESv2.so.2", RTLD_NOW | RTLD_GLOBAL) != nullptr) {
    return TRUE;
  }

  g_autoptr(GError) error = nullptr;
  g_autofree gchar* exe = g_file_read_link("/proc/self/exe", &error);
  if (exe == nullptr) {
    g_critical("Failed to find the executable: %s", error->message);
    return FALSE;
  }
  g_autofree gchar* dir = g_path_get_dirname(exe);
  g_autofree gchar* bundled =
      g_build_filename(dir, "lib", "gles", "libGLESv2.so.2", nullptr);
  if (dlopen(bundled, RTLD_NOW | RTLD_GLOBAL) == nullptr) {
    g_critical("Failed to load libGLESv2.so.2: %s", dlerror());
    return FALSE;
  }
  return TRUE;
}

// The value of the last --<name>=<value> in argv, or null.
static const gchar* flag(int argc, char** argv, const gchar* name) {
  g_autofree gchar* prefix = g_strdup_printf("--%s=", name);
  const gchar* value = nullptr;
  for (int i = 1; i < argc; i++) {
    if (g_str_has_prefix(argv[i], prefix)) {
      value = argv[i] + strlen(prefix);
    }
  }
  return value;
}

// The log is emptied at the start once it grows past this size.
static const off_t max_log_bytes = 20 * 1024 * 1024;

// Appends stdout and stderr to [path].
static void log_to(const gchar* path) {
  g_autofree gchar* dir = g_path_get_dirname(path);
  g_mkdir_with_parents(dir, 0700);
  GStatBuf st;
  int flags = g_stat(path, &st) == 0 && st.st_size > max_log_bytes ? O_TRUNC : 0;
  int fd = open(path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | flags, 0600);
  if (fd < 0) {
    g_warning("Failed to open the log %s", path);
    return;
  }
  dup2(fd, STDOUT_FILENO);
  dup2(fd, STDERR_FILENO);
  close(fd);
}

int main(int argc, char** argv) {
  if (!load_gles()) {
    return 1;
  }

  const gchar* log = flag(argc, argv, "log");
  if (log != nullptr) {
    log_to(log);
  }

  const gchar* chain = flag(argc, argv, "sidechain-window");
  // A chain app runs in a session of its own, apart from the process that started it.
  if (chain != nullptr) {
    setsid();
  }

  g_autoptr(MyApplication) app = my_application_new(chain);
  if (app == nullptr) {
    return 1;
  }
  return g_application_run(G_APPLICATION(app), argc, argv);
}
