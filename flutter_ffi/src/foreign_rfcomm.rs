use std::{
    collections::{HashSet, VecDeque},
    panic::Location,
    sync::{Arc, Mutex},
};

use async_trait::async_trait;
use macaddr::MacAddr6;
use openscq30_lib::{
    ConnectionBackends,
    connection::{
        self, ConnectionDescriptor, ConnectionStatus, RfcommBackend, RfcommConnection,
        RfcommServiceSelectionStrategy,
    },
};
use serde::Serialize;
use tokio::sync::{mpsc, oneshot, watch};
use uuid::Uuid;

/// Pending RFCOMM socket open request waiting for Android Kotlin to open the
/// BluetoothSocket and signal readiness.
pub struct PendingSocketOpen {
    pub mac_address: MacAddr6,
    pub strategy: RfcommServiceSelectionStrategy,
    pub ready_tx: Option<oneshot::Sender<Result<(), String>>>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ForeignConnectPoll {
    /// "idle" | "needSocket" | "connecting" | "connected" | "error"
    pub status: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub mac_address: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub constant_uuid: Option<String>,
    pub needs_dynamic_uuid: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

pub struct ForeignRfcommState {
    pub pending_open: Mutex<Option<PendingSocketOpen>>,
    pub inbound_tx: Mutex<Option<mpsc::Sender<Vec<u8>>>>,
    pub early_inbound: Mutex<VecDeque<Vec<u8>>>,
    pub outbound_queue: Mutex<VecDeque<Vec<u8>>>,
    pub status_tx: Mutex<Option<watch::Sender<ConnectionStatus>>>,
    pub connect_status: Mutex<String>,
    pub connect_error: Mutex<Option<String>>,
    pub close_requested: Mutex<bool>,
}

impl Default for ForeignRfcommState {
    fn default() -> Self {
        Self {
            pending_open: Mutex::new(None),
            inbound_tx: Mutex::new(None),
            early_inbound: Mutex::new(VecDeque::new()),
            outbound_queue: Mutex::new(VecDeque::new()),
            status_tx: Mutex::new(None),
            connect_status: Mutex::new("idle".to_owned()),
            connect_error: Mutex::new(None),
            close_requested: Mutex::new(false),
        }
    }
}

impl ForeignRfcommState {
    pub fn reset_for_connect(&self) {
        *self.pending_open.lock().unwrap() = None;
        *self.inbound_tx.lock().unwrap() = None;
        self.early_inbound.lock().unwrap().clear();
        self.outbound_queue.lock().unwrap().clear();
        *self.status_tx.lock().unwrap() = None;
        *self.connect_status.lock().unwrap() = "connecting".to_owned();
        *self.connect_error.lock().unwrap() = None;
        *self.close_requested.lock().unwrap() = false;
    }

    pub fn poll(&self) -> ForeignConnectPoll {
        let pending = self.pending_open.lock().unwrap();
        if let Some(p) = pending.as_ref() {
            let (constant_uuid, needs_dynamic_uuid) = match p.strategy {
                RfcommServiceSelectionStrategy::Constant(u) => (Some(u.to_string()), false),
                RfcommServiceSelectionStrategy::Dynamic(_) => (None, true),
            };
            return ForeignConnectPoll {
                status: "needSocket".to_owned(),
                mac_address: Some(p.mac_address.to_string()),
                constant_uuid,
                needs_dynamic_uuid,
                error: None,
            };
        }
        ForeignConnectPoll {
            status: self.connect_status.lock().unwrap().clone(),
            mac_address: None,
            constant_uuid: None,
            needs_dynamic_uuid: false,
            error: self.connect_error.lock().unwrap().clone(),
        }
    }

    pub fn select_dynamic_uuid(&self, uuids: Vec<Uuid>) -> Result<Uuid, String> {
        let pending = self.pending_open.lock().unwrap();
        let Some(p) = pending.as_ref() else {
            return Err("no pending RFCOMM socket request".to_owned());
        };
        match p.strategy {
            RfcommServiceSelectionStrategy::Constant(u) => Ok(u),
            RfcommServiceSelectionStrategy::Dynamic(select_fn) => {
                let set: HashSet<Uuid> = uuids.into_iter().collect();
                Ok(select_fn(set))
            }
        }
    }

    pub fn complete_socket_open(&self, ok: bool, error: Option<String>) -> Result<(), String> {
        let mut pending = self.pending_open.lock().unwrap();
        let Some(mut req) = pending.take() else {
            return Err("no pending RFCOMM socket request".to_owned());
        };
        if let Some(tx) = req.ready_tx.take() {
            let res = if ok {
                Ok(())
            } else {
                Err(error.unwrap_or_else(|| "Android RFCOMM socket open failed".to_owned()))
            };
            let _ = tx.send(res);
        }
        Ok(())
    }

    pub fn push_inbound(&self, bytes: Vec<u8>) -> Result<(), String> {
        let guard = self.inbound_tx.lock().unwrap();
        if let Some(tx) = guard.as_ref() {
            tx.try_send(bytes)
                .map_err(|e| format!("inbound queue error: {e}"))?;
        } else {
            self.early_inbound.lock().unwrap().push_back(bytes);
        }
        Ok(())
    }

    pub fn drain_outbound(&self) -> (Vec<Vec<u8>>, bool) {
        let packets = self.outbound_queue.lock().unwrap().drain(..).collect();
        let should_close = *self.close_requested.lock().unwrap();
        (packets, should_close)
    }

    pub fn notify_disconnected(&self) {
        if let Some(tx) = self.status_tx.lock().unwrap().as_ref() {
            tx.send_replace(ConnectionStatus::Disconnected);
        }
    }
}

#[derive(Clone)]
pub struct ForeignConnectionBackends {
    pub state: Arc<ForeignRfcommState>,
}

impl ConnectionBackends for ForeignConnectionBackends {
    type Rfcomm = ForeignRfcommBackend;

    async fn rfcomm(&self) -> connection::Result<Self::Rfcomm> {
        Ok(ForeignRfcommBackend {
            state: self.state.clone(),
        })
    }
}

pub struct ForeignRfcommBackend {
    state: Arc<ForeignRfcommState>,
}

#[async_trait]
impl RfcommBackend for ForeignRfcommBackend {
    async fn devices(&self) -> connection::Result<HashSet<ConnectionDescriptor>> {
        // Android bonded device listing is handled directly by MainActivity.kt.
        Ok(HashSet::new())
    }

    async fn connect(
        &self,
        mac_address: MacAddr6,
        service_selection_strategy: RfcommServiceSelectionStrategy,
    ) -> connection::Result<Arc<dyn RfcommConnection + Send + Sync>> {
        let (tx, rx) = oneshot::channel();
        {
            let mut pending = self.state.pending_open.lock().unwrap();
            *pending = Some(PendingSocketOpen {
                mac_address,
                strategy: service_selection_strategy,
                ready_tx: Some(tx),
            });
        }

        let open_res = rx.await.map_err(|_| connection::Error::DeviceNotFound {
            source: None,
            location: Location::caller(),
        })?;
        if let Err(msg) = open_res {
            return Err(connection::Error::Other {
                source: msg.into(),
                location: Location::caller(),
            });
        }

        let (status_tx, _) = watch::channel(ConnectionStatus::Connected);
        *self.state.status_tx.lock().unwrap() = Some(status_tx);

        Ok(Arc::new(ForeignRfcommConnection {
            state: self.state.clone(),
        }))
    }
}

struct ForeignRfcommConnection {
    state: Arc<ForeignRfcommState>,
}

impl Drop for ForeignRfcommConnection {
    fn drop(&mut self) {
        *self.state.close_requested.lock().unwrap() = true;
        if let Some(tx) = self.state.status_tx.lock().unwrap().as_ref() {
            tx.send_replace(ConnectionStatus::Disconnected);
        }
    }
}

#[async_trait]
impl RfcommConnection for ForeignRfcommConnection {
    async fn write(&self, data: &[u8]) -> connection::Result<()> {
        self.state
            .outbound_queue
            .lock()
            .unwrap()
            .push_back(data.to_vec());
        Ok(())
    }

    fn read_channel(&self) -> mpsc::Receiver<Vec<u8>> {
        let (tx, rx) = mpsc::channel(100);
        let mut early = self.state.early_inbound.lock().unwrap();
        while let Some(pkt) = early.pop_front() {
            let _ = tx.try_send(pkt);
        }
        *self.state.inbound_tx.lock().unwrap() = Some(tx);
        rx
    }

    fn connection_status(&self) -> watch::Receiver<ConnectionStatus> {
        let guard = self.state.status_tx.lock().unwrap();
        if let Some(tx) = guard.as_ref() {
            tx.subscribe()
        } else {
            let (_, rx) = watch::channel(ConnectionStatus::Disconnected);
            rx
        }
    }
}
