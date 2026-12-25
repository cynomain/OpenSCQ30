mod foreign_rfcomm;

use std::{
    collections::HashMap,
    ffi::{CStr, CString, c_char},
    panic::AssertUnwindSafe,
    path::PathBuf,
    str::FromStr,
    sync::{
        Arc, OnceLock, RwLock,
        atomic::{AtomicU64, Ordering},
    },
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
    STATE.get_or_init(|| AppState {
        runtime: tokio::runtime::Builder::new_multi_thread()
            .enable_all()
            .build()
            .expect("failed to build tokio runtime"),
        session: RwLock::new(None),
        active_device: RwLock::new(None),
        revision: Arc::new(AtomicU64::new(1)),
        foreign_rfcomm: Arc::new(ForeignRfcommState::default()),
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

fn ffi_guard<F: FnOnce() -> Result<T, String>, T: Serialize>(f: F) -> *mut c_char {
    match std::panic::catch_unwind(AssertUnwindSafe(f)) {
        Ok(Ok(data)) => ok_json(data),
        Ok(Err(err)) => err_json(err),
        Err(_) => err_json("internal panic in openscq30-flutter-ffi"),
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
    let session = app
        .runtime
        .block_on(async {
            match db_path {
                Some(path) if !path.is_empty() => OpenSCQ30Session::new(PathBuf::from(path)).await,
                _ => {
                    let temp = std::env::temp_dir().join("openscq30_flutter.sqlite");
                    OpenSCQ30Session::new(temp).await
                }
            }
        })
        .map_err(|e| e.to_string())?;
    *app.session.write().map_err(|e| e.to_string())? = Some(Arc::new(session));
    Ok(true)
}

fn with_session<T>(f: impl FnOnce(&OpenSCQ30Session, &tokio::runtime::Runtime) -> Result<T, String>) -> Result<T, String> {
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
        .block_on(session.quick_preset_handler().quick_presets(active.device.as_ref()))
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
pub unsafe extern "C" fn openscq30_init(db_path: *const c_char) -> *mut c_char {
    ffi_guard(|| {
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
    ffi_guard(|| {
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
    ffi_guard(|| {
        with_session(|session, rt| {
            rt.block_on(session.paired_devices())
                .map_err(|e| e.to_string())
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_pair(paired_device_json: *const c_char) -> *mut c_char {
    ffi_guard(|| {
        let raw = unsafe { read_c_str(paired_device_json) }?;
        let device: PairedDevice = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        with_session(|session, rt| {
            rt.block_on(session.pair(device))
                .map_err(|e| e.to_string())?;
            Ok(true)
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_unpair(mac_address: *const c_char) -> *mut c_char {
    ffi_guard(|| {
        let mac_str = unsafe { read_c_str(mac_address) }?;
        let mac = MacAddr6::from_str(&mac_str).map_err(|e| e.to_string())?;
        with_session(|session, rt| {
            rt.block_on(session.unpair(mac))
                .map_err(|e| e.to_string())?;
            Ok(true)
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_list_devices(
    model_str: *const c_char,
    is_demo: bool,
) -> *mut c_char {
    ffi_guard(|| {
        let model_raw = unsafe { read_c_str(model_str) }?;
        let model: DeviceModel =
            serde_json::from_str(&format!(r#""{model_raw}""#)).map_err(|e| e.to_string())?;
        with_session(|session, rt| {
            rt.block_on(async {
                if is_demo {
                    session.list_demo_devices(model).await
                } else {
                    session.list_devices(model).await
                }
            })
            .map_err(|e| e.to_string())
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_connect(mac_address: *const c_char) -> *mut c_char {
    ffi_guard(|| {
        let mac_str = unsafe { read_c_str(mac_address) }?;
        let mac = MacAddr6::from_str(&mac_str).map_err(|e| e.to_string())?;

        // Drop any previous active device inside Tokio runtime context
        {
            let _guard = state().runtime.enter();
            *state().active_device.write().map_err(|e| e.to_string())? = None;
        }

        with_session(|session, rt| {
            let _guard = rt.enter();
            let device = rt
                .block_on(session.connect(mac))
                .map_err(|e| e.to_string())?;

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
            Ok(snapshot)
        })
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_disconnect() -> *mut c_char {
    ffi_guard(|| {
        let _guard = state().runtime.enter();
        *state().active_device.write().map_err(|e| e.to_string())? = None;
        state().revision.fetch_add(1, Ordering::Relaxed);
        Ok(true)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_device_state() -> *mut c_char {
    ffi_guard(|| {
        let active_guard = state().active_device.read().map_err(|e| e.to_string())?;
        let Some(active) = active_guard.as_ref() else {
            return Ok(None);
        };
        with_session(|session, rt| build_device_snapshot(active, session, rt).map(Some))
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_set_settings(entries_json: *const c_char) -> *mut c_char {
    ffi_guard(|| {
        let raw = unsafe { read_c_str(entries_json) }?;
        let entries: Vec<SetSettingEntry> =
            serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let pairs: Vec<(SettingId, Value)> = entries
            .into_iter()
            .map(|e| (e.setting_id, e.value))
            .collect();

        let active_guard = state().active_device.read().map_err(|e| e.to_string())?;
        let active = active_guard
            .as_ref()
            .ok_or_else(|| "no active device connected".to_owned())?;

        with_session(|session, rt| {
            rt.block_on(active.device.set_setting_values(pairs))
                .map_err(|e| e.to_string())?;
            state().revision.fetch_add(1, Ordering::Relaxed);
            build_device_snapshot(active, session, rt)
        })
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_quick_preset_action(action_json: *const c_char) -> *mut c_char {
    ffi_guard(|| {
        let raw = unsafe { read_c_str(action_json) }?;
        let req: QuickPresetRequest = serde_json::from_str(&raw).map_err(|e| e.to_string())?;

        let active_guard = state().active_device.read().map_err(|e| e.to_string())?;
        let active = active_guard
            .as_ref()
            .ok_or_else(|| "no active device connected".to_owned())?;

        with_session(|session, rt| {
            let handler = session.quick_preset_handler();
            rt.block_on(async {
                match req {
                    QuickPresetRequest::Save { name } => handler
                        .save(active.device.as_ref(), name)
                        .await
                        .map_err(|e| e.to_string()),
                    QuickPresetRequest::Activate { name } => handler
                        .activate(active.device.as_ref(), name)
                        .await
                        .map_err(|e| e.to_string()),
                    QuickPresetRequest::Delete { name } => handler
                        .delete(active.device.as_ref(), name)
                        .await
                        .map_err(|e| e.to_string()),
                    QuickPresetRequest::ToggleField {
                        name,
                        setting_id,
                        is_enabled,
                    } => handler
                        .toggle_field(active.device.as_ref(), name, setting_id, is_enabled)
                        .await
                        .map_err(|e| e.to_string()),
                }
            })?;
            state().revision.fetch_add(1, Ordering::Relaxed);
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
    ffi_guard(|| {
        let mac_str = unsafe { read_c_str(mac_address) }?;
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
        let backends = ForeignConnectionBackends {
            state: rfcomm_state.clone(),
        };

        state().runtime.spawn(async move {
            match session.connect_with_backends(&backends, mac).await {
                Ok(device) => {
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
                    *rfcomm_state.connect_status.lock().unwrap() = "connected".to_owned();
                }
                Err(err) => {
                    *rfcomm_state.connect_error.lock().unwrap() = Some(err.to_string());
                    *rfcomm_state.connect_status.lock().unwrap() = "error".to_owned();
                }
            }
        });

        Ok(true)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_connect_foreign_poll() -> *mut c_char {
    ffi_guard(|| Ok(state().foreign_rfcomm.poll()))
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_rfcomm_select_uuid(uuids_json: *const c_char) -> *mut c_char {
    ffi_guard(|| {
        let raw = unsafe { read_c_str(uuids_json) }?;
        let uuid_strs: Vec<String> = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        let mut parsed = Vec::with_capacity(uuid_strs.len());
        for s in uuid_strs {
            if let Ok(u) = Uuid::parse_str(&s) {
                parsed.push(u);
            }
        }
        let chosen = state().foreign_rfcomm.select_dynamic_uuid(parsed)?;
        Ok(chosen.to_string())
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_rfcomm_socket_ready(
    ok: bool,
    error_ptr: *const c_char,
) -> *mut c_char {
    ffi_guard(|| {
        let err = if error_ptr.is_null() {
            None
        } else {
            Some(unsafe { read_c_str(error_ptr) }?)
        };
        state().foreign_rfcomm.complete_socket_open(ok, err)?;
        Ok(true)
    })
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn openscq30_rfcomm_push_inbound(bytes_json: *const c_char) -> *mut c_char {
    ffi_guard(|| {
        let raw = unsafe { read_c_str(bytes_json) }?;
        let bytes: Vec<u8> = serde_json::from_str(&raw).map_err(|e| e.to_string())?;
        state().foreign_rfcomm.push_inbound(bytes)?;
        Ok(true)
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_rfcomm_drain_outbound() -> *mut c_char {
    ffi_guard(|| {
        let (packets, close_requested) = state().foreign_rfcomm.drain_outbound();
        Ok(OutboundDrain {
            packets,
            close_requested,
        })
    })
}

#[unsafe(no_mangle)]
pub extern "C" fn openscq30_rfcomm_notify_disconnected() -> *mut c_char {
    ffi_guard(|| {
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
        assert_eq!(take_json(unsafe { openscq30_pair(pair_c.as_ptr()) })["ok"], true);

        let mac_c = CString::new(mac).unwrap();
        let conn = take_json(unsafe { openscq30_connect(mac_c.as_ptr()) });
        assert_eq!(conn["ok"], true);
        assert_eq!(conn["data"]["connectionStatus"], "connected");
        assert!(conn["data"]["categories"].as_object().unwrap().contains_key("equalizer"));

        let _ = take_json(openscq30_disconnect());
        let _ = std::fs::remove_file(&db);
    }
}
