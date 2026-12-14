#include "flutter_window.h"

#include <optional>
#include <shellapi.h>
#include <wininet.h>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {
using flutter::EncodableValue;

void RegisterWindowChrome(flutter::BinaryMessenger* messenger, HWND window) {
  flutter::MethodChannel<EncodableValue> channel(
      messenger, "vrout/window", &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([window](const auto& call, auto result) {
    const auto& method = call.method_name();
    if (method == "isMaximized") {
      result->Success(EncodableValue(IsZoomed(window) != FALSE));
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
    } else if (method == "launchElevated") {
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
      request.lpParameters = L"--connect-tun";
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
  RegisterWindowsControls(flutter_controller_->engine()->messenger(), GetHandle());
  RegisterWindowChrome(flutter_controller_->engine()->messenger(), GetHandle());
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
