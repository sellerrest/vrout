#include "flutter_window.h"

#include <optional>
#include <set>
#include <shellapi.h>
#include <wininet.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "utils.h"

namespace {
using flutter::EncodableValue;

constexpr UINT kTrayMessage = WM_APP + 12;
constexpr wchar_t kRunKey[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunName[] = L"vrout";

std::wstring AutostartCommand(bool legacy = false) {
  wchar_t path[32768]{};
  const DWORD size = GetModuleFileNameW(nullptr, path, ARRAYSIZE(path));
  if (!size || size >= ARRAYSIZE(path)) return {};
  return L"\"" + std::wstring(path, size) +
         (legacy ? L"\" --start-in-tray" : L"\"");
}

bool IsAutostartEnabled(const std::wstring& command) {
  if (command.empty()) return false;
  wchar_t value[32768]{};
  DWORD bytes = sizeof(value);
  return RegGetValueW(HKEY_CURRENT_USER, kRunKey, kRunName, RRF_RT_REG_SZ,
                      nullptr, value, &bytes) == ERROR_SUCCESS &&
         _wcsicmp(value, command.c_str()) == 0;
}

NOTIFYICONDATAW TrayData(HWND window) {
  NOTIFYICONDATAW data{};
  data.cbSize = sizeof(data);
  data.hWnd = window;
  data.uID = 1;
  return data;
}

int CALLBACK CollectFont(const LOGFONTW* font, const TEXTMETRICW*, DWORD,
                         LPARAM data) {
  auto* families = reinterpret_cast<std::set<std::wstring>*>(data);
  if (font->lfFaceName[0] && font->lfFaceName[0] != L'@') {
    families->emplace(font->lfFaceName);
  }
  return 1;
}

void RegisterWindowChrome(flutter::BinaryMessenger* messenger, HWND window) {
  flutter::MethodChannel<EncodableValue> channel(
      messenger, "vrout/window", &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([window](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "isMaximized") {
      result->Success(EncodableValue(IsZoomed(window) != FALSE));
      return;
    }
    if (method == "systemFonts") {
      std::set<std::wstring> families;
      if (HDC dc = GetDC(window)) {
        LOGFONTW filter{};
        filter.lfCharSet = DEFAULT_CHARSET;
        EnumFontFamiliesExW(dc, &filter, CollectFont,
                            reinterpret_cast<LPARAM>(&families), 0);
        ReleaseDC(window, dc);
      }
      flutter::EncodableList fonts;
      for (const auto& font : families) {
        fonts.emplace_back(Utf8FromUtf16(font.c_str()));
      }
      result->Success(EncodableValue(std::move(fonts)));
      return;
    }
    if (method == "minimize") {
      ShowWindow(window, SW_MINIMIZE);
    } else if (method == "maximize") {
      PostMessage(window, WM_SYSCOMMAND, IsZoomed(window) ? SC_RESTORE : SC_MAXIMIZE, 0);
    } else if (method == "close") {
      PostMessage(window, WM_CLOSE, 0, 0);
    } else if (method == "move" || method == "resizeTop") {
      POINT cursor{};
      GetCursorPos(&cursor);
      ReleaseCapture();
      PostMessage(window, WM_NCLBUTTONDOWN,
                  method == "move" ? HTCAPTION : HTTOP,
                  MAKELPARAM(cursor.x, cursor.y));
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  });
}

constexpr DWORD kProxyOptions[] = {
    INTERNET_PER_CONN_FLAGS, INTERNET_PER_CONN_PROXY_SERVER,
    INTERNET_PER_CONN_PROXY_BYPASS, INTERNET_PER_CONN_AUTOCONFIG_URL};

bool IsElevated() {
  HANDLE token = nullptr;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) return false;
  TOKEN_ELEVATION elevation{};
  DWORD size = sizeof(elevation);
  const bool ok = GetTokenInformation(token, TokenElevation, &elevation,
                                      sizeof(elevation), &size);
  CloseHandle(token);
  return ok && elevation.TokenIsElevated;
}

std::wstring ToWide(const std::string& text) {
  if (text.empty()) return {};
  const int size = MultiByteToWideChar(CP_UTF8, 0, text.data(),
                                       static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(size, L'\0');
  if (size) MultiByteToWideChar(CP_UTF8, 0, text.data(),
      static_cast<int>(text.size()), wide.data(), size);
  return wide;
}

std::string ReadMachineString(const wchar_t* key, const wchar_t* name) {
  constexpr DWORD flags = RRF_RT_REG_SZ;
  DWORD size = 0;
  if (RegGetValueW(HKEY_LOCAL_MACHINE, key, name, flags, nullptr, nullptr,
                   &size) != ERROR_SUCCESS || size == 0) {
    return {};
  }
  std::wstring value((size + sizeof(wchar_t) - 1) / sizeof(wchar_t), L'\0');
  if (RegGetValueW(HKEY_LOCAL_MACHINE, key, name, flags, nullptr, value.data(),
                   &size) != ERROR_SUCCESS) {
    return {};
  }
  return Utf8FromUtf16(value.c_str());
}

void RegisterWindowsControls(flutter::BinaryMessenger* messenger, HWND window) {
  flutter::MethodChannel<EncodableValue> channel(
      messenger, "vrout/windows", &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([window](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "isElevated") {
      result->Success(EncodableValue(IsElevated()));
    } else if (method == "subscriptionDevice") {
      constexpr auto bios = L"HARDWARE\\DESCRIPTION\\System\\BIOS";
      result->Success(EncodableValue(flutter::EncodableList{
          EncodableValue(ReadMachineString(L"SOFTWARE\\Microsoft\\Cryptography", L"MachineGuid")),
          EncodableValue(ReadMachineString(bios, L"SystemManufacturer")),
          EncodableValue(ReadMachineString(bios, L"SystemProductName")),
      }));
    } else if (method == "processExists") {
      const auto* pid = call.arguments()
          ? std::get_if<int32_t>(call.arguments()) : nullptr;
      HANDLE process = pid && *pid > 0 ? OpenProcess(SYNCHRONIZE, FALSE, *pid) : nullptr;
      const bool running = process
          ? WaitForSingleObject(process, 0) == WAIT_TIMEOUT
          : pid && GetLastError() == ERROR_ACCESS_DENIED;
      if (process) CloseHandle(process);
      result->Success(EncodableValue(running));
    } else if (method == "openUrl") {
      const auto* url = call.arguments()
          ? std::get_if<std::string>(call.arguments()) : nullptr;
      if (!url || url->rfind("https://", 0) != 0) {
        result->Error("url", "Expected an HTTPS URL");
        return;
      }
      const std::wstring wide(url->begin(), url->end());
      const auto launched = ShellExecuteW(window, L"open", wide.c_str(),
                                          nullptr, nullptr, SW_SHOWNORMAL);
      if (reinterpret_cast<INT_PTR>(launched) > 32) result->Success();
      else result->Error("url", "Cannot open the URL");
    } else if (method == "launchElevated" || method == "elevateOnStartup") {
      std::wstring path(32768, L'\0');
      const DWORD length = GetModuleFileNameW(nullptr, path.data(),
                                              static_cast<DWORD>(path.size()));
      if (!length || length >= path.size()) {
        result->Error("executable", "Cannot locate vrout.exe");
        return;
      }
      path.resize(length);
      const auto folder = path.substr(0, path.find_last_of(L"\\/"));
      SHELLEXECUTEINFOW request{};
      request.cbSize = sizeof(request);
      request.fMask = SEE_MASK_FLAG_NO_UI;
      request.hwnd = window;
      request.lpVerb = L"runas";
      request.lpFile = path.c_str();
      const auto* reconnect = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
      request.lpParameters = method == "launchElevated" ? L"--connect-tun" :
          reconnect && *reconnect ? L"--elevation-attempted --connect-after-update" :
                                    L"--elevation-attempted";
      request.lpDirectory = folder.c_str();
      request.nShow = SW_SHOWMAXIMIZED;
      if (ShellExecuteExW(&request)) {
        result->Success(EncodableValue(true));
      } else if (GetLastError() == ERROR_CANCELLED) {
        result->Success(EncodableValue(false));
      } else {
        result->Error("elevate", "Cannot launch elevated vrout");
      }
    } else if (method == "getProxy" || method == "setProxy") {
      INTERNET_PER_CONN_OPTIONW options[4]{};
      for (size_t i = 0; i < 4; ++i) options[i].dwOption = kProxyOptions[i];
      INTERNET_PER_CONN_OPTION_LISTW list{};
      list.dwSize = sizeof(list);
      list.dwOptionCount = 4;
      list.pOptions = options;
      DWORD size = sizeof(list);
      if (method == "getProxy") {
        const bool ok = InternetQueryOptionW(
            nullptr, INTERNET_OPTION_PER_CONNECTION_OPTION, &list, &size);
        flutter::EncodableList values;
        values.emplace_back(static_cast<int32_t>(options[0].Value.dwValue));
        for (size_t i = 1; i < 4; ++i) {
          auto* text = options[i].Value.pszValue;
          values.emplace_back(text ? Utf8FromUtf16(text) : std::string());
          if (text) GlobalFree(text);
        }
        if (ok) result->Success(EncodableValue(values));
        else result->Error("proxy-read", "Cannot read Windows proxy settings");
        return;
      }
      const auto* values = call.arguments()
          ? std::get_if<flutter::EncodableList>(call.arguments()) : nullptr;
      if (!values || values->size() != 4 ||
          !std::holds_alternative<int32_t>((*values)[0])) {
        result->Error("proxy-argument");
        return;
      }
      options[0].Value.dwValue = std::get<int32_t>((*values)[0]);
      std::wstring strings[3];
      for (size_t i = 1; i < 4; ++i) {
        const auto* text = std::get_if<std::string>(&(*values)[i]);
        if (!text) {
          result->Error("proxy-argument");
          return;
        }
        strings[i - 1] = ToWide(*text);
        options[i].Value.pszValue = strings[i - 1].data();
      }
      if (!InternetSetOptionW(nullptr, INTERNET_OPTION_PER_CONNECTION_OPTION,
                              &list, sizeof(list))) {
        result->Error("proxy-write", "Cannot update Windows proxy settings");
        return;
      }
      InternetSetOptionW(nullptr, INTERNET_OPTION_SETTINGS_CHANGED, nullptr, 0);
      InternetSetOptionW(nullptr, INTERNET_OPTION_REFRESH, nullptr, 0);
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}
}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool start_hidden)
    : project_(project), start_hidden_(start_hidden) {}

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
  RegisterWindowsControls(flutter_controller_->engine()->messenger(), GetHandle());
  RegisterWindowChrome(flutter_controller_->engine()->messenger(), GetHandle());
  taskbar_created_ = RegisterWindowMessageW(L"TaskbarCreated");
  flutter::MethodChannel<EncodableValue> tray(
      flutter_controller_->engine()->messenger(), "vrout/tray",
      &flutter::StandardMethodCodec::GetInstance());
  tray.SetMethodCallHandler([this](const auto& call, auto result) {
    const auto& method = call.method_name();
    const auto* enabled = call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
    if (method == "getAutostart") {
      result->Success(EncodableValue(IsAutostartEnabled(AutostartCommand()) ||
                                    IsAutostartEnabled(AutostartCommand(true))));
    } else if (method == "setAutostart" && enabled) {
      const auto command = AutostartCommand();
      LSTATUS status = ERROR_SUCCESS;
      if (command.empty()) {
        status = ERROR_INVALID_PARAMETER;
      } else if (*enabled) {
        status = RegSetKeyValueW(HKEY_CURRENT_USER, kRunKey, kRunName, REG_SZ,
            command.c_str(), static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t)));
      } else if (IsAutostartEnabled(command) ||
                 IsAutostartEnabled(AutostartCommand(true))) {
        status = RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, kRunName);
      }
      if (status == ERROR_SUCCESS) result->Success();
      else result->Error("autostart", "Unable to update Windows autostart");
    } else if (method == "setStartInTray" && enabled) {
      start_hidden_ = *enabled;
      result->Success();
    } else if (method == "setMinimizeToTray" && enabled) {
      close_to_tray_ = *enabled;
      if (close_to_tray_) ShowTrayIcon(GetHandle());
      else if (tray_added_ && IsWindowVisible(GetHandle())) {
        auto data = TrayData(GetHandle());
        Shell_NotifyIconW(NIM_DELETE, &data);
        tray_added_ = false;
      }
      result->Success();
    } else if (method == "syncTrayStatus" && enabled) {
      connected_ = *enabled;
      if (tray_added_) ShowTrayIcon(GetHandle());
      result->Success();
    } else if (method == "cancelExit") {
      quitting_ = false;
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (start_hidden_ && ShowTrayIcon(GetHandle())) {
      ShowWindow(GetHandle(), SW_HIDE);
    } else {
      this->Show();
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (tray_added_) {
    auto data = TrayData(GetHandle());
    Shell_NotifyIconW(NIM_DELETE, &data);
    tray_added_ = false;
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

bool FlutterWindow::ShowTrayIcon(HWND window) {
  auto data = TrayData(window);
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  data.uCallbackMessage = kTrayMessage;
  data.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  lstrcpynW(data.szTip, connected_ ? L"vrout — VPN подключён" : L"vrout — отключён",
            ARRAYSIZE(data.szTip));
  tray_added_ = Shell_NotifyIconW(tray_added_ ? NIM_MODIFY : NIM_ADD, &data) != FALSE;
  return tray_added_;
}

void FlutterWindow::RestoreWindow(HWND window) {
  const bool minimized = IsIconic(window) != FALSE;
  ShowWindow(window, minimized ? SW_RESTORE : SW_SHOW);
  if (!IsWindowVisible(window)) {
    SetWindowPos(window, nullptr, 0, 0, 0, 0,
                 SWP_SHOWWINDOW | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER);
  }
  SetForegroundWindow(window);
  if (!close_to_tray_ && tray_added_) {
    auto data = TrayData(window);
    Shell_NotifyIconW(NIM_DELETE, &data);
    tray_added_ = false;
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_CLOSE && close_to_tray_ && !quitting_ && ShowTrayIcon(hwnd)) {
    ShowWindow(hwnd, SW_HIDE);
    return 0;
  }
  if (message == WM_DESTROY && tray_added_) {
    auto data = TrayData(hwnd);
    Shell_NotifyIconW(NIM_DELETE, &data);
    tray_added_ = false;
  }
  if (taskbar_created_ && message == taskbar_created_) {
    tray_added_ = false;
    if (close_to_tray_ || !IsWindowVisible(hwnd)) {
      if (!ShowTrayIcon(hwnd)) RestoreWindow(hwnd);
    }
    return 0;
  }
  if (message == kTrayMessage) {
    if (lparam == WM_LBUTTONUP || lparam == WM_LBUTTONDBLCLK) RestoreWindow(hwnd);
    if (lparam == WM_RBUTTONUP) {
      HMENU menu = CreatePopupMenu();
      if (!menu) return 0;
      AppendMenuW(menu, MF_STRING, 1, L"Открыть vrout");
      AppendMenuW(menu, MF_STRING, 2, L"Выход");
      POINT cursor{};
      GetCursorPos(&cursor);
      SetForegroundWindow(hwnd);
      const UINT command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_RIGHTBUTTON,
                                         cursor.x, cursor.y, 0, hwnd, nullptr);
      DestroyMenu(menu);
      PostMessage(hwnd, WM_NULL, 0, 0);
      if (command == 1) RestoreWindow(hwnd);
      if (command == 2) {
        RestoreWindow(hwnd);
        quitting_ = true;
        PostMessage(hwnd, WM_CLOSE, 0, 0);
      }
    }
    return 0;
  }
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
      if (flutter_controller_) flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
