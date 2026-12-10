#ifndef RUNNER_WEBVIEW2_BRIDGE_H_
#define RUNNER_WEBVIEW2_BRIDGE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>

class WebView2SessionFetcher {
 public:
  explicit WebView2SessionFetcher(HWND parent_hwnd);
  ~WebView2SessionFetcher();

  WebView2SessionFetcher(const WebView2SessionFetcher&) = delete;
  WebView2SessionFetcher& operator=(const WebView2SessionFetcher&) = delete;

  void SetProfileDir(const std::wstring& dir);
  void SuspendForInteractiveWindow();

  static int __cdecl StaticFetchCallback(const char* req_json_utf8,
                                         char** out_resp_json);
  static void __cdecl StaticFreeCallback(char* ptr);

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

class DesktopWebViewBridge {
 public:
  DesktopWebViewBridge(HWND parent_hwnd, flutter::BinaryMessenger* messenger);
  ~DesktopWebViewBridge();

  DesktopWebViewBridge(const DesktopWebViewBridge&) = delete;
  DesktopWebViewBridge& operator=(const DesktopWebViewBridge&) = delete;

  static std::string QueryActiveDohProxyUrl();

 private:
  void RegisterCoreFetcherHook();
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void OpenVerificationWindow(
      const std::string& url, const std::string& title,
      const std::string& cookie_name, const std::string& success_url_contains,
      const std::string& user_data_dir,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  HWND parent_hwnd_ = nullptr;
  bool core_hook_registered_ = false;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unique_ptr<WebView2SessionFetcher> fetcher_;
};

#endif  // RUNNER_WEBVIEW2_BRIDGE_H_
