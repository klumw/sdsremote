#include "flutter_window.h"

#include <cstring>
#include <optional>
#include <string>
#include <vector>

#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "desktop_multi_window/desktop_multi_window_plugin.h"

namespace {

// Copies raw RGBA pixels to the Windows clipboard as a CF_DIB bitmap.
// Returns an empty string on success, or an error description.
std::string CopyRgbaToClipboard(HWND hwnd, const std::vector<uint8_t>& rgba,
                                int width, int height) {
  if (width <= 0 || height <= 0 || width > 20000 || height > 20000) {
    return "Invalid image dimensions.";
  }
  const size_t pixel_count = static_cast<size_t>(width) * height;
  if (rgba.size() < pixel_count * 4) {
    return "Image data is too short.";
  }

  BITMAPINFOHEADER header = {};
  header.biSize = sizeof(BITMAPINFOHEADER);
  header.biWidth = width;
  header.biHeight = height;  // Positive: bottom-up rows for compatibility.
  header.biPlanes = 1;
  header.biBitCount = 32;
  header.biCompression = BI_RGB;
  header.biSizeImage = static_cast<DWORD>(pixel_count * 4);

  const size_t total = sizeof(BITMAPINFOHEADER) + pixel_count * 4;
  HGLOBAL memory = GlobalAlloc(GMEM_MOVEABLE, total);
  if (memory == nullptr) {
    return "Could not allocate clipboard memory.";
  }
  auto* data = static_cast<uint8_t*>(GlobalLock(memory));
  if (data == nullptr) {
    GlobalFree(memory);
    return "Could not lock clipboard memory.";
  }
  std::memcpy(data, &header, sizeof(header));
  uint8_t* pixels = data + sizeof(header);
  const size_t row_stride = static_cast<size_t>(width) * 4;
  for (int y = 0; y < height; ++y) {
    const uint8_t* source = rgba.data() + static_cast<size_t>(y) * row_stride;
    uint8_t* target =
        pixels + static_cast<size_t>(height - 1 - y) * row_stride;
    for (int x = 0; x < width; ++x) {
      target[x * 4 + 0] = source[x * 4 + 2];  // Blue
      target[x * 4 + 1] = source[x * 4 + 1];  // Green
      target[x * 4 + 2] = source[x * 4 + 0];  // Red
      target[x * 4 + 3] = 0xFF;               // Opaque
    }
  }
  GlobalUnlock(memory);

  if (!OpenClipboard(hwnd)) {
    GlobalFree(memory);
    return "Could not open the clipboard.";
  }
  EmptyClipboard();
  if (SetClipboardData(CF_DIB, memory) == nullptr) {
    CloseClipboard();
    GlobalFree(memory);
    return "Could not write the clipboard data.";
  }
  CloseClipboard();
  return {};
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  // Child engines created by desktop_multi_window need their own plugin
  // registrations (window_manager is used by the signal generator window).
  DesktopMultiWindowSetWindowCreatedCallback([](void* controller) {
    auto* flutter_view_controller =
        reinterpret_cast<flutter::FlutterViewController*>(controller);
    RegisterPlugins(flutter_view_controller->engine());
  });
  clipboard_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "sdsremote/clipboard",
          &flutter::StandardMethodCodec::GetInstance());
  clipboard_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "setImage") {
          result->NotImplemented();
          return;
        }
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        if (arguments == nullptr) {
          result->Error("invalid_arguments", "Expected a map.");
          return;
        }
        const auto width_iterator =
            arguments->find(flutter::EncodableValue("width"));
        const auto height_iterator =
            arguments->find(flutter::EncodableValue("height"));
        const auto bytes_iterator =
            arguments->find(flutter::EncodableValue("bytes"));
        if (width_iterator == arguments->end() ||
            height_iterator == arguments->end() ||
            bytes_iterator == arguments->end()) {
          result->Error("invalid_arguments", "Missing image data.");
          return;
        }
        int64_t width = 0;
        int64_t height = 0;
        auto read_int = [](const flutter::EncodableValue& value,
                           int64_t* out) -> bool {
          if (const auto* int_value = std::get_if<int32_t>(&value)) {
            *out = *int_value;
            return true;
          }
          if (const auto* long_value = std::get_if<int64_t>(&value)) {
            *out = *long_value;
            return true;
          }
          return false;
        };
        if (!read_int(width_iterator->second, &width) ||
            !read_int(height_iterator->second, &height)) {
          result->Error("invalid_arguments", "Invalid image dimensions.");
          return;
        }
        const auto* bytes =
            std::get_if<std::vector<uint8_t>>(&bytes_iterator->second);
        if (bytes == nullptr) {
          result->Error("invalid_arguments", "Invalid image data.");
          return;
        }
        const std::string error = CopyRgbaToClipboard(
            GetHandle(), *bytes, static_cast<int>(width),
            static_cast<int>(height));
        if (error.empty()) {
          result->Success();
        } else {
          result->Error("clipboard_error", error);
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  clipboard_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
