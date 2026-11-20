#include "my_application.h"

#include <string.h>

#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

#include "desktop_multi_window/desktop_multi_window_plugin.h"

// Method channel that copies raw RGBA image data to the system clipboard.
// Flutter's services Clipboard API only supports text.
static FlMethodChannel* g_clipboard_channel = nullptr;

static void clipboard_method_call_cb(FlMethodChannel* channel,
                                     FlMethodCall* method_call,
                                     gpointer user_data) {
  (void)channel;
  (void)user_data;

  if (g_strcmp0(fl_method_call_get_name(method_call), "setImage") != 0) {
    fl_method_call_respond_not_implemented(method_call, nullptr);
    return;
  }

  FlValue* args = fl_method_call_get_args(method_call);
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) {
    fl_method_call_respond_error(method_call, "invalid_arguments",
                                 "Expected a map with width, height and bytes.",
                                 nullptr, nullptr);
    return;
  }

  FlValue* width_value = fl_value_lookup_string(args, "width");
  FlValue* height_value = fl_value_lookup_string(args, "height");
  FlValue* bytes_value = fl_value_lookup_string(args, "bytes");
  if (width_value == nullptr ||
      fl_value_get_type(width_value) != FL_VALUE_TYPE_INT ||
      height_value == nullptr ||
      fl_value_get_type(height_value) != FL_VALUE_TYPE_INT ||
      bytes_value == nullptr ||
      fl_value_get_type(bytes_value) != FL_VALUE_TYPE_UINT8_LIST) {
    fl_method_call_respond_error(method_call, "invalid_arguments",
                                 "width, height and bytes are required.",
                                 nullptr, nullptr);
    return;
  }

  const gint64 width = fl_value_get_int(width_value);
  const gint64 height = fl_value_get_int(height_value);
  const size_t length = fl_value_get_length(bytes_value);
  if (width <= 0 || height <= 0 || width > 20000 || height > 20000 ||
      length < (size_t)width * (size_t)height * 4) {
    fl_method_call_respond_error(method_call, "invalid_arguments",
                                 "Invalid image dimensions or data length.",
                                 nullptr, nullptr);
    return;
  }

  GdkPixbuf* pixbuf =
      gdk_pixbuf_new(GDK_COLORSPACE_RGB, TRUE, 8, (int)width, (int)height);
  if (pixbuf == nullptr) {
    fl_method_call_respond_error(method_call, "clipboard_error",
                                 "Could not allocate the clipboard image.",
                                 nullptr, nullptr);
    return;
  }

  // Flutter sends RGBA rows without padding; GdkPixbuf may align rows.
  const guchar* source = fl_value_get_uint8_list(bytes_value);
  guchar* pixels = gdk_pixbuf_get_pixels(pixbuf);
  const size_t rowstride = (size_t)gdk_pixbuf_get_rowstride(pixbuf);
  const size_t source_stride = (size_t)width * 4;
  for (gint64 y = 0; y < height; ++y) {
    memcpy(pixels + (size_t)y * rowstride,
           source + (size_t)y * source_stride, source_stride);
  }

  GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  gtk_clipboard_set_image(clipboard, pixbuf);
  g_object_unref(pixbuf);

  fl_method_call_respond_success(method_call, nullptr, nullptr);
}

// Registers the clipboard channel on the main Flutter engine.
static void register_clipboard_channel(FlView* view) {
  FlEngine* engine = fl_view_get_engine(view);
  if (engine == nullptr) {
    return;
  }
  FlBinaryMessenger* messenger = fl_engine_get_binary_messenger(engine);
  FlMethodCodec* codec = FL_METHOD_CODEC(fl_standard_method_codec_new());
  g_clipboard_channel =
      fl_method_channel_new(messenger, "sdsremote/clipboard", codec);
  fl_method_channel_set_method_call_handler(
      g_clipboard_channel, clipboard_method_call_cb, nullptr, nullptr);
}

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Main application window. Auxiliary windows created by
// desktop_multi_window are made transient for it so window managers that
// support dialog placement (for example labwc on Wayland) center them over
// the main window.
static GtkWindow* g_main_window = nullptr;

// Re-apply centering whenever an auxiliary window is shown again after being
// hidden, so every open places it over the main window.
static void center_auxiliary_window(GtkWidget* widget, gpointer user_data) {
  if (!GTK_IS_WINDOW(widget)) {
    return;
  }
  GtkWindow* main_window = GTK_WINDOW(user_data);
  GtkWindow* window = GTK_WINDOW(widget);
  if (main_window == nullptr || window == main_window) {
    return;
  }
  gtk_window_set_transient_for(window, main_window);
  gtk_window_set_position(window, GTK_WIN_POS_CENTER_ON_PARENT);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// The size (in logical pixels) of the small icon shown in the GTK header bar.
static const int kHeaderBarIconSize = 24;

// Returns the absolute path of an application icon bundled with the Flutter
// assets (e.g. "icons/sds-remote.png"). The caller owns the returned string.
static gchar* get_app_icon_path(FlDartProject* project,
                                const gchar* filename) {
  const gchar* assets_path = fl_dart_project_get_assets_path(project);
  if (assets_path == nullptr) {
    return nullptr;
  }
  return g_build_filename(assets_path, "assets", filename, nullptr);
}

// Loads a GdkPixbuf from a bundled asset file, or nullptr if the asset is
// missing or cannot be decoded. The caller owns the returned pixbuf.
static GdkPixbuf* load_app_icon(FlDartProject* project, const gchar* filename) {
  g_autofree gchar* icon_path = get_app_icon_path(project, filename);
  if (icon_path == nullptr) {
    return nullptr;
  }

  g_autoptr(GError) error = nullptr;
  GdkPixbuf* icon = gdk_pixbuf_new_from_file(icon_path, &error);
  if (icon == nullptr) {
    g_warning("Failed to load icon from '%s': %s", icon_path, error->message);
  }
  return icon;
}

// Returns a new reference to [icon] scaled down to a square of at most [size]
// pixels, or nullptr if scaling failed. The caller owns the returned pixbuf.
static GdkPixbuf* scale_icon(GdkPixbuf* icon, int size) {
  const int width = gdk_pixbuf_get_width(icon);
  const int height = gdk_pixbuf_get_height(icon);
  if (width <= size && height <= size) {
    return GDK_PIXBUF(g_object_ref(icon));
  }
  return gdk_pixbuf_scale_simple(icon, size, size, GDK_INTERP_BILINEAR);
}

// Applies the sdsremote icon to the window so it shows up in the title bar,
// the task bar and the window switcher on Linux.
static void apply_window_icon(FlDartProject* project, GtkWindow* window,
                              GtkHeaderBar* header_bar) {
  // The full-size icon is used for the task bar and window switcher.
  GdkPixbuf* icon = load_app_icon(project, "icons/sds-remote.png");
  if (icon != nullptr) {
    gtk_window_set_icon(window, icon);
    gtk_window_set_default_icon(icon);
  }

  // A GTK header bar does not render the window icon on its own, so add a
  // small version of the icon explicitly to the top bar. Prefer the dedicated
  // small asset and scale it down so it does not dominate the header bar.
  if (header_bar != nullptr) {
    GdkPixbuf* small_icon =
        load_app_icon(project, "icons/sds-remote-icon_128_128.png");
    if (small_icon == nullptr) {
      small_icon = icon;  // Fall back to the full-size icon.
      icon = nullptr;     // Ownership was transferred to small_icon.
    }
    if (small_icon != nullptr) {
      g_autoptr(GdkPixbuf) scaled = scale_icon(small_icon, kHeaderBarIconSize);
      GtkWidget* icon_image =
          gtk_image_new_from_pixbuf(scaled != nullptr ? scaled : small_icon);
      gtk_widget_show(icon_image);
      gtk_header_bar_pack_start(header_bar, icon_image);
      g_object_unref(small_icon);
    }
  }

  if (icon != nullptr) {
    g_object_unref(icon);
  }
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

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
  GtkHeaderBar* header_bar = nullptr;
  if (use_header_bar) {
    header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "sdsremote");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "sdsremote");
  }

  gtk_window_set_default_size(window, 1400, 900);
  
  // Set minimum window size
  GdkGeometry hints = {0};
  hints.min_width = 1400;
  hints.min_height = 900;
  gtk_window_set_geometry_hints(window, NULL, &hints, GDK_HINT_MIN_SIZE);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  // Show the sdsremote icon in the window title bar and task bar.
  apply_window_icon(project, window, header_bar);

  g_main_window = window;

  FlView* view = fl_view_new(project);
  register_clipboard_channel(view);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  // Register plugins for every child engine created by desktop_multi_window
  // (the signal generator window needs window_manager in its own engine).
  // Make the new auxiliary window a transient child of the main window and ask
  // the window manager to center it on its parent. This is required on Wayland,
  // where a client cannot move a top-level window by absolute screen position.
  desktop_multi_window_plugin_set_window_created_callback(
      [](FlPluginRegistry* registry) {
        fl_register_plugins(registry);

        if (g_main_window == nullptr) {
          return;
        }
        g_autoptr(FlPluginRegistrar) registrar =
            fl_plugin_registry_get_registrar_for_plugin(
                registry, "DesktopMultiWindowPlugin");
        FlView* view = fl_plugin_registrar_get_view(registrar);
        if (view == nullptr) {
          return;
        }
        GtkWidget* toplevel = gtk_widget_get_toplevel(GTK_WIDGET(view));
        if (!GTK_IS_WINDOW(toplevel)) {
          return;
        }
        GtkWindow* child = GTK_WINDOW(toplevel);
        if (child == g_main_window) {
          return;
        }
        center_auxiliary_window(GTK_WIDGET(child), g_main_window);
        g_signal_connect(child, "show", G_CALLBACK(center_auxiliary_window),
                         g_main_window);
      });

  // Quit the application explicitly when the main window is destroyed. The
  // signal generator window is only hidden on close, so it would otherwise
  // keep the GtkApplication alive after the main window is gone.
  g_signal_connect(window, "destroy",
                   G_CALLBACK(+[](GtkWidget*, gpointer user_data) {
                     g_application_quit(G_APPLICATION(user_data));
                   }),
                   application);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
