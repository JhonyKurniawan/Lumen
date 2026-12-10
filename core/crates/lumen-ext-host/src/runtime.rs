use std::collections::HashMap;
use std::sync::{mpsc, Arc, Mutex};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use lumen_model::{ExtensionEnvelope, ExtensionError, ExtensionErrorKind, HttpRequest};
use lumen_net::NetClient;
use serde::{Deserialize, Serialize};
use wasmi::{Caller, Config, Engine, Linker, Module, Store, StoreLimits, StoreLimitsBuilder};

use crate::js_sandbox::eval_sandboxed;
use crate::{HostError, SUPPORTED_ABI_VERSION};

#[derive(Debug, Clone)]
pub struct SandboxLimits {
    pub max_fuel: u64,
    pub max_memory_bytes: usize,
    pub timeout: Duration,
    pub js_timeout: Duration,
}

impl Default for SandboxLimits {
    fn default() -> Self {
        Self {
            max_fuel: 2_000_000_000,
            max_memory_bytes: 64 * 1024 * 1024,
            timeout: Duration::from_secs(20),
            js_timeout: Duration::from_secs(2),
        }
    }
}

pub struct HostState {
    pub ext_id: String,
    pub net: NetClient,
    pub settings: HashMap<String, String>,
    pub kv: Arc<Mutex<HashMap<String, String>>>,
    pub logs: Arc<Mutex<Vec<(u32, String)>>>,
    pub limits: StoreLimits,
    pub js_timeout: Duration,
    pub deadline: Instant,
}

#[derive(Deserialize)]
struct JsEvalReq {
    code: String,
    #[serde(default)]
    input: String,
}

#[derive(Deserialize)]
struct KvSetReq {
    key: String,
    value: String,
}

#[derive(Serialize)]
struct HostJsonResult<T: Serialize> {
    #[serde(skip_serializing_if = "Option::is_none")]
    ok: Option<T>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

pub struct CompiledExtension {
    engine: Engine,
    module: Module,
    abi_version: u32,
}

impl CompiledExtension {
    pub fn compile(wasm_bytes: &[u8]) -> Result<Self, HostError> {
        let mut config = Config::default();
        config.consume_fuel(true);
        let engine = Engine::new(&config);
        let module =
            Module::new(&engine, wasm_bytes).map_err(|e| HostError::WasmCompile(e.to_string()))?;

        let abi_version = probe_abi_version(&engine, &module)?;
        if abi_version != SUPPORTED_ABI_VERSION {
            return Err(HostError::UnsupportedAbiVersion {
                found: abi_version,
                supported: SUPPORTED_ABI_VERSION,
            });
        }

        Ok(Self {
            engine,
            module,
            abi_version,
        })
    }

    pub fn abi_version(&self) -> u32 {
        self.abi_version
    }

    #[allow(clippy::too_many_arguments)]
    pub fn call_json<I: Serialize, O: for<'de> Deserialize<'de>>(
        &self,
        method: &str,
        input: &I,
        ext_id: &str,
        net: &NetClient,
        settings: HashMap<String, String>,
        kv: Arc<Mutex<HashMap<String, String>>>,
        logs: Arc<Mutex<Vec<(u32, String)>>>,
        sandbox: &SandboxLimits,
    ) -> Result<O, HostError> {
        let input_json =
            serde_json::to_string(input).map_err(|e| HostError::Serialization(e.to_string()))?;
        let raw_output = self.call_raw(
            method,
            &input_json,
            ext_id,
            net,
            settings,
            kv,
            logs,
            sandbox,
        )?;
        let envelope: ExtensionEnvelope<O> = serde_json::from_str(&raw_output)
            .map_err(|e| HostError::Serialization(format!("output ekstensi tidak valid: {e}")))?;

        if let Some(err) = envelope.error {
            return Err(HostError::Extension(err));
        }
        envelope.ok.ok_or_else(|| {
            HostError::Extension(ExtensionError::new(
                ExtensionErrorKind::Parse,
                "ekstensi tidak mengembalikan data maupun error",
            ))
        })
    }

    #[allow(clippy::too_many_arguments)]
    pub fn call_raw(
        &self,
        method: &str,
        input_json: &str,
        ext_id: &str,
        net: &NetClient,
        settings: HashMap<String, String>,
        kv: Arc<Mutex<HashMap<String, String>>>,
        logs: Arc<Mutex<Vec<(u32, String)>>>,
        sandbox: &SandboxLimits,
    ) -> Result<String, HostError> {
        let engine = self.engine.clone();
        let module = self.module.clone();
        let method = method.to_string();
        let input_json = input_json.to_string();
        let ext_id = ext_id.to_string();
        let net = net.clone();
        let sandbox = sandbox.clone();
        let timeout = sandbox.timeout;

        let (tx, rx) = mpsc::channel();
        std::thread::spawn(move || {
            let res = run_wasm_call(
                &engine,
                &module,
                &method,
                &input_json,
                &ext_id,
                &net,
                settings,
                kv,
                logs,
                &sandbox,
            );
            let _ = tx.send(res);
        });

        rx.recv_timeout(timeout).map_err(|e| match e {
            mpsc::RecvTimeoutError::Timeout => HostError::Timeout,
            mpsc::RecvTimeoutError::Disconnected => {
                HostError::WasmRuntime("thread eksekusi ekstensi berhenti tak terduga".to_string())
            }
        })?
    }
}

#[allow(clippy::too_many_arguments)]
fn run_wasm_call(
    engine: &Engine,
    module: &Module,
    method: &str,
    input_json: &str,
    ext_id: &str,
    net: &NetClient,
    settings: HashMap<String, String>,
    kv: Arc<Mutex<HashMap<String, String>>>,
    logs: Arc<Mutex<Vec<(u32, String)>>>,
    sandbox: &SandboxLimits,
) -> Result<String, HostError> {
    let deadline = Instant::now() + sandbox.timeout;
    let store_limits = StoreLimitsBuilder::new()
        .memory_size(sandbox.max_memory_bytes)
        .build();

    let state = HostState {
        ext_id: ext_id.to_string(),
        net: net.clone(),
        settings,
        kv,
        logs,
        limits: store_limits,
        js_timeout: sandbox.js_timeout,
        deadline,
    };

    let mut store = Store::new(engine, state);
    store.limiter(|s| &mut s.limits);
    store
        .set_fuel(sandbox.max_fuel)
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;

    let linker = build_linker(engine)?;
    let instance = linker
        .instantiate(&mut store, module)
        .and_then(|pre| pre.start(&mut store))
        .map_err(map_trap)?;

    let memory = instance
        .get_memory(&store, "memory")
        .ok_or(HostError::MissingExport("memory"))?;
    let alloc = instance
        .get_typed_func::<u32, u32>(&store, "lumen_alloc")
        .map_err(|_| HostError::MissingExport("lumen_alloc"))?;
    let dealloc = instance
        .get_typed_func::<(u32, u32), ()>(&store, "lumen_dealloc")
        .map_err(|_| HostError::MissingExport("lumen_dealloc"))?;
    let call = instance
        .get_typed_func::<(u32, u32, u32, u32), u64>(&store, "lumen_call")
        .map_err(|_| HostError::MissingExport("lumen_call"))?;

    let method_bytes = method.as_bytes();
    let input_bytes = input_json.as_bytes();

    let method_ptr = write_guest_bytes(&mut store, &memory, &alloc, method_bytes)?;
    let input_ptr = write_guest_bytes(&mut store, &memory, &alloc, input_bytes)?;

    let packed = call
        .call(
            &mut store,
            (
                method_ptr,
                method_bytes.len() as u32,
                input_ptr,
                input_bytes.len() as u32,
            ),
        )
        .map_err(map_trap)?;

    if Instant::now() >= deadline {
        return Err(HostError::Timeout);
    }

    let _ = store.set_fuel(1_000_000);
    let _ = dealloc.call(&mut store, (method_ptr, method_bytes.len() as u32));
    let _ = dealloc.call(&mut store, (input_ptr, input_bytes.len() as u32));

    let (out_ptr, out_len) = unpack_ptr_len(packed);
    let out_bytes = read_guest_bytes(&store, &memory, out_ptr, out_len)?;
    let _ = dealloc.call(&mut store, (out_ptr, out_len));

    String::from_utf8(out_bytes)
        .map_err(|e| HostError::Serialization(format!("output bukan UTF-8: {e}")))
}

fn probe_abi_version(engine: &Engine, module: &Module) -> Result<u32, HostError> {
    let mut store = Store::new(engine, ());
    store
        .set_fuel(1_000_000)
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;
    let mut linker = Linker::<()>::new(engine);
    define_noop_imports(&mut linker)?;
    let instance = linker
        .instantiate(&mut store, module)
        .and_then(|pre| pre.start(&mut store))
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;
    let abi_fn = instance
        .get_typed_func::<(), u32>(&store, "lumen_abi_version")
        .map_err(|_| HostError::MissingExport("lumen_abi_version"))?;
    abi_fn
        .call(&mut store, ())
        .map_err(|e| HostError::WasmRuntime(e.to_string()))
}

fn define_noop_imports(linker: &mut Linker<()>) -> Result<(), HostError> {
    linker
        .func_wrap("lumen", "http_fetch", |_: u32, _: u32| 0u64)
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;
    linker
        .func_wrap("lumen", "js_eval", |_: u32, _: u32| 0u64)
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;
    linker
        .func_wrap("lumen", "kv_get", |_: u32, _: u32| 0u64)
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;
    linker
        .func_wrap("lumen", "kv_set", |_: u32, _: u32| 0u64)
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;
    linker
        .func_wrap("lumen", "setting_get", |_: u32, _: u32| 0u64)
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;
    linker
        .func_wrap("lumen", "log", |_: u32, _: u32, _: u32| {})
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;
    linker
        .func_wrap("lumen", "now_ms", || 0i64)
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;
    Ok(())
}

fn build_linker(engine: &Engine) -> Result<Linker<HostState>, HostError> {
    let mut linker = Linker::<HostState>::new(engine);

    linker
        .func_wrap(
            "lumen",
            "http_fetch",
            |mut caller: Caller<'_, HostState>, ptr: u32, len: u32| -> u64 {
                if Instant::now() >= caller.data().deadline {
                    return write_host_err(&mut caller, "batas waktu ekstensi habis");
                }
                let raw = match read_caller_string(&mut caller, ptr, len) {
                    Ok(s) => s,
                    Err(e) => return write_host_err(&mut caller, &e),
                };
                let req: HttpRequest = match serde_json::from_str(&raw) {
                    Ok(r) => r,
                    Err(e) => return write_host_err(&mut caller, &format!("JSON request: {e}")),
                };
                let ext_id = caller.data().ext_id.clone();
                let net = caller.data().net.clone();
                match net.fetch_for_extension(&ext_id, &req) {
                    Ok(resp) => write_host_ok(&mut caller, &resp),
                    Err(e) => write_host_err(&mut caller, &e.to_string()),
                }
            },
        )
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;

    linker
        .func_wrap(
            "lumen",
            "js_eval",
            |mut caller: Caller<'_, HostState>, ptr: u32, len: u32| -> u64 {
                let raw = match read_caller_string(&mut caller, ptr, len) {
                    Ok(s) => s,
                    Err(e) => return write_host_err(&mut caller, &e),
                };
                let req: JsEvalReq = match serde_json::from_str(&raw) {
                    Ok(r) => r,
                    Err(e) => return write_host_err(&mut caller, &format!("JSON js_eval: {e}")),
                };
                let remaining = caller
                    .data()
                    .deadline
                    .saturating_duration_since(Instant::now());
                if remaining.is_zero() {
                    return write_host_err(&mut caller, "batas waktu ekstensi habis");
                }
                let timeout = caller.data().js_timeout.min(remaining);
                match eval_sandboxed(&req.code, &req.input, timeout) {
                    Ok(out) => write_host_ok(&mut caller, &out),
                    Err(e) => write_host_err(&mut caller, &e.to_string()),
                }
            },
        )
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;

    linker
        .func_wrap(
            "lumen",
            "kv_get",
            |mut caller: Caller<'_, HostState>, ptr: u32, len: u32| -> u64 {
                let key = match read_caller_string(&mut caller, ptr, len) {
                    Ok(s) => s,
                    Err(e) => return write_host_err(&mut caller, &e),
                };
                let value = caller
                    .data()
                    .kv
                    .lock()
                    .ok()
                    .and_then(|map| map.get(&key).cloned());
                write_host_ok(&mut caller, &value)
            },
        )
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;

    linker
        .func_wrap(
            "lumen",
            "kv_set",
            |mut caller: Caller<'_, HostState>, ptr: u32, len: u32| -> u64 {
                let raw = match read_caller_string(&mut caller, ptr, len) {
                    Ok(s) => s,
                    Err(e) => return write_host_err(&mut caller, &e),
                };
                let req: KvSetReq = match serde_json::from_str(&raw) {
                    Ok(r) => r,
                    Err(e) => return write_host_err(&mut caller, &format!("JSON kv_set: {e}")),
                };
                if let Ok(mut map) = caller.data().kv.lock() {
                    map.insert(req.key, req.value);
                }
                write_host_ok(&mut caller, &true)
            },
        )
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;

    linker
        .func_wrap(
            "lumen",
            "setting_get",
            |mut caller: Caller<'_, HostState>, ptr: u32, len: u32| -> u64 {
                let key = match read_caller_string(&mut caller, ptr, len) {
                    Ok(s) => s,
                    Err(e) => return write_host_err(&mut caller, &e),
                };
                let value = caller.data().settings.get(&key).cloned();
                write_host_ok(&mut caller, &value)
            },
        )
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;

    linker
        .func_wrap(
            "lumen",
            "log",
            |mut caller: Caller<'_, HostState>, level: u32, ptr: u32, len: u32| {
                if let Ok(msg) = read_caller_string(&mut caller, ptr, len) {
                    if let Ok(mut logs) = caller.data().logs.lock() {
                        logs.push((level, msg));
                    }
                }
            },
        )
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;

    linker
        .func_wrap("lumen", "now_ms", || -> i64 {
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_millis() as i64)
                .unwrap_or(0)
        })
        .map_err(|e| HostError::WasmRuntime(e.to_string()))?;

    Ok(linker)
}

fn read_caller_string(
    caller: &mut Caller<'_, HostState>,
    ptr: u32,
    len: u32,
) -> Result<String, String> {
    let mem = caller
        .get_export("memory")
        .and_then(|e| e.into_memory())
        .ok_or_else(|| "ekspor memory tidak ditemukan".to_string())?;
    let mut buf = vec![0u8; len as usize];
    mem.read(&*caller, ptr as usize, &mut buf)
        .map_err(|e| format!("gagal membaca memori guest: {e}"))?;
    String::from_utf8(buf).map_err(|e| format!("string guest bukan UTF-8: {e}"))
}

fn write_host_ok<T: Serialize>(caller: &mut Caller<'_, HostState>, val: &T) -> u64 {
    let payload = HostJsonResult {
        ok: Some(val),
        error: None,
    };
    let json =
        serde_json::to_string(&payload).unwrap_or_else(|_| "{\"error\":\"serialize\"}".into());
    write_caller_bytes(caller, json.as_bytes())
}

fn write_host_err(caller: &mut Caller<'_, HostState>, msg: &str) -> u64 {
    let payload: HostJsonResult<()> = HostJsonResult {
        ok: None,
        error: Some(msg.to_string()),
    };
    let json =
        serde_json::to_string(&payload).unwrap_or_else(|_| "{\"error\":\"serialize\"}".into());
    write_caller_bytes(caller, json.as_bytes())
}

fn write_caller_bytes(caller: &mut Caller<'_, HostState>, bytes: &[u8]) -> u64 {
    let Some(alloc_fn) = caller
        .get_export("lumen_alloc")
        .and_then(|e| e.into_func())
        .and_then(|f| f.typed::<u32, u32>(&*caller).ok())
    else {
        return 0;
    };
    let Ok(ptr) = alloc_fn.call(&mut *caller, bytes.len() as u32) else {
        return 0;
    };
    let Some(mem) = caller.get_export("memory").and_then(|e| e.into_memory()) else {
        return 0;
    };
    if mem.write(&mut *caller, ptr as usize, bytes).is_err() {
        return 0;
    }
    pack_ptr_len(ptr, bytes.len() as u32)
}

fn write_guest_bytes(
    store: &mut Store<HostState>,
    memory: &wasmi::Memory,
    alloc: &wasmi::TypedFunc<u32, u32>,
    bytes: &[u8],
) -> Result<u32, HostError> {
    let ptr = alloc
        .call(&mut *store, bytes.len() as u32)
        .map_err(map_trap)?;
    memory
        .write(&mut *store, ptr as usize, bytes)
        .map_err(|e| HostError::WasmRuntime(format!("gagal menulis ke memori guest: {e}")))?;
    Ok(ptr)
}

fn read_guest_bytes(
    store: &Store<HostState>,
    memory: &wasmi::Memory,
    ptr: u32,
    len: u32,
) -> Result<Vec<u8>, HostError> {
    let mut buf = vec![0u8; len as usize];
    memory
        .read(store, ptr as usize, &mut buf)
        .map_err(|e| HostError::WasmRuntime(format!("gagal membaca output guest: {e}")))?;
    Ok(buf)
}

fn pack_ptr_len(ptr: u32, len: u32) -> u64 {
    ((ptr as u64) << 32) | (len as u64)
}

fn unpack_ptr_len(packed: u64) -> (u32, u32) {
    ((packed >> 32) as u32, (packed & 0xFFFF_FFFF) as u32)
}

fn map_trap(err: wasmi::Error) -> HostError {
    if let Some(code) = err.as_trap_code() {
        if matches!(code, wasmi::core::TrapCode::OutOfFuel) {
            return HostError::FuelExhausted;
        }
    }
    let msg = err.to_string();
    if msg.to_ascii_lowercase().contains("fuel") {
        return HostError::FuelExhausted;
    }
    HostError::WasmRuntime(msg)
}
