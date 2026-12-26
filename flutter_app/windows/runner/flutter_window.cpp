#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {
constexpr UINT kTrayIconId = 1;
constexpr UINT kTrayCallbackMsg = WM_APP + 1;
constexpr UINT kMenuOpen = 1001;
constexpr UINT kMenuAnc = 1002;
constexpr UINT kMenuNormal = 1003;
constexpr UINT kMenuTransparency = 1004;
constexpr UINT kMenuQuit = 1005;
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

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "openscq30/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = GetHandle();
        if (!hwnd) {
          result->Success();
          return;
        }
        const auto& method = call.method_name();
        if (method == "startDrag") {
          result->Success();
          ReleaseCapture();
          SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        } else if (method == "minimize") {
          ShowWindow(hwnd, SW_MINIMIZE);
          result->Success();
        } else if (method == "toggleMaximize") {
          ShowWindow(hwnd, IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
          result->Success();
        } else if (method == "close") {
          PostMessage(hwnd, WM_CLOSE, 0, 0);
          result->Success();
        } else if (method == "isMaximized") {
          result->Success(flutter::EncodableValue(IsZoomed(hwnd) != FALSE));
        } else {
          result->NotImplemented();
        }
      });

  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  taskbar_created_msg_ = RegisterWindowMessageW(L"TaskbarCreated");
  show_instance_msg_ = RegisterWindowMessageW(L"com.cynomain.opensc.ShowWindow");
  SaveRegularBounds();
  AddTrayIcon();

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
  RemoveTrayIcon();
  window_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::AddTrayIcon() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  tray_icon_ = {};
  tray_icon_.cbSize = sizeof(NOTIFYICONDATAW);
  tray_icon_.hWnd = hwnd;
  tray_icon_.uID = kTrayIconId;
  tray_icon_.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  tray_icon_.uCallbackMessage = kTrayCallbackMsg;
  tray_icon_.hIcon =
      LoadIcon(GetModuleHandle(nullptr), MAKEINTRESOURCE(IDI_APP_ICON));
  wcscpy_s(tray_icon_.szTip, L"OpenSC");
  tray_added_ = Shell_NotifyIconW(NIM_ADD, &tray_icon_) != FALSE;
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_added_) return;
  Shell_NotifyIconW(NIM_DELETE, &tray_icon_);
  tray_added_ = false;
}

void FlutterWindow::SaveRegularBounds() {
  HWND hwnd = GetHandle();
  if (!hwnd || in_tray_mode_ || IsIconic(hwnd)) return;
  regular_was_maximized_ = IsZoomed(hwnd) != FALSE;
  if (!regular_was_maximized_) {
    RECT wr{};
    if (GetWindowRect(hwnd, &wr)) {
      regular_bounds_ = wr;
      has_regular_bounds_ = true;
    }
  }
}

void FlutterWindow::ShowTrayFlyout() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  SaveRegularBounds();
  in_tray_mode_ = true;
  if (IsZoomed(hwnd) || IsIconic(hwnd)) {
    ShowWindow(hwnd, SW_RESTORE);
  }

  POINT cursor{};
  GetCursorPos(&cursor);
  HMONITOR monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{sizeof(MONITORINFO)};
  RECT work{};
  if (GetMonitorInfoW(monitor, &mi)) {
    work = mi.rcWork;
  } else {
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  }

  const UINT dpi = FlutterDesktopGetDpiForMonitor(monitor);
  const double scale = dpi / 96.0;
  const int margin = static_cast<int>(12 * scale);
  const int max_w = std::max<int>(360, work.right - work.left - margin * 2);
  const int max_h = std::max<int>(480, work.bottom - work.top - margin * 2);
  const int w = std::min<int>(static_cast<int>(420 * scale), max_w);
  const int h = std::min<int>(static_cast<int>(680 * scale), max_h);
  const int x = work.right - w - margin;
  const int y = work.bottom - h - margin;

  SetWindowPos(hwnd, HWND_TOP, x, y, w, h, SWP_SHOWWINDOW);
  SetForegroundWindow(hwnd);
}

void FlutterWindow::ShowRegularWindow() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  const bool was_tray = in_tray_mode_;
  in_tray_mode_ = false;
  if (was_tray && has_regular_bounds_) {
    const int w = regular_bounds_.right - regular_bounds_.left;
    const int h = regular_bounds_.bottom - regular_bounds_.top;
    SetWindowPos(hwnd, HWND_TOP, regular_bounds_.left, regular_bounds_.top, w,
                 h, SWP_SHOWWINDOW);
  }
  ShowWindow(hwnd, regular_was_maximized_ ? SW_MAXIMIZE : SW_RESTORE);
  SetForegroundWindow(hwnd);
}

void FlutterWindow::ShowTrayMenu() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  AppendMenuW(menu, MF_STRING, kMenuOpen, L"Open OpenSC");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuAnc, L"ANC");
  AppendMenuW(menu, MF_STRING, kMenuNormal, L"Normal");
  AppendMenuW(menu, MF_STRING, kMenuTransparency, L"Transparency");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuQuit, L"Quit");

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd);
  const UINT cmd = TrackPopupMenu(
      menu, TPM_RIGHTBUTTON | TPM_NONOTIFY | TPM_RETURNCMD, pt.x, pt.y, 0, hwnd,
      nullptr);
  PostMessage(hwnd, WM_NULL, 0, 0);
  DestroyMenu(menu);

  switch (cmd) {
    case kMenuOpen:
      ShowRegularWindow();
      break;
    case kMenuAnc:
      if (window_channel_) {
        window_channel_->InvokeMethod(
            "setAmbientMode",
            std::make_unique<flutter::EncodableValue>("anc"));
      }
      break;
    case kMenuNormal:
      if (window_channel_) {
        window_channel_->InvokeMethod(
            "setAmbientMode",
            std::make_unique<flutter::EncodableValue>("normal"));
      }
      break;
    case kMenuTransparency:
      if (window_channel_) {
        window_channel_->InvokeMethod(
            "setAmbientMode",
            std::make_unique<flutter::EncodableValue>("transparency"));
      }
      break;
    case kMenuQuit:
      force_quit_ = true;
      PostMessage(hwnd, WM_CLOSE, 0, 0);
      break;
  }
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

  if (taskbar_created_msg_ != 0 && message == taskbar_created_msg_) {
    AddTrayIcon();
    return 0;
  }
  if (show_instance_msg_ != 0 && message == show_instance_msg_) {
    ShowRegularWindow();
    return 0;
  }

  switch (message) {
    case kTrayCallbackMsg:
      if (lparam == WM_LBUTTONUP) {
        if (IsWindowVisible(hwnd) && !IsIconic(hwnd)) {
          SaveRegularBounds();
          ShowWindow(hwnd, SW_HIDE);
        } else {
          ShowTrayFlyout();
        }
        return 0;
      } else if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        ShowTrayMenu();
        return 0;
      }
      break;
    case WM_CLOSE:
      // Hide to system tray on window close; Quit from tray menu exits cleanly.
      if (!force_quit_ && tray_added_) {
        SaveRegularBounds();
        ShowWindow(hwnd, SW_HIDE);
        return 0;
      }
      break;
    case WM_EXITSIZEMOVE:
      SaveRegularBounds();
      break;
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
    case WM_SIZE:
      if (wparam == SIZE_MAXIMIZED) {
        in_tray_mode_ = false;
        regular_was_maximized_ = true;
      } else if (wparam == SIZE_RESTORED && !in_tray_mode_) {
        regular_was_maximized_ = false;
      }
      if (window_channel_ &&
          (wparam == SIZE_MAXIMIZED || wparam == SIZE_RESTORED)) {
        const bool maximized = IsZoomed(hwnd) != FALSE;
        if (maximized != last_maximized_) {
          last_maximized_ = maximized;
          window_channel_->InvokeMethod(
              "maximizedChanged",
              std::make_unique<flutter::EncodableValue>(maximized));
        }
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
