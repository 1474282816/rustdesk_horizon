#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Whether the engine has generated its first frame. Note that a generated
  // frame is not necessarily presented: the resize synchronization may reject
  // it (see kForceRedrawTimerId in the .cpp file).
  bool first_frame_rendered_ = false;

  // Number of force-redraw attempts made so far.
  UINT force_redraw_tries_ = 0;

  // Win32Window already moves the child window to the new size, but some Flutter
  // engine builds (3.47 locally) do not rebuild the surface when the window is
  // resized externally via SetWindowPos, leaving the UI laid out at the old
  // size. A debounced timer (see kResizeNudgeTimerId in the .cpp file) re-pushes
  // the child size once the drag settles so the metrics reach the engine again.
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
