#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

void StopRunningHeadlessTrayIfPresent() {
  HWND tray_hwnd = ::FindWindowW(L"LumenHubTrayWindow", nullptr);
  if (!tray_hwnd) return;
  DWORD tray_pid = 0;
  ::GetWindowThreadProcessId(tray_hwnd, &tray_pid);
  HANDLE proc = tray_pid ? ::OpenProcess(SYNCHRONIZE, FALSE, tray_pid) : nullptr;
  DWORD_PTR res = 0;
  ::SendMessageTimeoutW(tray_hwnd, WM_APP + 42, 0, 0, SMTO_ABORTIFHUNG, 4000,
                        &res);
  if (proc) {
    ::WaitForSingleObject(proc, 3000);
    ::CloseHandle(proc);
  }
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  StopRunningHeadlessTrayIfPresent();

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Lumen", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
