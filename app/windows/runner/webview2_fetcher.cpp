#include <windows.h>

#include <atomic>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>

#include "webview2_bridge.h"
#include "webview2_com.h"

namespace {

constexpr UINT kMsgFetch = WM_APP + 101;
constexpr UINT kMsgSuspend = WM_APP + 102;
constexpr DWORD kFetchTimeoutMs = 22000;
constexpr wchar_t kFetcherClassName[] = L"LumenWebView2SessionHost";

struct PendingFetch {
  std::string req_json;
  std::string target_url;
  std::string target_origin;
  bool can_direct_doc = false;
  bool direct_doc_used = false;
  std::string resp_json;
  bool ok = false;
  HANDLE done_event = nullptr;

  ~PendingFetch() {
    if (done_event) {
      ::CloseHandle(done_event);
      done_event = nullptr;
    }
  }
};

std::string ExtractJsonField(const std::string& json, const std::string& key) {
  std::string needle = "\"" + key + "\":\"";
  size_t pos = json.find(needle);
  if (pos == std::string::npos) return "";
  pos += needle.size();
  std::string out;
  for (size_t i = pos; i < json.size(); ++i) {
    if (json[i] == '\\' && i + 1 < json.size()) {
      ++i;
      switch (json[i]) {
        case '"': out.push_back('"'); break;
        case '\\': out.push_back('\\'); break;
        case '/': out.push_back('/'); break;
        case 'n': out.push_back('\n'); break;
        case 'r': out.push_back('\r'); break;
        case 't': out.push_back('\t'); break;
        default: out.push_back(json[i]); break;
      }
    } else if (json[i] == '"') {
      break;
    } else {
      out.push_back(json[i]);
    }
  }
  return out;
}

bool IsDocumentGetJson(const std::string& req_json) {
  std::string method = lumen_wv2::ToLowerAscii(ExtractJsonField(req_json, "method"));
  if (!method.empty() && method != "get") return false;
  std::string lower = lumen_wv2::ToLowerAscii(req_json);
  if (lower.find("\"x-requested-with\"") != std::string::npos) return false;
  if (lower.find("application/json") != std::string::npos &&
      lower.find("text/html") == std::string::npos) {
    return false;
  }
  return true;
}

}  // namespace

struct WebView2SessionFetcher::Impl {
 public:
  explicit Impl(HWND parent_hwnd) {
    RegisterHostClass();
    profile_dir_ = lumen_wv2::ResolveDefaultProfileDir();
    host_hwnd_ = ::CreateWindowExW(
        0, kFetcherClassName, L"", WS_POPUP, -32000, -32000, 16, 16,
        parent_hwnd, nullptr, ::GetModuleHandleW(nullptr), nullptr);
    if (host_hwnd_) {
      ::SetWindowLongPtrW(host_hwnd_, GWLP_USERDATA,
                          reinterpret_cast<LONG_PTR>(this));
    }
  }

  ~Impl() {
    TeardownWebView();
    if (host_hwnd_ && ::IsWindow(host_hwnd_)) {
      ::SetWindowLongPtrW(host_hwnd_, GWLP_USERDATA, 0);
      ::DestroyWindow(host_hwnd_);
    }
  }

  void SetProfileDir(const std::wstring& dir) {
    if (!dir.empty()) profile_dir_ = dir;
  }

  void Suspend() {
    if (host_hwnd_ && ::IsWindow(host_hwnd_)) {
      ::SendMessageW(host_hwnd_, kMsgSuspend, 0, 0);
    }
  }

  int FetchSync(const char* req_json_utf8, char** out_resp_json) {
    if (!req_json_utf8 || !out_resp_json || !host_hwnd_) return 0;
    *out_resp_json = nullptr;

    std::lock_guard<std::mutex> lock(fetch_mutex_);
    auto task = std::make_shared<PendingFetch>();
    task->req_json = req_json_utf8;
    task->target_url = ExtractJsonField(task->req_json, "url");
    task->target_origin = lumen_wv2::ExtractUrlOrigin(task->target_url);
    task->can_direct_doc = IsDocumentGetJson(task->req_json);
    if (task->target_url.empty() || task->target_origin.empty()) return 0;

    task->done_event = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
    if (!task->done_event) return 0;

    auto* boxed = new std::shared_ptr<PendingFetch>(task);
    if (!::PostMessageW(host_hwnd_, kMsgFetch, 0,
                        reinterpret_cast<LPARAM>(boxed))) {
      delete boxed;
      return 0;
    }
    DWORD waited = ::WaitForSingleObject(task->done_event, kFetchTimeoutMs);
    if (waited != WAIT_OBJECT_0 || !task->ok || task->resp_json.empty()) {
      return 0;
    }
    *out_resp_json = _strdup(task->resp_json.c_str());
    return *out_resp_json ? 1 : 0;
  }

  void OnUiSuspend() {
    FinishPending(false, "");
    TeardownWebView();
  }

  void OnUiFetch(std::shared_ptr<PendingFetch> task) {
    if (active_) {
      FinishPending(false, "");
    }
    active_ = std::move(task);
    std::string desired_proxy = DesktopWebViewBridge::QueryActiveDohProxyUrl();
    if (webview_ && desired_proxy != active_proxy_) {
      TeardownWebView();
    }
    if (!webview_) {
      InitAndRun(desired_proxy);
      return;
    }
    EnsureOriginThenFetch();
  }

 private:
  static void RegisterHostClass() {
    static bool done = false;
    if (done) return;
    WNDCLASSW wc{};
    wc.lpfnWndProc = HostWndProc;
    wc.hInstance = ::GetModuleHandleW(nullptr);
    wc.lpszClassName = kFetcherClassName;
    ::RegisterClassW(&wc);
    done = true;
  }

  static LRESULT CALLBACK HostWndProc(HWND hwnd, UINT msg, WPARAM wp,
                                      LPARAM lp) {
    auto* self = reinterpret_cast<WebView2SessionFetcher::Impl*>(
        ::GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (self && msg == kMsgFetch) {
      std::unique_ptr<std::shared_ptr<PendingFetch>> boxed(
          reinterpret_cast<std::shared_ptr<PendingFetch>*>(lp));
      if (boxed && *boxed) {
        self->OnUiFetch(std::move(*boxed));
      }
      return 0;
    }
    if (self && msg == kMsgSuspend) {
      self->OnUiSuspend();
      return 0;
    }
    return ::DefWindowProcW(hwnd, msg, wp, lp);
  }

  void TeardownWebView() {
    if (controller_) {
      controller_->Close();
      controller_.Reset();
    }
    webview_.Reset();
    env_.Reset();
    current_origin_.clear();
    nav_mode_ = NavMode::kNone;
  }

  void FinishPending(bool ok, std::string resp_json) {
    auto task = std::move(active_);
    active_.reset();
    nav_mode_ = NavMode::kNone;
    if (!task) return;
    task->ok = ok;
    task->resp_json = std::move(resp_json);
    if (task->done_event) ::SetEvent(task->done_event);
  }

  void InitAndRun(const std::string& proxy_url) {
    active_proxy_ = proxy_url;
    lumen_wv2::EnsureDirectoryTree(profile_dir_);
    auto opts = lumen_wv2::CreateEnvOptionsForProxy(proxy_url);
    auto env_cb = lumen_wv2::ComCallback<
        ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler, HRESULT,
        ICoreWebView2Environment*>::
        Create([this](HRESULT hr, ICoreWebView2Environment* created_env)
                   -> HRESULT {
          if (FAILED(hr) || !created_env) {
            FinishPending(false, "");
            return S_OK;
          }
          env_ = lumen_wv2::ComPtr<ICoreWebView2Environment>(created_env);
          created_env->AddRef();

          auto ctrl_cb = lumen_wv2::ComCallback<
              ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,
              HRESULT, ICoreWebView2Controller*>::
              Create([this](HRESULT chr,
                            ICoreWebView2Controller* created_ctrl) -> HRESULT {
                if (FAILED(chr) || !created_ctrl) {
                  FinishPending(false, "");
                  return S_OK;
                }
                controller_ =
                    lumen_wv2::ComPtr<ICoreWebView2Controller>(created_ctrl);
                created_ctrl->AddRef();
                controller_->put_IsVisible(FALSE);
                controller_->get_CoreWebView2(webview_.Put());
                if (!webview_) {
                  FinishPending(false, "");
                  return S_OK;
                }

                EventRegistrationToken nav_tok{};
                auto nav_cb = lumen_wv2::ComCallback<
                    ICoreWebView2NavigationCompletedEventHandler,
                    ICoreWebView2*,
                    ICoreWebView2NavigationCompletedEventArgs*>::
                    Create([this](ICoreWebView2*,
                                  ICoreWebView2NavigationCompletedEventArgs*)
                               -> HRESULT {
                      if (nav_mode_ == NavMode::kNone || !active_) return S_OK;
                      NavMode mode = nav_mode_;
                      nav_mode_ = NavMode::kNone;
                      InspectLoadedDocument(mode);
                      return S_OK;
                    });
                webview_->add_NavigationCompleted(nav_cb.Get(), &nav_tok);

                EventRegistrationToken msg_tok{};
                auto msg_cb = lumen_wv2::ComCallback<
                    ICoreWebView2WebMessageReceivedEventHandler, ICoreWebView2*,
                    ICoreWebView2WebMessageReceivedEventArgs*>::
                    Create([this](ICoreWebView2*,
                                  ICoreWebView2WebMessageReceivedEventArgs*
                                      args) -> HRESULT {
                      if (!active_ || !args) return S_OK;
                      LPWSTR raw_msg = nullptr;
                      if (SUCCEEDED(args->TryGetWebMessageAsString(&raw_msg)) &&
                          raw_msg) {
                        std::string msg_utf8 = lumen_wv2::WideToUtf8(raw_msg);
                        ::CoTaskMemFree(raw_msg);
                        std::string prefix =
                            "LUMEN_FETCH:" + std::to_string(active_seq_) + ":";
                        if (msg_utf8.rfind(prefix, 0) == 0) {
                          std::string payload = msg_utf8.substr(prefix.size());
                          bool should_fallback =
                              active_->can_direct_doc &&
                              !active_->direct_doc_used &&
                              (payload == "ERR" ||
                               payload.find("\"status\":403") !=
                                   std::string::npos ||
                               payload.find("\"status\":503") !=
                                   std::string::npos);
                          if (should_fallback) {
                            StartDirectDocumentNav();
                          } else if (payload == "ERR") {
                            FinishPending(false, "");
                          } else {
                            FinishPending(true, std::move(payload));
                          }
                        } else {
                          std::string doc_prefix =
                              "LUMEN_DOC:" + std::to_string(active_seq_) + ":";
                          if (msg_utf8.rfind(doc_prefix, 0) == 0) {
                            std::string payload =
                                msg_utf8.substr(doc_prefix.size());
                            if (payload == "CHALLENGE") {
                              std::string resp =
                                  "{\"status\":403,\"headers\":[[\"cf-mitigated\","
                                  "\"challenge\"]],\"body\":\"cloudflare just a "
                                  "moment\",\"body_base64\":null,\"final_url\":\"" +
                                  lumen_wv2::JsonEscape(active_->target_url) +
                                  "\"}";
                              current_origin_.clear();
                              FinishPending(true, std::move(resp));
                            } else if (payload == "ORIGIN_OK") {
                              current_origin_ = active_->target_origin;
                              ExecuteJsFetch();
                            } else if (payload.rfind("DOC_OK:", 0) == 0) {
                              std::string json = payload.substr(7);
                              std::string final_url =
                                  ExtractJsonField(json, "final_url");
                              std::string final_origin =
                                  lumen_wv2::ExtractUrlOrigin(final_url);
                              current_origin_ = !final_origin.empty()
                                                    ? final_origin
                                                    : active_->target_origin;
                              FinishPending(true, std::move(json));
                            } else {
                              FinishPending(false, "");
                            }
                          }
                        }
                      }
                      return S_OK;
                    });
                webview_->add_WebMessageReceived(msg_cb.Get(), &msg_tok);

                EnsureOriginThenFetch();
                return S_OK;
              });
          env_->CreateCoreWebView2Controller(host_hwnd_, ctrl_cb.Get());
          return S_OK;
        });

    if (FAILED(::CreateCoreWebView2EnvironmentWithOptions(
            nullptr, profile_dir_.c_str(), opts.Get(), env_cb.Get()))) {
      FinishPending(false, "");
    }
  }

  enum class NavMode { kNone, kOriginThenFetch, kDirectDocument };

  void StartDirectDocumentNav() {
    if (!active_ || !webview_) {
      FinishPending(false, "");
      return;
    }
    active_->direct_doc_used = true;
    nav_mode_ = NavMode::kDirectDocument;
    std::wstring nav_url = lumen_wv2::Utf8ToWide(active_->target_url);
    if (FAILED(webview_->Navigate(nav_url.c_str()))) {
      FinishPending(false, "");
    }
  }

  void EnsureOriginThenFetch() {
    if (!active_ || !webview_) {
      FinishPending(false, "");
      return;
    }
    if (current_origin_ != active_->target_origin) {
      if (active_->can_direct_doc) {
        StartDirectDocumentNav();
        return;
      }
      nav_mode_ = NavMode::kOriginThenFetch;
      std::wstring nav_url =
          lumen_wv2::Utf8ToWide(active_->target_origin + "/");
      if (FAILED(webview_->Navigate(nav_url.c_str()))) {
        FinishPending(false, "");
      }
      return;
    }
    ExecuteJsFetch();
  }

  void InspectLoadedDocument(NavMode mode) {
    if (!active_ || !webview_) return;
    ++active_seq_;
    std::string seq = std::to_string(active_seq_);
    bool want_html = (mode == NavMode::kDirectDocument);
    std::string js =
        "(function(){"
        "var t=(document.title||'').trim();"
        "var bt=(document.body&&document.body.innerText?document.body.innerText:'').trim();"
        "var isChl=!!document.querySelector('#challenge-running,#challenge-stage,#cf-challenge-running,#challenge-form,.cf-browser-verification,iframe[src*=\"challenges.cloudflare.com\"],input[name=\"cf-turnstile-response\"]')"
        "||/just a moment|checking your browser|attention required|verify you are human|one more step|ddos-guard/i.test(t)"
        "||(bt.length<400&&/checking your browser|verify you are human|performing security verification|enable javascript and cookies/i.test(bt));"
        "if(isChl){window.chrome.webview.postMessage('LUMEN_DOC:" +
        seq + ":CHALLENGE');return;}";
    if (want_html) {
      js +=
          "var html=document.documentElement?document.documentElement.outerHTML:'';"
          "window.chrome.webview.postMessage('LUMEN_DOC:" +
          seq +
          ":DOC_OK:'+JSON.stringify({status:200,headers:[['content-type','text/html; charset=utf-8']],body:html,body_base64:null,final_url:location.href||''}));";
    } else {
      js += "window.chrome.webview.postMessage('LUMEN_DOC:" + seq +
            ":ORIGIN_OK');";
    }
    js += "})();";
    std::wstring wjs = lumen_wv2::Utf8ToWide(js);
    if (FAILED(webview_->ExecuteScript(wjs.c_str(), nullptr))) {
      FinishPending(false, "");
    }
  }

  void ExecuteJsFetch() {
    if (!active_ || !webview_) return;
    ++active_seq_;
    std::string seq = std::to_string(active_seq_);
    // Executes same-origin fetch() inside the user-verified WebView2 session.
    // Forbidden browser headers (User-Agent, Cookie, Referer, Host) are omitted
    // because WebView2 attaches the session's real browser headers & cookies.
    std::string js =
        "(async()=>{const req=" + active_->req_json +
        ";const skip=new Set(['user-agent','cookie','referer','host','origin',"
        "'content-length','accept-encoding']);const hdrs={};"
        "for(const p of (req.headers||[])){if(p&&p.length>=2&&!skip.has("
        "String(p[0]).toLowerCase()))hdrs[p[0]]=p[1];}"
        "const opt={method:(req.method||'GET').toUpperCase(),headers:hdrs,"
        "credentials:'include',redirect:'follow'};"
        "if(req.body!=null&&opt.method!=='GET'&&opt.method!=='HEAD'){"
        "opt.body=req.body;}"
        "try{const r=await fetch(req.url,opt);const txt=await r.text();"
        "const rh=[];r.headers.forEach((v,k)=>rh.push([k,v]));"
        "window.chrome.webview.postMessage('LUMEN_FETCH:" +
        seq +
        ":'+JSON.stringify({status:r.status,headers:rh,body:txt,"
        "body_base64:null,final_url:r.url||req.url}));}"
        "catch(e){window.chrome.webview.postMessage('LUMEN_FETCH:" +
        seq + ":ERR');}})();";
    std::wstring wjs = lumen_wv2::Utf8ToWide(js);
    if (FAILED(webview_->ExecuteScript(wjs.c_str(), nullptr))) {
      FinishPending(false, "");
    }
  }

  HWND host_hwnd_ = nullptr;
  std::wstring profile_dir_;
  std::string active_proxy_;
  std::string current_origin_;
  lumen_wv2::ComPtr<ICoreWebView2Environment> env_;
  lumen_wv2::ComPtr<ICoreWebView2Controller> controller_;
  lumen_wv2::ComPtr<ICoreWebView2> webview_;
  std::mutex fetch_mutex_;
  std::shared_ptr<PendingFetch> active_;
  NavMode nav_mode_ = NavMode::kNone;
  uint64_t active_seq_ = 0;
};

namespace {
WebView2SessionFetcher* g_fetcher_instance = nullptr;
std::mutex g_instance_mutex;
}  // namespace

WebView2SessionFetcher::WebView2SessionFetcher(HWND parent_hwnd)
    : impl_(std::make_unique<Impl>(parent_hwnd)) {
  std::lock_guard<std::mutex> lock(g_instance_mutex);
  g_fetcher_instance = this;
}

WebView2SessionFetcher::~WebView2SessionFetcher() {
  {
    std::lock_guard<std::mutex> lock(g_instance_mutex);
    if (g_fetcher_instance == this) g_fetcher_instance = nullptr;
  }
  impl_.reset();
}

void WebView2SessionFetcher::SetProfileDir(const std::wstring& dir) {
  impl_->SetProfileDir(dir);
}

void WebView2SessionFetcher::SuspendForInteractiveWindow() {
  impl_->Suspend();
}

int __cdecl WebView2SessionFetcher::StaticFetchCallback(
    const char* req_json_utf8, char** out_resp_json) {
  WebView2SessionFetcher* inst = nullptr;
  {
    std::lock_guard<std::mutex> lock(g_instance_mutex);
    inst = g_fetcher_instance;
  }
  if (!inst || !inst->impl_) return 0;
  return inst->impl_->FetchSync(req_json_utf8, out_resp_json);
}

void __cdecl WebView2SessionFetcher::StaticFreeCallback(char* ptr) {
  if (ptr) std::free(ptr);
}
