use std::sync::mpsc;
use std::time::Duration;

use boa_engine::property::Attribute;
use boa_engine::{js_string, Context, JsValue, Source};

use crate::HostError;

const MAX_LOOP_ITERATIONS: u64 = 1_500_000;
const MAX_RECURSION_DEPTH: usize = 256;
const MAX_STACK_SIZE: usize = 16 * 1024;

pub fn eval_sandboxed(code: &str, input: &str, timeout: Duration) -> Result<String, HostError> {
    let code_owned = code.to_string();
    let input_owned = input.to_string();
    let (tx, rx) = mpsc::channel();

    std::thread::spawn(move || {
        let res = run_boa(&code_owned, &input_owned);
        let _ = tx.send(res);
    });

    match rx.recv_timeout(timeout) {
        Ok(res) => res,
        Err(mpsc::RecvTimeoutError::Timeout) => Err(HostError::Timeout),
        Err(mpsc::RecvTimeoutError::Disconnected) => Err(HostError::JsEval(
            "worker JS berhenti tak terduga".to_string(),
        )),
    }
}

fn run_boa(code: &str, input: &str) -> Result<String, HostError> {
    let mut ctx = Context::default();
    {
        let limits = ctx.runtime_limits_mut();
        limits.set_loop_iteration_limit(MAX_LOOP_ITERATIONS);
        limits.set_recursion_limit(MAX_RECURSION_DEPTH);
        limits.set_stack_size_limit(MAX_STACK_SIZE);
    }

    ctx.register_global_property(
        js_string!("__LUMEN_INPUT__"),
        JsValue::from(js_string!(input)),
        Attribute::READONLY,
    )
    .map_err(|e| HostError::JsEval(e.to_string()))?;

    let val = ctx
        .eval(Source::from_bytes(code))
        .map_err(|e| HostError::JsEval(e.to_string()))?;

    if val.is_undefined() || val.is_null() {
        return Ok(String::new());
    }
    if let Some(s) = val.as_string() {
        return Ok(s.to_std_string_escaped());
    }
    if let Ok(Some(json)) = val.to_json(&mut ctx) {
        return Ok(json.to_string());
    }
    val.to_string(&mut ctx)
        .map(|s| s.to_std_string_escaped())
        .map_err(|e| HostError::JsEval(e.to_string()))
}
