#include "webview2_bridge.h"

#include <flutter/standard_method_codec.h>

#include <cstring>
#include <memory>
#include <string>
#include <utility>

#include "webview2_com.h"

namespace {

constexpr UINT kToolbarHeight = 46;
constexpr UINT_PTR kIdBtnDone = 1001;
constexpr UINT_PTR kIdTimerPoll = 2001;
constexpr UINT_PTR kIdTimerShowDone = 2002;
constexpr UINT kDoneButtonDelayMs = 5000;
constexpr wchar_t kPopupClassName[] = L"LumenWebView2AuthPopup";

using RegisterFetcherFn = void(__cdecl*)(int(__cdecl*)(const char*, char**),
                                         void(__cdecl*)(char*));
using GetProxyUrlFn = size_t(__cdecl*)(char*, size_t);
using StopHeadlessHubFn = void(__cdecl*)();

struct VerificationPopup : public std::enable_shared_from_this<VerificationPopup> {
  HWND hwnd = nullptr;
  HWND label_hwnd = nullptr;
  HWND done_btn_hwnd = nullptr;
  HWND parent_hwnd = nullptr;
  HFONT ui_font = nullptr;

  std::string initial_url;
  std::string target_cookie_name;
  std::string success_url_contains;
  std::wstring profile_dir;
  std::string proxy_url;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
  std::function<void()> on_closed;

  lumen_wv2::ComPtr<ICoreWebView2Environment> env;
  lumen_wv2::ComPtr<ICoreWebView2Controller> controller;
  lumen_wv2::ComPtr<ICoreWebView2> webview;
  bool finishing = false;
  bool nav_seen = false;
  bool seen_challenge = false;
  bool done_btn_visible = false;
  bool cookies_in_flight = false;
  ULONGLONG opened_tick_ms = 0;

  void ShowDoneButton() {
    if (finishing || done_btn_visible) return;
    done_btn_visible = true;
    if (done_btn_hwnd) {
      ::ShowWindow(done_btn_hwnd, SW_SHOW);
    }
    ResizeChildren();
  }

  void ResizeChildren() {
    if (!hwnd) return;
    RECT rc{};
    ::GetClientRect(hwnd, &rc);
    int w = rc.right - rc.left;
    int h = rc.bottom - rc.top;
    int btn_w = done_btn_visible ? 148 : 0;
    int pad = 10;
    if (label_hwnd) {
      int label_w = done_btn_visible ? (w - btn_w - pad * 3) : (w - pad * 2);
      ::MoveWindow(label_hwnd, pad, 12, label_w > 80 ? label_w : 80, 24, TRUE);
    }
    if (done_btn_hwnd) {
      if (done_btn_visible) {
        ::MoveWindow(done_btn_hwnd, w - 148 - pad, 7, 148, 32, TRUE);
      }
    }
    if (controller) {
      RECT wv_rc{0, static_cast<LONG>(kToolbarHeight), rc.right,
                 h > static_cast<int>(kToolbarHeight)
                     ? rc.bottom
                     : static_cast<LONG>(kToolbarHeight)};
      controller->put_Bounds(wv_rc);
    }
  }

  void Complete(bool ok, const std::string& cookies, const std::string& ua,
                const std::string& final_url, bool has_target_cookie) {
    if (finishing) return;
    finishing = true;
    ::KillTimer(hwnd, kIdTimerPoll);
    ::KillTimer(hwnd, kIdTimerShowDone);

    if (result) {
      if (ok) {
        flutter::EncodableMap map;
        map[flutter::EncodableValue("cookies")] =
            flutter::EncodableValue(cookies);
        map[flutter::EncodableValue("userAgent")] = flutter::EncodableValue(ua);
        map[flutter::EncodableValue("domainUrl")] =
            flutter::EncodableValue(final_url);
        map[flutter::EncodableValue("hasClearance")] =
            flutter::EncodableValue(has_target_cookie);
        map[flutter::EncodableValue("verified")] = flutter::EncodableValue(true);
        result->Success(flutter::EncodableValue(map));
      } else {
        result->Success(flutter::EncodableValue());
      }
      result.reset();
    }

    if (controller) {
      controller->Close();
      controller.Reset();
    }
    webview.Reset();
    env.Reset();

    if (hwnd && ::IsWindow(hwnd)) {
      ::DestroyWindow(hwnd);
    }
  }

  void CaptureAndMaybeFinish(bool force_finish) {
    if (finishing || !webview || cookies_in_flight) return;
    auto wv2 = webview.As<ICoreWebView2_2>();
    if (!wv2) return;

    LPWSTR raw_uri = nullptr;
    webview->get_Source(&raw_uri);
    std::wstring current_uri = raw_uri ? raw_uri : L"";
    if (raw_uri) ::CoTaskMemFree(raw_uri);
    if (current_uri.empty() || current_uri == L"about:blank") {
      if (force_finish) Complete(false, "", "", initial_url, false);
      return;
    }

    LPWSTR raw_title = nullptr;
    webview->get_DocumentTitle(&raw_title);
    std::string title_utf8 =
        raw_title ? lumen_wv2::WideToUtf8(raw_title) : "";
    if (raw_title) ::CoTaskMemFree(raw_title);

    std::string uri_utf8 = lumen_wv2::WideToUtf8(current_uri);
    cookies_in_flight = true;
    std::weak_ptr<VerificationPopup> weak = shared_from_this();

    // Passively inspect DOM readiness and whether a challenge interstitial is
    // still displayed (never interacts with or bypasses challenges).
    const wchar_t* inspect_js =
        L"(function(){"
        L"var t=(document.title||'').trim();"
        L"var bt=(document.body&&document.body.innerText?document.body.innerText:'').trim();"
        L"var isChl=!!document.querySelector('#challenge-running,#challenge-stage,#cf-challenge-running,#challenge-form,.cf-browser-verification,iframe[src*=\"challenges.cloudflare.com\"],input[name=\"cf-turnstile-response\"]')"
        L"||/just a moment|checking your browser|attention required|verify you are human|one more step|ddos-guard/i.test(t)"
        L"||(bt.length<400&&/checking your browser|verify you are human|performing security verification|enable javascript and cookies/i.test(bt));"
        L"return (document.readyState==='complete'?'1':'0')+'|'+(isChl?'1':'0')+'|'+bt.length+'|'+document.querySelectorAll('a[href]').length;"
        L"})();";

    auto dom_cb =
        lumen_wv2::ComCallback<ICoreWebView2ExecuteScriptCompletedHandler,
                               HRESULT, LPCWSTR>::
            Create([weak, force_finish, current_uri, uri_utf8, title_utf8](
                       HRESULT dhr, LPCWSTR dres) -> HRESULT {
              auto self = weak.lock();
              if (!self || self->finishing) return S_OK;
              bool dom_ready = false;
              bool dom_challenge = false;
              int text_len = 0;
              int link_count = 0;
              if (SUCCEEDED(dhr) && dres) {
                std::string raw = lumen_wv2::UnquoteJsonString(
                    lumen_wv2::WideToUtf8(dres));
                int r = 0, c = 0, tl = 0, lc = 0;
                if (sscanf_s(raw.c_str(), "%d|%d|%d|%d", &r, &c, &tl, &lc) == 4) {
                  dom_ready = (r == 1);
                  dom_challenge = (c == 1);
                  text_len = tl;
                  link_count = lc;
                }
              }
              if (dom_challenge || lumen_wv2::IsChallengePageTitle(title_utf8)) {
                self->seen_challenge = true;
                if (!force_finish) {
                  self->cookies_in_flight = false;
                  return S_OK;
                }
              }
              auto wv2_inner = self->webview.As<ICoreWebView2_2>();
              lumen_wv2::ComPtr<ICoreWebView2CookieManager> mgr;
              if (!wv2_inner || FAILED(wv2_inner->get_CookieManager(mgr.Put())) ||
                  !mgr) {
                self->cookies_in_flight = false;
                if (force_finish) {
                  self->Complete(true, "", "", uri_utf8, false);
                }
                return S_OK;
              }
              auto cb = lumen_wv2::ComCallback<
                  ICoreWebView2GetCookiesCompletedHandler, HRESULT,
                  ICoreWebView2CookieList*>::
                  Create([weak, force_finish, uri_utf8, title_utf8, dom_ready,
                          dom_challenge, text_len, link_count](
                             HRESULT hr,
                             ICoreWebView2CookieList* list) -> HRESULT {
                    auto s = weak.lock();
                    if (!s) return S_OK;
                    s->cookies_in_flight = false;
                    if (s->finishing) return S_OK;
                    std::string cookie_header;
                    bool found_target = false;
                    if (SUCCEEDED(hr) && list) {
                      UINT count = 0;
                      list->get_Count(&count);
                      for (UINT i = 0; i < count; ++i) {
                        lumen_wv2::ComPtr<ICoreWebView2Cookie> c;
                        if (SUCCEEDED(list->GetValueAtIndex(i, c.Put())) && c) {
                          LPWSTR n = nullptr;
                          LPWSTR v = nullptr;
                          c->get_Name(&n);
                          c->get_Value(&v);
                          std::string name = n ? lumen_wv2::WideToUtf8(n) : "";
                          std::string val = v ? lumen_wv2::WideToUtf8(v) : "";
                          if (n) ::CoTaskMemFree(n);
                          if (v) ::CoTaskMemFree(v);
                          if (!name.empty() && !val.empty()) {
                            if (!cookie_header.empty()) cookie_header += "; ";
                            cookie_header += name + "=" + val;
                            if (!s->target_cookie_name.empty() &&
                                lumen_wv2::ToLowerAscii(name) ==
                                    lumen_wv2::ToLowerAscii(
                                        s->target_cookie_name)) {
                              found_target = true;
                            }
                          }
                        }
                      }
                    }

                    ULONGLONG elapsed = ::GetTickCount64() - s->opened_tick_ms;
                    bool url_matched =
                        !s->success_url_contains.empty() &&
                        uri_utf8.find(s->success_url_contains) !=
                            std::string::npos;
                    bool title_clear =
                        !dom_challenge &&
                        !lumen_wv2::IsChallengePageTitle(title_utf8) &&
                        !lumen_wv2::IsUrlLikeTitle(title_utf8, uri_utf8);
                    bool is_challenge_mode =
                        lumen_wv2::ToLowerAscii(s->target_cookie_name) ==
                        "cf_clearance";
                    bool real_site_rendered =
                        is_challenge_mode && dom_ready && text_len >= 100 &&
                        link_count >= 5 &&
                        (s->seen_challenge || elapsed >= 2000);
                    bool auto_ready =
                        s->nav_seen && dom_ready && title_clear &&
                        elapsed >= 1000 &&
                        ((!s->target_cookie_name.empty() && found_target &&
                          (s->seen_challenge ||
                           (text_len >= 80 && link_count >= 3))) ||
                         (url_matched && !cookie_header.empty()) ||
                         real_site_rendered);

                    if (!force_finish && !auto_ready) return S_OK;

                    auto ua_cb = lumen_wv2::ComCallback<
                        ICoreWebView2ExecuteScriptCompletedHandler, HRESULT,
                        LPCWSTR>::
                        Create([weak, cookie_header, uri_utf8, found_target](
                                   HRESULT uhr, LPCWSTR res) -> HRESULT {
                          auto inner = weak.lock();
                          if (!inner || inner->finishing) return S_OK;
                          std::string ua;
                          if (SUCCEEDED(uhr) && res) {
                            ua = lumen_wv2::UnquoteJsonString(
                                lumen_wv2::WideToUtf8(res));
                          }
                          inner->Complete(true, cookie_header, ua, uri_utf8,
                                          found_target);
                          return S_OK;
                        });
                    if (FAILED(s->webview->ExecuteScript(L"navigator.userAgent",
                                                         ua_cb.Get()))) {
                      s->Complete(true, cookie_header, "", uri_utf8,
                                  found_target);
                    }
                    return S_OK;
                  });
              if (FAILED(mgr->GetCookies(current_uri.c_str(), cb.Get()))) {
                self->cookies_in_flight = false;
                if (force_finish) {
                  self->Complete(true, "", "", uri_utf8, false);
                }
              }
              return S_OK;
            });

    if (FAILED(webview->ExecuteScript(inspect_js, dom_cb.Get()))) {
      cookies_in_flight = false;
      if (force_finish) Complete(true, "", "", uri_utf8, false);
    }
  }

  void InitWebView2() {
    lumen_wv2::EnsureDirectoryTree(profile_dir);
    auto opts = lumen_wv2::CreateEnvOptionsForProxy(proxy_url);
    std::weak_ptr<VerificationPopup> weak = shared_from_this();
    auto env_cb = lumen_wv2::ComCallback<
        ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler, HRESULT,
        ICoreWebView2Environment*>::
        Create([weak](HRESULT hr, ICoreWebView2Environment* created_env)
                   -> HRESULT {
          auto self = weak.lock();
          if (!self || self->finishing) return S_OK;
          if (FAILED(hr) || !created_env) {
            if (self->result) {
              self->result->Error(
                  "webview2_init_failed",
                  "Gagal menginisialisasi Microsoft Edge WebView2 (" +
                      lumen_wv2::FormatHResult(hr) + ").");
              self->result.reset();
            }
            self->Complete(false, "", "", self->initial_url, false);
            return S_OK;
          }
          self->env = lumen_wv2::ComPtr<ICoreWebView2Environment>(created_env);
          created_env->AddRef();

          auto ctrl_cb = lumen_wv2::ComCallback<
              ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,
              HRESULT, ICoreWebView2Controller*>::
              Create([weak](HRESULT chr,
                            ICoreWebView2Controller* created_ctrl) -> HRESULT {
                auto s = weak.lock();
                if (!s || s->finishing) return S_OK;
                if (FAILED(chr) || !created_ctrl) {
                  if (s->result) {
                    s->result->Error(
                        "webview2_controller_failed",
                        "Gagal membuka tampilan WebView2 (" +
                            lumen_wv2::FormatHResult(chr) + ").");
                    s->result.reset();
                  }
                  s->Complete(false, "", "", s->initial_url, false);
                  return S_OK;
                }
                s->controller =
                    lumen_wv2::ComPtr<ICoreWebView2Controller>(created_ctrl);
                created_ctrl->AddRef();
                s->controller->get_CoreWebView2(s->webview.Put());
                s->ResizeChildren();
                s->controller->put_IsVisible(TRUE);

                if (s->webview) {
                  EventRegistrationToken tok{};
                  auto nav_cb = lumen_wv2::ComCallback<
                      ICoreWebView2NavigationCompletedEventHandler,
                      ICoreWebView2*,
                      ICoreWebView2NavigationCompletedEventArgs*>::
                      Create([weak](ICoreWebView2*,
                                    ICoreWebView2NavigationCompletedEventArgs*)
                                 -> HRESULT {
                        auto nav_self = weak.lock();
                        if (!nav_self || nav_self->finishing) return S_OK;
                        nav_self->nav_seen = true;
                        nav_self->CaptureAndMaybeFinish(false);
                        return S_OK;
                      });
                  s->webview->add_NavigationCompleted(nav_cb.Get(), &tok);
                  std::wstring wurl = lumen_wv2::Utf8ToWide(s->initial_url);
                  s->webview->Navigate(wurl.c_str());
                  ::SetTimer(s->hwnd, kIdTimerPoll, 1000, nullptr);
                }
                return S_OK;
              });
          self->env->CreateCoreWebView2Controller(self->hwnd, ctrl_cb.Get());
          return S_OK;
        });

    HRESULT hr = ::CreateCoreWebView2EnvironmentWithOptions(
        nullptr, profile_dir.c_str(), opts.Get(), env_cb.Get());
    if (FAILED(hr)) {
      if (result) {
        result->Error(
            "webview2_unavailable",
            "Microsoft Edge WebView2 gagal dimulai (" +
                lumen_wv2::FormatHResult(hr) + ").");
        result.reset();
      }
      Complete(false, "", "", initial_url, false);
    }
  }
};

LRESULT CALLBACK PopupWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  auto* holder = reinterpret_cast<std::shared_ptr<VerificationPopup>*>(
      ::GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  VerificationPopup* popup = holder ? holder->get() : nullptr;
  switch (msg) {
    case WM_SIZE:
      if (popup) popup->ResizeChildren();
      return 0;
    case WM_COMMAND:
      if (popup && LOWORD(wp) == kIdBtnDone) {
        popup->CaptureAndMaybeFinish(true);
        return 0;
      }
      break;
    case WM_TIMER:
      if (popup && wp == kIdTimerPoll) {
        popup->CaptureAndMaybeFinish(false);
        return 0;
      }
      if (popup && wp == kIdTimerShowDone) {
        ::KillTimer(hwnd, kIdTimerShowDone);
        popup->ShowDoneButton();
        return 0;
      }
      break;
    case WM_CLOSE:
      if (popup) {
        popup->Complete(false, "", "", popup->initial_url, false);
        return 0;
      }
      break;
    case WM_NCDESTROY:
      if (holder) {
        ::SetWindowLongPtrW(hwnd, GWLP_USERDATA, 0);
        if (popup->ui_font) {
          ::DeleteObject(popup->ui_font);
          popup->ui_font = nullptr;
        }
        auto cb = std::move(popup->on_closed);
        delete holder;
        if (cb) cb();
      }
      return 0;
  }
  return ::DefWindowProcW(hwnd, msg, wp, lp);
}

void EnsurePopupClassRegistered() {
  static bool registered = false;
  if (registered) return;
  WNDCLASSW wc{};
  wc.lpfnWndProc = PopupWndProc;
  wc.hInstance = ::GetModuleHandleW(nullptr);
  wc.lpszClassName = kPopupClassName;
  wc.hbrBackground = reinterpret_cast<HBRUSH>(COLOR_WINDOW + 1);
  wc.hCursor = ::LoadCursorW(nullptr, IDC_ARROW);
  ::RegisterClassW(&wc);
  registered = true;
}

std::string ReadStringArg(const flutter::EncodableMap& args, const char* key) {
  auto it = args.find(flutter::EncodableValue(key));
  if (it != args.end() && std::holds_alternative<std::string>(it->second)) {
    return std::get<std::string>(it->second);
  }
  return "";
}

}  // namespace

DesktopWebViewBridge::DesktopWebViewBridge(HWND parent_hwnd,
                                           flutter::BinaryMessenger* messenger)
    : parent_hwnd_(parent_hwnd),
      fetcher_(std::make_unique<WebView2SessionFetcher>(parent_hwnd)) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "lumen/desktop_webview",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethodCall(call, std::move(result));
      });
  RegisterCoreFetcherHook();
}

DesktopWebViewBridge::~DesktopWebViewBridge() = default;

void DesktopWebViewBridge::RegisterCoreFetcherHook() {
  if (core_hook_registered_) return;
  HMODULE core = ::GetModuleHandleW(L"lumen_core.dll");
  if (!core) {
    core = ::LoadLibraryW(L"lumen_core.dll");
  }
  if (!core) return;
  auto reg = reinterpret_cast<RegisterFetcherFn>(
      ::GetProcAddress(core, "lumen_register_native_webview_fetcher"));
  if (reg) {
    reg(&WebView2SessionFetcher::StaticFetchCallback,
        &WebView2SessionFetcher::StaticFreeCallback);
    core_hook_registered_ = true;
  }
}

std::string DesktopWebViewBridge::QueryActiveDohProxyUrl() {
  HMODULE core = ::GetModuleHandleW(L"lumen_core.dll");
  if (!core) return "";
  auto fn = reinterpret_cast<GetProxyUrlFn>(
      ::GetProcAddress(core, "lumen_get_active_doh_proxy_url"));
  if (!fn) return "";
  char buf[256] = {};
  size_t len = fn(buf, sizeof(buf));
  return len > 0 ? std::string(buf, len) : "";
}

void DesktopWebViewBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  RegisterCoreFetcherHook();

  if (call.method_name() == "initBridge") {
    if (call.arguments() &&
        std::holds_alternative<flutter::EncodableMap>(*call.arguments())) {
      const auto& args = std::get<flutter::EncodableMap>(*call.arguments());
      std::string dir = ReadStringArg(args, "userDataDir");
      if (!dir.empty() && fetcher_) {
        fetcher_->SetProfileDir(lumen_wv2::Utf8ToWide(dir));
      }
    }
    result->Success(
        flutter::EncodableValue(lumen_wv2::IsWebView2RuntimeInstalled()));
    return;
  }

  if (call.method_name() == "openVerification") {
    if (!call.arguments() ||
        !std::holds_alternative<flutter::EncodableMap>(*call.arguments())) {
      result->Error("invalid_args", "Argumen openVerification tidak valid");
      return;
    }
    const auto& args = std::get<flutter::EncodableMap>(*call.arguments());
    std::string url = ReadStringArg(args, "url");
    std::string title = ReadStringArg(args, "title");
    std::string cookie_name = ReadStringArg(args, "cookieName");
    std::string success_contains = ReadStringArg(args, "successUrlContains");
    std::string user_data_dir = ReadStringArg(args, "userDataDir");
    if (url.empty()) {
      result->Error("invalid_url", "URL tidak boleh kosong");
      return;
    }
    OpenVerificationWindow(url, title, cookie_name, success_contains,
                           user_data_dir, std::move(result));
    return;
  }

  if (call.method_name() == "trimMemory") {
    if (fetcher_) fetcher_->SuspendForInteractiveWindow();
    ::SetProcessWorkingSetSize(::GetCurrentProcess(), static_cast<SIZE_T>(-1),
                               static_cast<SIZE_T>(-1));
    result->Success(flutter::EncodableValue(true));
    return;
  }

  if (call.method_name() == "handoffToHeadlessTray") {
    std::string app_dir;
    if (call.arguments() &&
        std::holds_alternative<flutter::EncodableMap>(*call.arguments())) {
      const auto& args = std::get<flutter::EncodableMap>(*call.arguments());
      app_dir = ReadStringArg(args, "appDir");
    }
    wchar_t exe_buf[MAX_PATH] = {};
    DWORD exe_len = ::GetModuleFileNameW(nullptr, exe_buf, MAX_PATH);
    if (exe_len == 0 || exe_len >= MAX_PATH) {
      result->Success(flutter::EncodableValue(false));
      return;
    }
    std::wstring ui_exe(exe_buf, exe_len);
    size_t slash = ui_exe.find_last_of(L"\\/");
    std::wstring dir =
        slash == std::wstring::npos ? L"." : ui_exe.substr(0, slash);
    std::wstring tray_exe = dir + L"\\lumen_hub_tray.exe";
    DWORD attrs = ::GetFileAttributesW(tray_exe.c_str());
    if (attrs == INVALID_FILE_ATTRIBUTES || (attrs & FILE_ATTRIBUTE_DIRECTORY)) {
      result->Success(flutter::EncodableValue(false));
      return;
    }

    // Release offscreen WebView2 and synchronously stop the in-process PC Hub
    // server so port 41777 is free before spawning the lightweight tray host.
    if (fetcher_) fetcher_->SuspendForInteractiveWindow();
    HMODULE core = ::GetModuleHandleW(L"lumen_core.dll");
    if (core) {
      auto stop_fn = reinterpret_cast<StopHeadlessHubFn>(
          ::GetProcAddress(core, "lumen_stop_headless_hub"));
      if (stop_fn) stop_fn();
    }

    std::wstring cmd = L"\"" + tray_exe + L"\"";
    if (!app_dir.empty()) {
      cmd += L" --app-dir \"" + lumen_wv2::Utf8ToWide(app_dir) + L"\"";
    }
    cmd += L" --ui-exe \"" + ui_exe + L"\"";

    STARTUPINFOW si{};
    si.cb = sizeof(si);
    PROCESS_INFORMATION pi{};
    BOOL launched = ::CreateProcessW(tray_exe.c_str(), cmd.data(), nullptr,
                                     nullptr, FALSE, DETACHED_PROCESS, nullptr,
                                     dir.c_str(), &si, &pi);
    if (launched) {
      ::CloseHandle(pi.hThread);
      ::CloseHandle(pi.hProcess);
      result->Success(flutter::EncodableValue(true));
    } else {
      result->Success(flutter::EncodableValue(false));
    }
    return;
  }

  result->NotImplemented();
}

void DesktopWebViewBridge::OpenVerificationWindow(
    const std::string& url, const std::string& title,
    const std::string& cookie_name, const std::string& success_url_contains,
    const std::string& user_data_dir,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  EnsurePopupClassRegistered();
  // Release any offscreen WebView2 sharing the same profile folder before opening
  // the interactive window so proxy/environment options never conflict.
  if (fetcher_) fetcher_->SuspendForInteractiveWindow();

  auto popup = std::make_shared<VerificationPopup>();
  popup->parent_hwnd = parent_hwnd_;
  popup->initial_url = url;
  popup->target_cookie_name = cookie_name;
  popup->success_url_contains = success_url_contains;
  popup->profile_dir = user_data_dir.empty()
                           ? lumen_wv2::ResolveDefaultProfileDir()
                           : lumen_wv2::Utf8ToWide(user_data_dir);
  if (fetcher_) fetcher_->SetProfileDir(popup->profile_dir);
  popup->proxy_url = QueryActiveDohProxyUrl();
  popup->result = std::move(result);

  int win_w = 980;
  int win_h = 720;
  int x = CW_USEDEFAULT;
  int y = CW_USEDEFAULT;
  RECT parent_rc{};
  if (parent_hwnd_ && ::GetWindowRect(parent_hwnd_, &parent_rc)) {
    x = parent_rc.left + ((parent_rc.right - parent_rc.left) - win_w) / 2;
    y = parent_rc.top + ((parent_rc.bottom - parent_rc.top) - win_h) / 2;
    if (x < 20) x = 20;
    if (y < 20) y = 20;
  }

  std::wstring wtitle =
      lumen_wv2::Utf8ToWide(title.empty() ? "Verifikasi · Lumen" : title);
  HWND hwnd = ::CreateWindowExW(
      0, kPopupClassName, wtitle.c_str(), WS_OVERLAPPEDWINDOW | WS_VISIBLE, x,
      y, win_w, win_h, parent_hwnd_, nullptr, ::GetModuleHandleW(nullptr),
      nullptr);
  if (!hwnd) {
    if (popup->result) {
      popup->result->Error("window_failed", "Gagal membuat jendela WebView2");
    }
    return;
  }

  popup->hwnd = hwnd;
  auto* holder = new std::shared_ptr<VerificationPopup>(popup);
  ::SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(holder));
  popup->ui_font =
      ::CreateFontW(-14, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
                    DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
                    CLEARTYPE_QUALITY, DEFAULT_PITCH, L"Segoe UI");
  popup->opened_tick_ms = ::GetTickCount64();
  popup->label_hwnd = ::CreateWindowExW(
      0, L"STATIC",
      L"Selesaikan verifikasi di bawah. Jendela akan menutup otomatis setelah "
      L"verifikasi berhasil.",
      WS_CHILD | WS_VISIBLE | SS_LEFT, 10, 12, 760, 24, hwnd, nullptr,
      ::GetModuleHandleW(nullptr), nullptr);
  // Hidden for the first 5 seconds; shown as manual fallback if auto-detect has not closed yet.
  popup->done_btn_hwnd = ::CreateWindowExW(
      0, L"BUTTON", L"Selesai & Simpan",
      WS_CHILD | BS_PUSHBUTTON, 810, 7, 148, 32, hwnd,
      reinterpret_cast<HMENU>(kIdBtnDone), ::GetModuleHandleW(nullptr),
      nullptr);
  if (popup->ui_font) {
    ::SendMessageW(popup->label_hwnd, WM_SETFONT,
                   reinterpret_cast<WPARAM>(popup->ui_font), TRUE);
    ::SendMessageW(popup->done_btn_hwnd, WM_SETFONT,
                   reinterpret_cast<WPARAM>(popup->ui_font), TRUE);
  }

  popup->ResizeChildren();
  ::SetTimer(hwnd, kIdTimerShowDone, kDoneButtonDelayMs, nullptr);
  ::ShowWindow(hwnd, SW_SHOW);
  ::SetForegroundWindow(hwnd);
  popup->InitWebView2();
}
