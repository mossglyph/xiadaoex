#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <ole2.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize OLE/COM so clipboard, plugins, and native drag-and-drop work.
  ::OleInitialize(nullptr);

  // Hold a named mutex for the whole process lifetime so the installer's
  // AppMutex check can detect a running instance. We deliberately do not
  // enforce single-instance behavior here: if the mutex already exists we
  // keep the handle and continue startup as before.
  HANDLE app_mutex =
      ::CreateMutexW(nullptr, FALSE, L"xiadaoex_nmbxd_app_mutex");

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"霞岛EX", origin, size)) {
    if (app_mutex != nullptr) {
      ::CloseHandle(app_mutex);
    }
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::OleUninitialize();
  if (app_mutex != nullptr) {
    ::CloseHandle(app_mutex);
  }
  return EXIT_SUCCESS;
}
