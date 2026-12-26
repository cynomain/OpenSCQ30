mod foreign_rfcomm;

use std::{
    collections::{HashMap, VecDeque},
    ffi::{CStr, CString, c_char},
    panic::AssertUnwindSafe,
    path::PathBuf,
    str::FromStr,
    sync::{
        Arc, Mutex, Once, OnceLock, RwLock,
        atomic::{AtomicU64, Ordering},
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use foreign_rfcomm::{ForeignConnectionBackends, ForeignRfcommState};
use indexmap::IndexMap;
use macaddr::MacAddr6;
use openscq30_i18n::Translate;
use openscq30_lib::{
    DeviceModel, OpenSCQ30Session,
    connection::ConnectionStatus,
    device::OpenSCQ30Device,
    settings::{CategoryId, Setting, SettingId, Value},
    storage::{PairedDevice, QuickPreset},
};
use serde::{Deserialize, Serialize};
use strum::IntoEnumIterator;
use tokio::task::JoinHandle;
use uuid::Uuid;

const MAX_LOG_LINES: usize = 500;

static LOG_INIT: Once = Once::new();
static LOG_BUFFER: OnceLock<Mutex<VecDeque<String>>> = OnceLock::new();
static LAST_PANIC: OnceLock<Mutex<Option<String>>> = OnceLock::new();

fn log_buffer() -> &'static Mutex<VecDeque<String>> {
    LOG_BUFFER.get_or_init(|| Mutex::new(VecDeque::with_capacity(MAX_LOG_LINES)))
}

fn last_panic_store() -> &'static Mutex<Option<String>> {
    LAST_PANIC.get_or_init(|| Mutex::new(None))
}

fn timestamp_ms() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0)
}

fn format_error_chain(err: &(dyn std::error::Error + 'static)) -> String {
    let mut out = err.to_string();
    let mut cur = err.source();
    while let Some(src) = cur {
        out.push_str(": ");
        out.push_str(&src.to_string());
        cur = src.source();
    }
    out
}

fn push_log_line(line: String) {
    if let Ok(mut buf) = log_buffer().lock() {
        if buf.len() >= MAX_LOG_LINES {
            buf.pop_front();
        }
        buf.push_back(line);
    }
}

fn record_log(level: &str, msg: &str) {
    let line = format!("[{}][rust][{}] {}", timestamp_ms(), level, msg);
    match level {
        "ERROR" => log::error!("{msg}"),
        "WARN" => log::warn!("{msg}"),
        _ => log::info!("{msg}"),
    }
    push_log_line(line);
}

struct TracingBufferWriter;

impl std::io::Write for TracingBufferWriter {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        let text = String::from_utf8_lossy(buf);
        for line in text.lines() {
            let trimmed = line.trim();
            if !trimmed.is_empty() {
                push_log_line(format!("[{}][tracing] {}", timestamp_ms(), trimmed));
            }
        }
        Ok(buf.len())
    }

    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

fn init_logging() {
    LOG_INIT.call_once(|| {
        #[cfg(target_os = "android")]
        android_logger::init_once(
            android_logger::Config::default()
                .with_max_level(log::LevelFilter::Debug)
                .with_tag("openscq30-ffi"),
        );

        let _ = tracing_subscriber::fmt()
            .with_ansi(false)
            .with_max_level(tracing::Level::DEBUG)
            .with_target(true)
            .without_time()
            .with_writer(|| TracingBufferWriter)
            .try_init();

        let prev_hook = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |info| {
            let location = info
                .location()
                .map(|l| format!("{}:{}:{}", l.file(), l.line(), l.column()))
                .unwrap_or_else(|| "unknown location".to_owned());
            let payload = if let Some(s) = info.payload().downcast_ref::<&str>() {
                (*s).to_owned()
            } else if let Some(s) = info.payload().downcast_ref::<String>() {
                s.clone()
            } else {
                "non-string panic payload".to_owned()
            };
            let detail = format!("PANIC at {location}: {payload}");
            if let Ok(mut lp) = last_panic_store().lock() {
                *lp = Some(detail.clone());
            }
            record_log("ERROR", &detail);
            prev_hook(info);
        }));

        record_log("INFO", "openscq30-flutter-ffi logging initialized");
    });
}

struct ActiveDevice {
    mac_address: MacAddr6,
    device: Arc<dyn OpenSCQ30Device + Send + Sync>,
    status_rx: tokio::sync::watch::Receiver<ConnectionStatus>,
    watchers: Vec<JoinHandle<()>>,
}

impl Drop for ActiveDevice {
    fn drop(&mut self) {
        for handle in &self.watchers {
            handle.abort();
        }
    }
}

struct AppState {
    runtime: tokio::runtime::Runtime,
    session: RwLock<Option<Arc<OpenSCQ30Session>>>,
    active_device: RwLock<Option<ActiveDevice>>,
    revision: Arc<AtomicU64>,
    foreign_rfcomm: Arc<ForeignRfcommState>,
}

static STATE: OnceLock<AppState> = OnceLock::new();

fn state() -> &'static AppState {
    STATE.get_or_init(|| {
        init_logging();
        record_log("INFO", "Creating Tokio multi-thread runtime");
        AppState {
            runtime: tokio::runtime::Builder::new_multi_thread()
                .enable_all()
                .build()
                .expect("failed to build tokio runtime"),
            session: RwLock::new(None),
            active_device: RwLock::new(None),
            revision: Arc::new(AtomicU64::new(1)),
            foreign_rfcomm: Arc::new(ForeignRfcommState::default()),
        }
    })
}

#[derive(Serialize)]
struct FfiEnvelope<T: Serialize> {
    ok: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    data: Option<T>,
    #[serde(skip_serializing_if = "Option::is_none")]
    error: Option<String>,
}

fn ok_json<T: Serialize>(data: T) -> *mut c_char {
    let json = serde_json::to_string(&FfiEnvelope {
        ok: true,
        data: Some(data),
        error: None,
    })
    .unwrap_or_else(|e| format!(r#"{{"ok":false,"error":"serialize error: {e}"}}"#));
    CString::new(json)
        .unwrap_or_else(|_| CString::new(r#"{"ok":false,"error":"nul in json"}"#).unwrap())
        .into_raw()
}

fn err_json(msg: impl Into<String>) -> *mut c_char {
    let json = serde_json::to_string(&FfiEnvelope::<()> {
        ok: false,
        data: None,
        error: Some(msg.into()),
    })
    .unwrap_or_else(|_| r#"{"ok":false,"error":"unknown error"}"#.to_owned());
    CString::new(json)
        .unwrap_or_else(|_| CString::new(r#"{"ok":false,"error":"nul in error"}"#).unwrap())
        .into_raw()
}

fn ffi_guard<F: FnOnce() -> Result<T, String>, T: Serialize>(op: &str, f: F) -> *mut c_char {
    init_logging();
    if let Ok(mut lp) = last_panic_store().lock() {
        *lp = None;
    }
    match std::panic::catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(data)) => ok_json(data),
        Ok(Err(err)) => {
            record_log("ERROR", &format!("{op} failed: {err}"));
            err_json(format!("{op}: {err}"))
        }
        Err(payload) => {
            let captured = last_panic_store()
                .lock()
                .ok()
                .and_then(|g| g.clone())
                .unwrap_or_else(|| {
                    if let Some(s) = payload.downcast_ref::<&str>() {
                        (*s).to_owned()
                    } else if let Some(s) = payload.downcast_ref::<String>() {
                        s.clone()
                    } else {
                        "unknown panic payload".to_owned()
                    }
                });
            let msg = format!("{op} panicked: {captured}");
            record_log("ERROR", &msg);
            err_json(msg)
        }
    }
}

unsafe fn read_c_str(ptr: *const c_char) -> Result<String, String> {
    if ptr.is_null() {
        return Err("null string pointer".to_owned());
    }
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map(str::to_owned)
        .map_err(|e| format!("invalid utf-8: {e}"))
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct DeviceModelInfo {
    model: DeviceModel,
    name: String,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct DeviceStateSnapshot {
    mac_address: String,
    model: DeviceModel,
    model_name: String,
    connection_status: ConnectionStatus,
    revision: u64,
    categories: IndexMap<CategoryId, IndexMap<SettingId, Setting>>,
    category_titles: HashMap<CategoryId, String>,
    setting_titles: HashMap<SettingId, String>,
    quick_presets: Vec<QuickPreset>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SetSettingEntry {
    setting_id: SettingId,
    value: Value,
}

#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "camelCase")]
enum QuickPresetRequest {
    Save {
        name: String,
    },
    Activate {
        name: String,
    },
    Delete {
        name: String,
    },
    ToggleField {
        name: String,
        setting_id: SettingId,
        is_enabled: bool,
    },
}

fn init_session_inner(db_path: Option<String>) -> Result<bool, String> {
    let app = state();
    let resolved = match db_path {
        Some(path) if !path.is_empty() => PathBuf::from(path),
        _ => std::env::temp_dir().join("openscq30_flutter.sqlite"),
    };
    record_log("INFO", &format!("openscq30_init opening db at {}", resolved.display()));
    if let Some(parent) = resolved.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let session = app
        .runtime
        .block_on(OpenSCQ30Session::new(resolved))
        .map_err(|e| e.to_string())?;
    *app.session.write().map_err(|e| e.to_string())? = Some(Arc::new(session));
    record_log("INFO", "openscq30_init succeeded");
    Ok(true)
}

fn with_session<T>(
    f: impl FnOnce(&OpenSCQ30Session, &tokio::runtime::Runtime) -> Result<T, String>,
) -> Result<T, String> {
    let app = state();
    let guard = app.session.read().map_err(|e| e.to_string())?;
    let session = guard
        .as_ref()
        .ok_or_else(|| "session not initialized; call openscq30_init first".to_owned())?;
    f(session.as_ref(), &app.runtime)
}

fn build_device_snapshot(
    active: &ActiveDevice,
    session: &OpenSCQ30Session,
    runtime: &tokio::runtime::Runtime,
) -> Result<DeviceStateSnapshot, String> {
    let _guard = runtime.enter();
    let categories = active.device.settings_by_category();
    let mut category_titles = HashMap::with_capacity(categories.len());
    let mut setting_titles = HashMap::new();
    for (cat_id, settings) in &categories {
        category_titles.insert(*cat_id, cat_id.translate());
        for setting_id in settings.keys() {
            setting_titles.insert(*setting_id, setting_id.translate());
        }
    }
    let quick_presets = runtime
        .block_on(
            session
                .quick_preset_handler()
                .quick_presets(active.device.as_ref()),
        )
        .map_err(|e| e.to_string())?;

    let model = active.device.model();
    Ok(DeviceStateSnapshot {
        mac_address: active.mac_address.to_string(),
        model,
        model_name: model.translate(),
        connection_status: *active.status_rx.borrow(),
        revision: state().revision.load(Ordering::Relaxed),
        categories,
        category_titles,
        setting_titles,
        quick_presets,
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe {
            drop(CString::from_raw(ptr));
        }
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_get_logs() -> *mut c_char {
    ffi_guard("openscq30_get_logs", || {
        let lines: Vec<String> = log_buffer()
            .lock()
            .map(|b| b.iter().cloned().collect())
            .unwrap_or_default();
        Ok(lines)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_init(db_path: *const c_char) -> *mut c_char {
    ffi_guard("openscq30_init", || {
        let path = if db_path.is_null() {
            None
        } else {
            Some(unsafe { read_c_str(db_path) }?)
        };
        init_session_inner(path)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_device_models() -> *mut c_char {
    ffi_guard("openscq30_device_models", || {
        let models = DeviceModel::iter()
            .map(|model| DeviceModelInfo {
                model,
                name: model.translate(),
            })
            .collect::<Vec<_>>();
        Ok(models)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_paired_devices() -> *mut c_char {
    ffi_guard("openscq30_paired_devices", || {
        with_session(|session, rt| {
            rt.block_on(session.paired_devices())
                .map_err(|e| e.to_string())
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_pair(paired_device_json: *const c_char) -> *mut c_char {
    ffi_guard("openscq30_pair", || {
        let raw = unsafe { read_c_str(paired_device_json) }?;
        record_log("INFO", &format!("openscq30_pair: {raw}"));
        let device: PairedDevice = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        with_session(|session, rt| {
            rt.block_on(session.pair(device))
                .map_err(|e| format_error_chain(&e))?;
            Ok(true)
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_unpair(mac_address: *const c_char) -> *mut c_char {
    ffi_guard("openscq30_unpair", || {
        let mac_str = unsafe { read_c_str(mac_address) }?;
        record_log("INFO", &format!("openscq30_unpair: {mac_str}"));
        let mac = MacAddr6::from_str(&mac_str).map_err(|e| e.to_string())?;
        with_session(|session, rt| {
            rt.block_on(session.unpair(mac))
                .map_err(|e| format_error_chain(&e))?;
            Ok(true)
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_list_devices(
    model_str: *const c_char,
    is_demo: bool,
) -> *mut c_char {
    ffi_guard("openscq30_list_devices", || {
        let model_raw = unsafe { read_c_str(model_str) }?;
        record_log(
            "INFO",
            &format!("openscq30_list_devices model={model_raw} is_demo={is_demo}"),
        );
        let model: DeviceModel =
            serde_json::from_str(&format!(r#""{model_raw}""#)).map_err(|e| e.to_string())?;
        with_session(|session, rt| {
            rt.block_on(async {
                if is_demo {
                    session.list_demo_devices(model).await
                } else {
                    #[cfg(target_os = "android")]
                    {
                        let foreign = ForeignConnectionBackends {
                            state: state().foreign_rfcomm.clone(),
                        };
                        session.list_devices_with_backends(&foreign, model).await
                    }
                    #[cfg(not(target_os = "android"))]
                    {
                        session.list_devices(model).await
                    }
                }
            })
            .map_err(|e| e.to_string())
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_connect(mac_address: *const c_char) -> *mut c_char {
    ffi_guard("openscq30_connect", || {
        let mac_str = unsafe { read_c_str(mac_address) }?;
        record_log("INFO", &format!("openscq30_connect mac={mac_str}"));
        let mac = MacAddr6::from_str(&mac_str).map_err(|e| e.to_string())?;

        // Drop any previous active device inside Tokio runtime context
        {
            let _guard = state().runtime.enter();
            *state().active_device.write().map_err(|e| e.to_string())? = None;
        }

        with_session(|session, rt| {
            let _guard = rt.enter();
            // On Android, `session.connect` panics because `default_backends()` is None
            // even for demo devices. Always use `connect_with_backends` on Android.
            let device = rt
                .block_on(async {
                    #[cfg(target_os = "android")]
                    {
                        let foreign = ForeignConnectionBackends {
                            state: state().foreign_rfcomm.clone(),
                        };
                        session.connect_with_backends(&foreign, mac).await
                    }
                    #[cfg(not(target_os = "android"))]
                    {
                        session.connect(mac).await
                    }
                })
                .map_err(|e| format_error_chain(&e))?;

            let rev = state().revision.clone();
            let mut change_rx = device.watch_for_changes();
            let change_task = rt.spawn(async move {
                while change_rx.changed().await.is_ok() {
                    rev.fetch_add(1, Ordering::Relaxed);
                }
            });

            let rev2 = state().revision.clone();
            let status_rx = device.connection_status();
            let mut status_watch = status_rx.clone();
            let status_task = rt.spawn(async move {
                while status_watch.changed().await.is_ok() {
                    rev2.fetch_add(1, Ordering::Relaxed);
                }
            });

            state().revision.fetch_add(1, Ordering::Relaxed);
            let active = ActiveDevice {
                mac_address: mac,
                device,
                status_rx,
                watchers: vec![change_task, status_task],
            };
            let snapshot = build_device_snapshot(&active, session, rt)?;
            *state().active_device.write().map_err(|e| e.to_string())? = Some(active);
            record_log("INFO", &format!("openscq30_connect succeeded for {mac_str}"));
            Ok(snapshot)
        })
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_disconnect() -> *mut c_char {
    ffi_guard("openscq30_disconnect", || {
        record_log("INFO", "openscq30_disconnect");
        let _guard = state().runtime.enter();
        *state().active_device.write().map_err(|e| e.to_string())? = None;
        state().revision.fetch_add(1, Ordering::Relaxed);
        Ok(true)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_device_state() -> *mut c_char {
    ffi_guard("openscq30_device_state", || {
        let active_guard = state().active_device.read().map_err(|e| e.to_string())?;
        let Some(active) = active_guard.as_ref() else {
            return Ok(None);
        };
        with_session(|session, rt| build_device_snapshot(active, session, rt).map(Some))
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_set_settings(entries_json: *const c_char) -> *mut c_char {
    ffi_guard("openscq30_set_settings", || {
        let raw = unsafe { read_c_str(entries_json) }?;
        record_log("INFO", &format!("openscq30_set_settings: {raw}"));
        let entries: Vec<SetSettingEntry> =
            serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let pairs: Vec<(SettingId, Value)> = entries
            .into_iter()
            .map(|e| (e.setting_id, e.value))
            .collect();

        let device = {
            let active_guard = state().active_device.read().map_err(|e| e.to_string())?;
            active_guard
                .as_ref()
                .ok_or_else(|| "no active device connected".to_owned())?
                .device
                .clone()
        };

        with_session(|session, rt| {
            rt.block_on(async {
                tokio::time::timeout(
                    Duration::from_secs(6),
                    device.set_setting_values(pairs),
                )
                .await
                .map_err(|_| "timed out waiting for device response".to_owned())?
                .map_err(|e| format_error_chain(&e))
            })?;
            state().revision.fetch_add(1, Ordering::Relaxed);
            let active_guard = state().active_device.read().map_err(|e| e.to_string())?;
            let active = active_guard
                .as_ref()
                .ok_or_else(|| "no active device connected".to_owned())?;
            build_device_snapshot(active, session, rt)
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_quick_preset_action(action_json: *const c_char) -> *mut c_char {
    ffi_guard("openscq30_quick_preset_action", || {
        let raw = unsafe { read_c_str(action_json) }?;
        record_log("INFO", &format!("openscq30_quick_preset_action: {raw}"));
        let req: QuickPresetRequest = serde_json::from_str(&raw).map_err(|e| e.to_string())?;

        let device = {
            let active_guard = state().active_device.read().map_err(|e| e.to_string())?;
            active_guard
                .as_ref()
                .ok_or_else(|| "no active device connected".to_owned())?
                .device
                .clone()
        };

        with_session(|session, rt| {
            let handler = session.quick_preset_handler();
            rt.block_on(async {
                tokio::time::timeout(Duration::from_secs(6), async {
                    match req {
                        QuickPresetRequest::Save { name } => handler
                            .save(device.as_ref(), name)
                            .await
                            .map_err(|e| e.to_string()),
                        QuickPresetRequest::Activate { name } => handler
                            .activate(device.as_ref(), name)
                            .await
                            .map_err(|e| e.to_string()),
                        QuickPresetRequest::Delete { name } => handler
                            .delete(device.as_ref(), name)
                            .await
                            .map_err(|e| e.to_string()),
                        QuickPresetRequest::ToggleField {
                            name,
                            setting_id,
                            is_enabled,
                        } => handler
                            .toggle_field(device.as_ref(), name, setting_id, is_enabled)
                            .await
                            .map_err(|e| e.to_string()),
                    }
                })
                .await
                .map_err(|_| "timed out waiting for device response".to_owned())?
            })?;
            state().revision.fetch_add(1, Ordering::Relaxed);
            let active_guard = state().active_device.read().map_err(|e| e.to_string())?;
            let active = active_guard
                .as_ref()
                .ok_or_else(|| "no active device connected".to_owned())?;
            build_device_snapshot(active, session, rt)
        })
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_poll_revision() -> u64 {
    state().revision.load(Ordering::Relaxed)
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct OutboundDrain {
    packets: Vec<Vec<u8>>,
    close_requested: bool,
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_connect_foreign_start(mac_address: *const c_char) -> *mut c_char {
    ffi_guard("openscq30_connect_foreign_start", || {
        let mac_str = unsafe { read_c_str(mac_address) }?;
        record_log("INFO", &format!("openscq30_connect_foreign_start mac={mac_str}"));
        let mac = MacAddr6::from_str(&mac_str).map_err(|e| e.to_string())?;

        let session = state()
            .session
            .read()
            .map_err(|e| e.to_string())?
            .clone()
            .ok_or_else(|| "session not initialized".to_owned())?;

        {
            let _guard = state().runtime.enter();
            *state().active_device.write().map_err(|e| e.to_string())? = None;
        }

        let rfcomm_state = state().foreign_rfcomm.clone();
        rfcomm_state.reset_for_connect();
        let connect_gen = rfcomm_state.generation.load(Ordering::SeqCst);
        let backends = ForeignConnectionBackends {
            state: rfcomm_state.clone(),
        };

        state().runtime.spawn(async move {
            match session.connect_with_backends(&backends, mac).await {
                Ok(device) => {
                    if rfcomm_state.generation.load(Ordering::SeqCst) != connect_gen {
                        record_log(
                            "WARN",
                            &format!("ignoring stale foreign RFCOMM connect success for {mac_str}"),
                        );
                        return;
                    }
                    record_log("INFO", &format!("foreign RFCOMM connected for {mac_str}"));
                    let rev = state().revision.clone();
                    let mut change_rx = device.watch_for_changes();
                    let change_task = tokio::spawn(async move {
                        while change_rx.changed().await.is_ok() {
                            rev.fetch_add(1, Ordering::Relaxed);
                        }
                    });

                    let rev2 = state().revision.clone();
                    let status_rx = device.connection_status();
                    let mut status_watch = status_rx.clone();
                    let status_task = tokio::spawn(async move {
                        while status_watch.changed().await.is_ok() {
                            rev2.fetch_add(1, Ordering::Relaxed);
                        }
                    });

                    let active = ActiveDevice {
                        mac_address: mac,
                        device,
                        status_rx,
                        watchers: vec![change_task, status_task],
                    };
                    if let Ok(mut guard) = state().active_device.write() {
                        *guard = Some(active);
                    }
                    state().revision.fetch_add(1, Ordering::Relaxed);
                    *rfcomm_state
                        .connect_status
                        .lock()
                        .unwrap_or_else(|e| e.into_inner()) = "connected".to_owned();
                }
                Err(err) => {
                    if rfcomm_state.generation.load(Ordering::SeqCst) != connect_gen {
                        record_log(
                            "INFO",
                            &format!("ignoring stale foreign RFCOMM connect error for {mac_str}"),
                        );
                        return;
                    }
                    let detail = format!("{err:?}");
                    record_log(
                        "ERROR",
                        &format!("foreign RFCOMM connect failed for {mac_str}: {detail}"),
                    );
                    *rfcomm_state
                        .connect_error
                        .lock()
                        .unwrap_or_else(|e| e.into_inner()) = Some(detail);
                    *rfcomm_state
                        .connect_status
                        .lock()
                        .unwrap_or_else(|e| e.into_inner()) = "error".to_owned();
                }
            }
        });

        Ok(true)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_connect_foreign_poll() -> *mut c_char {
    ffi_guard("openscq30_connect_foreign_poll", || Ok(state().foreign_rfcomm.poll()))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_rfcomm_select_uuid(uuids_json: *const c_char) -> *mut c_char {
    ffi_guard("openscq30_rfcomm_select_uuid", || {
        let raw = unsafe { read_c_str(uuids_json) }?;
        record_log("INFO", &format!("openscq30_rfcomm_select_uuid candidates={raw}"));
        let uuid_strs: Vec<String> = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let mut parsed = Vec::with_capacity(uuid_strs.len());
        for s in uuid_strs {
            if let Ok(u) = Uuid::parse_str(&s) {
                parsed.push(u);
            }
        }
        let chosen = state().foreign_rfcomm.select_dynamic_uuid(parsed)?;
        record_log("INFO", &format!("openscq30_rfcomm_select_uuid chosen={chosen}"));
        Ok(chosen.to_string())
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_rfcomm_socket_ready(
    ok: bool,
    error_ptr: *const c_char,
) -> *mut c_char {
    ffi_guard("openscq30_rfcomm_socket_ready", || {
        let err = if error_ptr.is_null() {
            None
        } else {
            Some(unsafe { read_c_str(error_ptr) }?)
        };
        record_log(
            if ok { "INFO" } else { "ERROR" },
            &format!("openscq30_rfcomm_socket_ready ok={ok} err={err:?}"),
        );
        state().foreign_rfcomm.complete_socket_open(ok, err)?;
        Ok(true)
    })
}

fn hex_preview(bytes: &[u8]) -> String {
    let shown: Vec<String> = bytes.iter().take(24).map(|b| format!("{b:02x}")).collect();
    if bytes.len() > 24 {
        format!("{} ...", shown.join(" "))
    } else {
        shown.join(" ")
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_rfcomm_push_inbound(bytes_json: *const c_char) -> *mut c_char {
    ffi_guard("openscq30_rfcomm_push_inbound", || {
        let raw = unsafe { read_c_str(bytes_json) }?;
        let bytes: Vec<u8> = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        record_log(
            "INFO",
            &format!("RFCOMM RX {} bytes: {}", bytes.len(), hex_preview(&bytes)),
        );
        state().foreign_rfcomm.push_inbound(bytes)?;
        Ok(true)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_rfcomm_has_outbound() -> bool {
    state().foreign_rfcomm.has_outbound()
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_rfcomm_drain_outbound() -> *mut c_char {
    ffi_guard("openscq30_rfcomm_drain_outbound", || {
        let (packets, close_requested) = state().foreign_rfcomm.drain_outbound();
        for pkt in &packets {
            record_log(
                "INFO",
                &format!("RFCOMM TX {} bytes: {}", pkt.len(), hex_preview(pkt)),
            );
        }
        if close_requested {
            record_log("INFO", "RFCOMM TX close_requested=true");
        }
        Ok(OutboundDrain {
            packets,
            close_requested,
        })
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_rfcomm_notify_disconnected() -> *mut c_char {
    ffi_guard("openscq30_rfcomm_notify_disconnected", || {
        record_log("WARN", "RFCOMM disconnected notification received");
        state().foreign_rfcomm.notify_disconnected();
        state().revision.fetch_add(1, Ordering::Relaxed);
        Ok(true)
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn take_json(ptr: *mut c_char) -> serde_json::Value {
        assert!(!ptr.is_null());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        unsafe { openscq30_free_string(ptr) };
        serde_json::from_str(&text).unwrap()
    }

    #[test]
    fn demo_device_roundtrip() {
        let db = std::env::temp_dir().join(format!(
            "openscq30_ffi_test_{}.sqlite",
            std::process::id()
        ));
        let _ = std::fs::remove_file(&db);
        let db_c = CString::new(db.to_str().unwrap()).unwrap();
        let init_res = take_json(unsafe { openscq30_init(db_c.as_ptr()) });
        assert_eq!(init_res["ok"], true);

        let models = take_json(openscq30_device_models());
        assert_eq!(models["ok"], true);
        assert!(models["data"].as_array().unwrap().len() > 20);

        let model_c = CString::new("SoundcoreA3947").unwrap();
        let demo_list = take_json(unsafe { openscq30_list_devices(model_c.as_ptr(), true) });
        assert_eq!(demo_list["ok"], true);
        let mac = demo_list["data"][0]["macAddress"]
            .as_str()
            .unwrap()
            .to_owned();

        let pair_payload = serde_json::json!({
            "macAddress": mac,
            "model": "SoundcoreA3947",
            "isDemo": true
        })
        .to_string();
        let pair_c = CString::new(pair_payload).unwrap();
        assert_eq!(
            take_json(unsafe { openscq30_pair(pair_c.as_ptr()) })["ok"],
            true
        );

        let mac_c = CString::new(mac).unwrap();
        let conn = take_json(unsafe { openscq30_connect(mac_c.as_ptr()) });
        assert_eq!(conn["ok"], true);
        assert_eq!(conn["data"]["connectionStatus"], "connected");
        assert!(
            conn["data"]["categories"]
                .as_object()
                .unwrap()
                .contains_key("equalizer")
        );

        let logs = take_json(openscq30_get_logs());
        assert_eq!(logs["ok"], true);
        assert!(!logs["data"].as_array().unwrap().is_empty());

        let _ = take_json(openscq30_disconnect());
        let _ = std::fs::remove_file(&db);
    }
}
