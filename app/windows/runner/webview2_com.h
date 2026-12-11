#ifndef RUNNER_WEBVIEW2_COM_H_
#define RUNNER_WEBVIEW2_COM_H_

#include <objbase.h>
#include <shlobj.h>
#include <windows.h>

#include <atomic>
#include <cstdio>
#include <cstring>
#include <functional>
#include <string>

#include "WebView2.h"

namespace lumen_wv2 {

template <typename T>
class ComPtr {
 public:
  ComPtr() = default;
  explicit ComPtr(T* ptr) : ptr_(ptr) {}
  ComPtr(const ComPtr& other) : ptr_(other.ptr_) {
    if (ptr_) ptr_->AddRef();
  }
  ComPtr(ComPtr&& other) noexcept : ptr_(other.ptr_) { other.ptr_ = nullptr; }
  ~ComPtr() { Reset(); }

  ComPtr& operator=(const ComPtr& other) {
    if (this != &other) {
      Reset();
      ptr_ = other.ptr_;
      if (ptr_) ptr_->AddRef();
    }
    return *this;
  }

  ComPtr& operator=(ComPtr&& other) noexcept {
    if (this != &other) {
      Reset();
      ptr_ = other.ptr_;
      other.ptr_ = nullptr;
    }
    return *this;
  }

  void Reset() {
    if (ptr_) {
      ptr_->Release();
      ptr_ = nullptr;
    }
  }

  T* Get() const { return ptr_; }
  T** Put() {
    Reset();
    return &ptr_;
  }
  T* operator->() const { return ptr_; }
  explicit operator bool() const { return ptr_ != nullptr; }

  template <typename U>
  ComPtr<U> As() const {
    ComPtr<U> out;
    if (ptr_) {
      ptr_->QueryInterface(__uuidof(U), reinterpret_cast<void**>(out.Put()));
    }
    return out;
  }

 private:
  T* ptr_ = nullptr;
};

template <typename Interface, typename Arg1, typename Arg2>
class ComCallback : public Interface {
 public:
  using Fn = std::function<HRESULT(Arg1, Arg2)>;

  static ComPtr<Interface> Create(Fn fn) {
    return ComPtr<Interface>(new ComCallback(std::move(fn)));
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
    if (!ppv) return E_POINTER;
    if (riid == __uuidof(IUnknown) || riid == __uuidof(Interface)) {
      *ppv = static_cast<Interface*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }

  ULONG STDMETHODCALLTYPE Release() override {
    ULONG c = --ref_count_;
    if (c == 0) delete this;
    return c;
  }

  HRESULT STDMETHODCALLTYPE Invoke(Arg1 a1, Arg2 a2) override {
    return fn_ ? fn_(a1, a2) : S_OK;
  }

 private:
  explicit ComCallback(Fn fn) : fn_(std::move(fn)) {}
  std::atomic<ULONG> ref_count_{1};
  Fn fn_;
};

class EnvOptions : public ICoreWebView2EnvironmentOptions {
 public:
  static ComPtr<ICoreWebView2EnvironmentOptions> Create(
      const std::wstring& additional_args) {
    return ComPtr<ICoreWebView2EnvironmentOptions>(
        new EnvOptions(additional_args));
  }

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void** ppv) override {
    if (!ppv) return E_POINTER;
    if (riid == __uuidof(IUnknown) ||
        riid == __uuidof(ICoreWebView2EnvironmentOptions)) {
      *ppv = static_cast<ICoreWebView2EnvironmentOptions*>(this);
      AddRef();
      return S_OK;
    }
    *ppv = nullptr;
    return E_NOINTERFACE;
  }

  ULONG STDMETHODCALLTYPE AddRef() override { return ++ref_count_; }

  ULONG STDMETHODCALLTYPE Release() override {
    ULONG c = --ref_count_;
    if (c == 0) delete this;
    return c;
  }

  HRESULT STDMETHODCALLTYPE
  get_AdditionalBrowserArguments(LPWSTR* value) override {
    return CopyWide(args_, value);
  }
  HRESULT STDMETHODCALLTYPE
  put_AdditionalBrowserArguments(LPCWSTR value) override {
    args_ = value ? value : L"";
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE get_Language(LPWSTR* value) override {
    if (!value) return E_POINTER;
    if (lang_.empty()) {
      *value = nullptr;
      return S_OK;
    }
    return CopyWide(lang_, value);
  }
  HRESULT STDMETHODCALLTYPE put_Language(LPCWSTR value) override {
    lang_ = value ? value : L"";
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE
  get_TargetCompatibleBrowserVersion(LPWSTR* value) override {
    // WebView2LoaderStatic rejects empty/null TargetCompatibleBrowserVersion
    // with E_INVALIDARG (0x80070057). Use a widely-supported baseline version
    // compatible with all modern Edge WebView2 Runtimes.
    return CopyWide(target_ver_, value);
  }
  HRESULT STDMETHODCALLTYPE
  put_TargetCompatibleBrowserVersion(LPCWSTR value) override {
    if (value && *value) target_ver_ = value;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE
  get_AllowSingleSignOnUsingOSPrimaryAccount(BOOL* allow) override {
    if (!allow) return E_POINTER;
    *allow = FALSE;
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE
  put_AllowSingleSignOnUsingOSPrimaryAccount(BOOL) override {
    return S_OK;
  }

 private:
  explicit EnvOptions(std::wstring args) : args_(std::move(args)) {}

  static HRESULT CopyWide(const std::wstring& src, LPWSTR* out) {
    if (!out) return E_POINTER;
    size_t bytes = (src.size() + 1) * sizeof(wchar_t);
    auto* mem = static_cast<LPWSTR>(::CoTaskMemAlloc(bytes));
    if (!mem) return E_OUTOFMEMORY;
    std::memcpy(mem, src.c_str(), bytes);
    *out = mem;
    return S_OK;
  }

  std::atomic<ULONG> ref_count_{1};
  std::wstring args_;
  std::wstring lang_;
  std::wstring target_ver_ = L"100.0.1185.39";
};

inline std::wstring Utf8ToWide(const std::string& s) {
  if (s.empty()) return L"";
  int needed = ::MultiByteToWideChar(CP_UTF8, 0, s.data(),
                                     static_cast<int>(s.size()), nullptr, 0);
  if (needed <= 0) return L"";
  std::wstring out(static_cast<size_t>(needed), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()),
                        out.data(), needed);
  return out;
}

inline std::string WideToUtf8(const std::wstring& w) {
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

inline std::string ToLowerAscii(std::string s) {
  for (char& c : s) {
    if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
  }
  return s;
}

inline bool IsChallengePageTitle(const std::string& title) {
  std::string lower = ToLowerAscii(title);
  if (lower.empty()) return false;
  return lower.find("just a moment") != std::string::npos ||
         lower.find("attention required") != std::string::npos ||
         lower.find("checking your browser") != std::string::npos ||
         lower.find("one more step") != std::string::npos ||
         lower.find("verify you are human") != std::string::npos ||
         lower.find("ddos-guard") != std::string::npos;
}

inline bool IsUrlLikeTitle(const std::string& title, const std::string& uri) {
  std::string lt = ToLowerAscii(title);
  if (lt.empty()) return true;
  if (lt.rfind("http://", 0) == 0 || lt.rfind("https://", 0) == 0) return true;
  std::string lu = ToLowerAscii(uri);
  size_t scheme = lu.find("://");
  if (scheme != std::string::npos) {
    std::string without_scheme = lu.substr(scheme + 3);
    if (!without_scheme.empty() && without_scheme.back() == '/') {
      without_scheme.pop_back();
    }
    if (lt == without_scheme) return true;
    size_t slash = without_scheme.find('/');
    std::string host =
        slash == std::string::npos ? without_scheme : without_scheme.substr(0, slash);
    if (lt == host) return true;
  }
  return false;
}

inline std::string FormatHResult(HRESULT hr) {
  char buf[24];
  snprintf(buf, sizeof(buf), "0x%08lX", static_cast<unsigned long>(hr));
  return std::string(buf);
}

inline void EnsureDirectoryTree(const std::wstring& dir) {
  if (!dir.empty()) {
    ::SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
  }
}

inline ComPtr<ICoreWebView2EnvironmentOptions> CreateEnvOptionsForProxy(
    const std::string& proxy_url) {
  if (proxy_url.empty()) {
    return ComPtr<ICoreWebView2EnvironmentOptions>();
  }
  return EnvOptions::Create(L"--proxy-server=" + Utf8ToWide(proxy_url));
}

inline bool IsWebView2RuntimeInstalled() {
  LPWSTR version = nullptr;
  HRESULT hr = ::GetAvailableCoreWebView2BrowserVersionString(nullptr, &version);
  bool ok = SUCCEEDED(hr) && version != nullptr && version[0] != L'\0';
  if (version) ::CoTaskMemFree(version);
  return ok;
}

inline std::string UnquoteJsonString(const std::string& raw) {
  if (raw.size() < 2 || raw.front() != '"' || raw.back() != '"') return raw;
  std::string out;
  out.reserve(raw.size());
  for (size_t i = 1; i + 1 < raw.size(); ++i) {
    if (raw[i] == '\\' && i + 2 < raw.size()) {
      ++i;
      switch (raw[i]) {
        case '"': out.push_back('"'); break;
        case '\\': out.push_back('\\'); break;
        case '/': out.push_back('/'); break;
        case 'n': out.push_back('\n'); break;
        case 'r': out.push_back('\r'); break;
        case 't': out.push_back('\t'); break;
        default: out.push_back(raw[i]); break;
      }
    } else {
      out.push_back(raw[i]);
    }
  }
  return out;
}

inline std::string JsonEscape(const std::string& raw) {
  std::string out;
  out.reserve(raw.size() + 16);
  for (unsigned char c : raw) {
    switch (c) {
      case '"': out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\b': out += "\\b"; break;
      case '\f': out += "\\f"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      default:
        if (c < 0x20) {
          char buf[8];
          snprintf(buf, sizeof(buf), "\\u%04x", c);
          out += buf;
        } else {
          out.push_back(static_cast<char>(c));
        }
    }
  }
  return out;
}

inline std::string ExtractUrlOrigin(const std::string& url) {
  size_t scheme = url.find("://");
  if (scheme == std::string::npos) return "";
  size_t host_start = scheme + 3;
  size_t slash = url.find('/', host_start);
  if (slash == std::string::npos) return url;
  return url.substr(0, slash);
}

inline std::wstring ResolveDefaultProfileDir() {
  wchar_t buf[MAX_PATH] = {};
  DWORD len = ::GetEnvironmentVariableW(L"LUMEN_APP_DIR", buf, MAX_PATH);
  if (len > 0 && len < MAX_PATH) {
    return std::wstring(buf, len) + L"\\webview2_profile";
  }
  len = ::GetEnvironmentVariableW(L"LOCALAPPDATA", buf, MAX_PATH);
  if (len > 0 && len < MAX_PATH) {
    return std::wstring(buf, len) + L"\\Lumen\\webview2_profile";
  }
  return L"webview2_profile";
}

}  // namespace lumen_wv2

#endif  // RUNNER_WEBVIEW2_COM_H_
