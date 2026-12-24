#include <filesystem>
#include <csignal>
#include <unistd.h>
using namespace std;
using namespace std::filesystem;
#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

#include "desktop_multi_window/desktop_multi_window_plugin.h"

// Route GTK delete-event (X / Alt+F4) to SIGINT so setupSignalHandlers in
// main.dart runs BinaryProvider.onShutdown — same trick as the macOS
// AppDelegate. Without this, window-close leaves bitwindowd orphaned.
static gboolean on_window_delete_event(GtkWidget* /*w*/, GdkEvent* /*e*/, gpointer /*d*/) {
  static gboolean terminating = FALSE;
  if (terminating) return FALSE;
  terminating = TRUE;
  kill(getpid(), SIGINT);
  return TRUE;
}

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // The registry key of the chain this process shows, or null in BitWindow.
  gchar* chain;
  GtkWindow* window;
  FlMethodChannel* launch_channel;
  FlMethodChannel* titlebar_channel;
  // The tint of the header bar, or null for the system colour.
  GtkCssProvider* titlebar_css;
  // Command lines of later launches, held until Dart listens.
  GPtrArray* pending;
  gboolean listening;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Starts this executable with [args], with a launch context so the new window can take focus.
static gboolean launch_self(FlValue* args, GError** error) {
  const gchar* appimage = g_getenv("APPIMAGE");
  g_autofree gchar* exe = appimage != nullptr && appimage[0] != '\0'
                              ? g_strdup(appimage)
                              : g_file_read_link("/proc/self/exe", error);
  if (exe == nullptr) {
    return FALSE;
  }
  g_autoptr(GString) line = g_string_new(nullptr);
  g_autofree gchar* quoted_exe = g_shell_quote(exe);
  g_string_append(line, quoted_exe);
  for (size_t i = 0; i < fl_value_get_length(args); i++) {
    g_autofree gchar* arg =
        g_shell_quote(fl_value_get_string(fl_value_get_list_value(args, i)));
    g_string_append_c(line, ' ');
    g_string_append(line, arg);
  }
  // A desktop entry Exec line reads % as a field code.
  g_string_replace(line, "%", "%%", 0);

  g_autoptr(GAppInfo) info = g_app_info_create_from_commandline(
      line->str, nullptr, G_APP_INFO_CREATE_SUPPORTS_STARTUP_NOTIFICATION,
      error);
  if (info == nullptr) {
    return FALSE;
  }
  g_autoptr(GdkAppLaunchContext) context =
      gdk_display_get_app_launch_context(gdk_display_get_default());
  // The engine switches of a debug run belong to this process alone.
  g_auto(GStrv) env = g_get_environ();
  for (gchar** e = env; *e != nullptr; e++) {
    if (g_str_has_prefix(*e, "FLUTTER_ENGINE_SWITCH")) {
      g_autofree gchar* name = g_strndup(*e, strcspn(*e, "="));
      g_app_launch_context_unsetenv(G_APP_LAUNCH_CONTEXT(context), name);
    }
  }
  return g_app_info_launch(info, nullptr, G_APP_LAUNCH_CONTEXT(context), error);
}

// Asks the running app of [id] to quit, if one runs.
static void quit_app(GDBusConnection* bus, const gchar* id) {
  g_autoptr(GString) path = g_string_new(nullptr);
  g_auto(GStrv) parts = g_strsplit(id, ".", -1);
  for (gchar** part = parts; *part != nullptr; part++) {
    g_string_append_c(path, '/');
    if (g_ascii_isdigit((*part)[0])) {
      g_string_append_c(path, '_');
    }
    g_string_append(path, *part);
  }
  g_string_replace(path, "-", "_", 0);
  GVariant* reply = g_dbus_connection_call_sync(
      bus, id, path->str, "org.gtk.Actions", "Activate",
      g_variant_new("(sava{sv})", "quit", nullptr, nullptr), nullptr,
      G_DBUS_CALL_FLAGS_NO_AUTO_START, 2000, nullptr, nullptr);
  if (reply != nullptr) {
    g_variant_unref(reply);
  }
}

static gboolean is_string_list(FlValue* args) {
  if (fl_value_get_type(args) != FL_VALUE_TYPE_LIST) {
    return FALSE;
  }
  for (size_t i = 0; i < fl_value_get_length(args); i++) {
    if (fl_value_get_type(fl_value_get_list_value(args, i)) !=
        FL_VALUE_TYPE_STRING) {
      return FALSE;
    }
  }
  return TRUE;
}

// Answers Dart: launch(args), listen() for later command lines, and quitChains(keys).
static void launch_method_cb(FlMethodChannel* channel, FlMethodCall* call,
                             gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  if (g_strcmp0(method, "listen") == 0) {
    self->listening = TRUE;
    for (guint i = 0; i < self->pending->len; i++) {
      fl_method_channel_invoke_method(
          channel, "commandLine",
          static_cast<FlValue*>(g_ptr_array_index(self->pending, i)), nullptr,
          nullptr, nullptr);
    }
    g_ptr_array_set_size(self->pending, 0);
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  if (g_strcmp0(method, "launch") != 0 && g_strcmp0(method, "quitChains") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  if (!is_string_list(args)) {
    fl_method_call_respond_error(call, "bad_args", "takes a list of strings",
                                 nullptr, nullptr);
    return;
  }
  g_autoptr(GError) error = nullptr;
  if (g_strcmp0(method, "quitChains") == 0) {
    g_autoptr(GDBusConnection) bus =
        g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
    const gchar* own = g_application_get_application_id(G_APPLICATION(self));
    for (size_t i = 0; bus != nullptr && i < fl_value_get_length(args); i++) {
      g_autofree gchar* id = g_strdup_printf(
          "%s.%s", own, fl_value_get_string(fl_value_get_list_value(args, i)));
      quit_app(bus, id);
    }
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  if (!launch_self(args, &error)) {
    fl_method_call_respond_error(call, "launch_failed", error->message,
                                 nullptr, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

// setColor(argb) tints the header bar; setColor(null) restores the system colour.
static void titlebar_method_cb(FlMethodChannel* channel, FlMethodCall* call, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (g_strcmp0(fl_method_call_get_name(call), "setColor") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  GtkWidget* bar = self->window != nullptr ? gtk_window_get_titlebar(self->window) : nullptr;
  if (bar != nullptr) {
    GtkStyleContext* context = gtk_widget_get_style_context(bar);
    if (self->titlebar_css != nullptr) {
      gtk_style_context_remove_provider(context, GTK_STYLE_PROVIDER(self->titlebar_css));
      g_clear_object(&self->titlebar_css);
    }
    FlValue* args = fl_method_call_get_args(call);
    if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_INT) {
      const guint32 rgb = static_cast<guint32>(fl_value_get_int(args)) & 0xffffff;
      // Light text on a dark bar.
      const guint32 luma = 299 * ((rgb >> 16) & 0xff) + 587 * ((rgb >> 8) & 0xff) + 114 * (rgb & 0xff);
      const guint32 text = luma < 128000 ? 0xffffff : 0x000000;
      g_autofree gchar* css = g_strdup_printf(
          "headerbar, headerbar:backdrop { background-image: none; background-color: #%06x; color: #%06x; }", rgb,
          text);
      self->titlebar_css = gtk_css_provider_new();
      gtk_css_provider_load_from_data(self->titlebar_css, css, -1, nullptr);
      gtk_style_context_add_provider(context, GTK_STYLE_PROVIDER(self->titlebar_css),
                                     GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    }
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  if (self->launch_channel != nullptr) {
    if (self->window != nullptr) {
      gtk_window_present(self->window);
    }
    return;
  }
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  g_object_add_weak_pointer(G_OBJECT(window), reinterpret_cast<gpointer*>(&self->window));

  const gchar* app_id = g_application_get_application_id(application);
  if (self->chain != nullptr) {
    // The icon the desktop entry of the chain app installs.
    gtk_window_set_icon_name(window, app_id);
  } else {
    const string iconFilename = "assets/bitwindow.png";
    path execDir = canonical(read_symlink("/proc/self/exe")).parent_path();
    path iconPath = execDir / "data/flutter_assets" / iconFilename;
    gtk_window_set_icon_from_file(GTK_WINDOW(window), iconPath.c_str(), NULL);
  }

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    // A chain app titles its window from Dart.
    if (self->chain == nullptr) {
      gtk_header_bar_set_title(header_bar, "BitWindow");
    }
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "BitWindow");
  }

  gtk_window_set_default_size(window, 1280, 720);
  gtk_widget_show(GTK_WIDGET(window));

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_enable_impeller(project, FALSE);
  fl_dart_project_set_dart_entrypoint_arguments(project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  desktop_multi_window_plugin_set_window_created_callback([](FlPluginRegistry* registry){
    fl_register_plugins(registry);
  });

  FlPluginRegistrar* registrar = fl_plugin_registry_get_registrar_for_plugin(
      FL_PLUGIN_REGISTRY(view), "BitwindowLaunch");
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->launch_channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "bitwindow/launch",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->launch_channel,
                                            launch_method_cb, self, nullptr);
  self->titlebar_channel = fl_method_channel_new(
      fl_plugin_registrar_get_messenger(registrar), "bitwindow/titlebar",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->titlebar_channel,
                                            titlebar_method_cb, self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));

  // A chain window closes like any window; it owns no daemons.
  if (self->chain == nullptr) {
    g_signal_connect(window, "delete-event", G_CALLBACK(on_window_delete_event), NULL);
  } else {
    g_autoptr(GSimpleAction) quit = g_simple_action_new("quit", nullptr);
    g_signal_connect_swapped(quit, "activate", G_CALLBACK(g_application_quit),
                             application);
    g_action_map_add_action(G_ACTION_MAP(application), G_ACTION(quit));
  }
}

// Implements GApplication::command_line. The first command line starts the app; a later one,
// from a second launch, goes to Dart as commandLine(args).
static gint my_application_command_line(GApplication* application,
                                        GApplicationCommandLine* command_line) {
  MyApplication* self = MY_APPLICATION(application);
  gint argc = 0;
  g_auto(GStrv) argv =
      g_application_command_line_get_arguments(command_line, &argc);
  if (self->launch_channel == nullptr) {
    self->dart_entrypoint_arguments = g_strdupv(argv + 1);
    g_application_activate(application);
    return 0;
  }

  g_autoptr(FlValue) args = fl_value_new_list();
  for (gint i = 1; i < argc; i++) {
    fl_value_append_take(args, fl_value_new_string(argv[i]));
  }
  if (self->listening) {
    fl_method_channel_invoke_method(self->launch_channel, "commandLine", args,
                                    nullptr, nullptr, nullptr);
  } else {
    g_ptr_array_add(self->pending, fl_value_ref(args));
  }
  if (self->window != nullptr) {
    gtk_window_present(self->window);
  }
  return 0;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  //MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_pointer(&self->chain, g_free);
  g_clear_object(&self->launch_channel);
  g_clear_object(&self->titlebar_channel);
  g_clear_object(&self->titlebar_css);
  g_clear_pointer(&self->pending, g_ptr_array_unref);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->pending =
      g_ptr_array_new_with_free_func(reinterpret_cast<GDestroyNotify>(fl_value_unref));
}

// The app id of this process. A non-zero port offset marks another instance,
// and a chain process is an app of its own, so each gets its own id.
static gchar* application_id(const gchar* chain) {
  GString* id = g_string_new(APPLICATION_ID);
  const gchar* offset = g_getenv("BITWINDOW_PORT_OFFSET");
  if (offset != nullptr && offset[0] != '\0' && g_strcmp0(offset, "0") != 0) {
    g_string_append_printf(id, ".p%s", offset);
  }
  if (chain != nullptr) {
    g_string_append_printf(id, ".%s", chain);
  }
  return g_string_free(id, FALSE);
}

MyApplication* my_application_new(const gchar* chain) {
  g_autofree gchar* id = application_id(chain);
  if (!g_application_id_is_valid(id)) {
    g_printerr("Invalid app id %s: check BITWINDOW_PORT_OFFSET and --sidechain-window\n", id);
    return nullptr;
  }

  // The desktop maps a window to its .desktop file by the program name.
  g_set_prgname(id);

  MyApplication* self = MY_APPLICATION(g_object_new(
      my_application_get_type(), "application-id", id, "flags",
      G_APPLICATION_HANDLES_COMMAND_LINE, nullptr));
  self->chain = g_strdup(chain);
  return self;
}
