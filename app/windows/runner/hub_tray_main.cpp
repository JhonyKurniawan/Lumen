#include <windows.h>
#include <shellapi.h>

#include <cstring>
#include <string>

#include "resource.h"

namespace {

constexpr wchar_t kTrayWindowClass[] = L"LumenHubTrayWindow";
constexpr UINT kWmTrayIcon = WM_APP + 10;
constexpr UINT kWmTakeover = WM_APP + 42;
constexpr UINT_PTR kMenuOpen = 1001;
constexpr UINT_PTR kMenuExit = 1002;
constexpr UINT kTrayIconId = 1;

using StartHubFn = int(__cdecl*)(const char*);
using StopHubFn = void(__cdecl*)();

struct TrayState {
  HWND hwnd = nullptr;
  NOTIFYICONDATAW nid{};
  bool icon_added = false;
  bool stopping = false;
  HMODULE core_dll = nullptr;
  StopHubFn stop_hub = nullptr;
  std::wstring ui_exe_path;
};

TrayState* g_state = nullptr;

std::string WideToUtf8(const std::wstring& w) {
  if (w.empty()) return "";
  int needed = ::WideCharToMultiByte(CP_UTF8, 0, w.data(),
                                     static_cast<int>(w.size()), nullptr, 0,
                                     nullptr, nullptr);
  if (needed <= 0) return "";
  std::string out(static_cast<size_t>(needed), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, w.data(), static_cast<int>(w.size()),
                        out.data(), needed, nullptr, nullptr);
  return out;
}

std::wstring ResolveExeDir() {
  wchar_t buf[MAX_PATH] = {};
  DWORD len = ::GetModuleFileNameW(nullptr, buf, MAX_PATH);
  if (len == 0 || len >= MAX_PATH) return L".";
  std::wstring full(buf, len);
  size_t slash = full.find_last_of(L"\\/");
  return slash == std::wstring::npos ? L"." : full.substr(0, slash);
}

std::wstring ResolveDefaultAppDir() {
  wchar_t buf[MAX_PATH] = {};
  DWORD len = ::GetEnvironmentVariableW(L"LUMEN_APP_DIR", buf, MAX_PATH);
  if (len > 0 && len < MAX_PATH) return std::wstring(buf, len);
  len = ::GetEnvironmentVariableW(L"LOCALAPPDATA", buf, MAX_PATH);
  if (len > 0 && len < MAX_PATH) return std::wstring(buf, len) + L"\\Lumen";
  return ResolveExeDir();
}

void RemoveTrayIcon(TrayState& st) {
  if (st.icon_added) {
    ::Shell_NotifyIconW(NIM_DELETE, &st.nid);
    st.icon_added = false;
  }
}

void StopCore(TrayState& st) {
  if (st.stopping) return;
  st.stopping = true;
  RemoveTrayIcon(st);
  if (st.stop_hub) {
    st.stop_hub();
  }
}

void LaunchUiAndExit(TrayState& st) {
  StopCore(st);
  if (!st.ui_exe_path.empty()) {
    std::wstring cmd = L"\"" + st.ui_exe_path + L"\"";
    std::wstring work_dir = ResolveExeDir();
    STARTUPINFOW si{};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    if (::CreateProcessW(st.ui_exe_path.c_str(), cmd.data(), nullptr, nullptr,
                         FALSE, 0, nullptr, work_dir.c_str(), &si, &pi)) {
      ::CloseHandle(pi.hThread);
      ::CloseHandle(pi.hProcess);
    }
  }
  ::PostQuitMessage(0);
}

void ShowContextMenu(TrayState& st) {
  HMENU menu = ::CreatePopupMenu();
  if (!menu) return;
  ::AppendMenuW(menu, MF_STRING, kMenuOpen, L"Buka Lumen");
  ::AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  ::AppendMenuW(menu, MF_STRING, kMenuExit, L"Keluar");

  POINT pt{};
  ::GetCursorPos(&pt);
  ::SetForegroundWindow(st.hwnd);
  UINT cmd = static_cast<UINT>(
      ::TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON,
                       pt.x, pt.y, 0, st.hwnd, nullptr));
  ::PostMessageW(st.hwnd, WM_NULL, 0, 0);
  ::DestroyMenu(menu);

  if (cmd == kMenuOpen) {
    LaunchUiAndExit(st);
  } else if (cmd == kMenuExit) {
    StopCore(st);
    ::PostQuitMessage(0);
  }
}

LRESULT CALLBACK TrayWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  if (!g_state) return ::DefWindowProcW(hwnd, msg, wp, lp);
  switch (msg) {
    case kWmTrayIcon:
      if (LOWORD(lp) == WM_LBUTTONUP || LOWORD(lp) == WM_LBUTTONDBLCLK) {
        LaunchUiAndExit(*g_state);
        return 0;
      }
      if (LOWORD(lp) == WM_RBUTTONUP || LOWORD(lp) == WM_CONTEXTMENU) {
        ShowContextMenu(*g_state);
        return 0;
      }
      break;
    case kWmTakeover:
      // Main UI (lumen_app.exe) is starting; synchronously release port 41777
      // and exit without relaunching UI.
      StopCore(*g_state);
      ::PostQuitMessage(0);
      return 1;
    case WM_CLOSE:
      StopCore(*g_state);
      ::PostQuitMessage(0);
      return 0;
    case WM_DESTROY:
      RemoveTrayIcon(*g_state);
      return 0;
  }
  return ::DefWindowProcW(hwnd, msg, wp, lp);
}

void ParseArgs(std::wstring& app_dir, std::wstring& ui_exe) {
  int argc = 0;
  LPWSTR* argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (!argv) return;
  for (int i = 1; i + 1 < argc; ++i) {
    if (std::wcscmp(argv[i], L"--app-dir") == 0) {
      app_dir = argv[i + 1];
      ++i;
    } else if (std::wcscmp(argv[i], L"--ui-exe") == 0) {
      ui_exe = argv[i + 1];
      ++i;
    }
  }
  ::LocalFree(argv);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE, _In_ LPWSTR,
                      _In_ int) {
  // Single-instance guard: if a headless tray server is already running, exit.
  if (::FindWindowW(kTrayWindowClass, nullptr) != nullptr) {
    return EXIT_SUCCESS;
  }

  std::wstring exe_dir = ResolveExeDir();
  std::wstring app_dir = ResolveDefaultAppDir();
  std::wstring ui_exe = exe_dir + L"\\lumen_app.exe";
  ParseArgs(app_dir, ui_exe);

  std::wstring dll_path = exe_dir + L"\\lumen_core.dll";
  HMODULE core_dll = ::LoadLibraryW(dll_path.c_str());
  if (!core_dll) {
    core_dll = ::LoadLibraryW(L"lumen_core.dll");
  }
  if (!core_dll) {
    return EXIT_FAILURE;
  }

  auto start_hub = reinterpret_cast<StartHubFn>(
      ::GetProcAddress(core_dll, "lumen_start_headless_hub"));
  auto stop_hub = reinterpret_cast<StopHubFn>(
      ::GetProcAddress(core_dll, "lumen_stop_headless_hub"));
  if (!start_hub || !stop_hub) {
    ::FreeLibrary(core_dll);
    return EXIT_FAILURE;
  }

  std::string app_dir_utf8 = WideToUtf8(app_dir);
  if (start_hub(app_dir_utf8.c_str()) == 0) {
    ::FreeLibrary(core_dll);
    return EXIT_FAILURE;
  }

  WNDCLASSW wc{};
  wc.lpfnWndProc = TrayWndProc;
  wc.hInstance = instance;
  wc.lpszClassName = kTrayWindowClass;
  ::RegisterClassW(&wc);

  TrayState state{};
  state.core_dll = core_dll;
  state.stop_hub = stop_hub;
  state.ui_exe_path = ui_exe;
  g_state = &state;

  state.hwnd = ::CreateWindowExW(0, kTrayWindowClass, L"Lumen PC Hub", 0, 0, 0,
                                 0, 0, nullptr, nullptr, instance, nullptr);
  if (!state.hwnd) {
    stop_hub();
    ::FreeLibrary(core_dll);
    return EXIT_FAILURE;
  }

  state.nid.cbSize = sizeof(NOTIFYICONDATAW);
  state.nid.hWnd = state.hwnd;
  state.nid.uID = kTrayIconId;
  state.nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  state.nid.uCallbackMessage = kWmTrayIcon;
  state.nid.hIcon = ::LoadIconW(instance, MAKEINTRESOURCEW(IDI_APP_ICON));
  if (!state.nid.hIcon) {
    state.nid.hIcon = ::LoadIconW(nullptr, IDI_APPLICATION);
  }
  ::lstrcpynW(state.nid.szTip, L"Lumen \u00B7 PC Hub", ARRAYSIZE(state.nid.szTip));
  state.icon_added = ::Shell_NotifyIconW(NIM_ADD, &state.nid) != FALSE;

  // Trim initial startup working set pages immediately so background RAM stays minimal.
  ::SetProcessWorkingSetSize(::GetCurrentProcess(), static_cast<SIZE_T>(-1),
                             static_cast<SIZE_T>(-1));

  MSG msg{};
  while (::GetMessageW(&msg, nullptr, 0, 0) > 0) {
    ::TranslateMessage(&msg);
    ::DispatchMessageW(&msg);
  }

  StopCore(state);
  if (state.hwnd && ::IsWindow(state.hwnd)) {
    ::DestroyWindow(state.hwnd);
  }
  g_state = nullptr;
  ::FreeLibrary(core_dll);
  return EXIT_SUCCESS;
}
