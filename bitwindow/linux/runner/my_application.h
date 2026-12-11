#ifndef FLUTTER_MY_APPLICATION_H_
#define FLUTTER_MY_APPLICATION_H_

#include <gtk/gtk.h>

G_DECLARE_FINAL_TYPE(MyApplication, my_application, MY, APPLICATION,
                     GtkApplication)

// Creates the app, or null when its app id is invalid. [chain] is the registry key of the chain the process
// shows, or null for BitWindow.
MyApplication* my_application_new(const gchar* chain);

#endif  // FLUTTER_MY_APPLICATION_H_
