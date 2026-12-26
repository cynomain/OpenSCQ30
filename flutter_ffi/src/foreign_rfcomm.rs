use std::{
    collections::{HashSet, VecDeque},
    panic::Location,
    sync::{
        Arc, Mutex, MutexGuard,
        atomic::{AtomicU64, Ordering},
    },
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

fn lock_unpoisoned<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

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
    pub generation: AtomicU64,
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
            generation: AtomicU64::new(0),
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
        self.generation.fetch_add(1, Ordering::SeqCst);
        *lock_unpoisoned(&self.pending_open) = None;
        *lock_unpoisoned(&self.inbound_tx) = None;
        lock_unpoisoned(&self.early_inbound).clear();
        lock_unpoisoned(&self.outbound_queue).clear();
        *lock_unpoisoned(&self.status_tx) = None;
        *lock_unpoisoned(&self.connect_status) = "connecting".to_owned();
        *lock_unpoisoned(&self.connect_error) = None;
        *lock_unpoisoned(&self.close_requested) = false;
    }

    pub fn poll(&self) -> ForeignConnectPoll {
        let pending = lock_unpoisoned(&self.pending_open);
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
            status: lock_unpoisoned(&self.connect_status).clone(),
            mac_address: None,
            constant_uuid: None,
            needs_dynamic_uuid: false,
            error: lock_unpoisoned(&self.connect_error).clone(),
        }
    }

    pub fn select_dynamic_uuid(&self, uuids: Vec<Uuid>) -> Result<Uuid, String> {
        let pending = lock_unpoisoned(&self.pending_open);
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
        let mut pending = lock_unpoisoned(&self.pending_open);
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
        let mut guard = lock_unpoisoned(&self.inbound_tx);
        if let Some(tx) = guard.as_ref() {
            if let Err(mpsc::error::TrySendError::Closed(_)) = tx.try_send(bytes) {
                // Device disconnected and dropped its reader; clear stale sender without throwing.
                *guard = None;
            }
        } else if lock_unpoisoned(&self.connect_status).as_str() == "connecting" {
            let mut early = lock_unpoisoned(&self.early_inbound);
            if early.len() < 100 {
                early.push_back(bytes);
            }
        }
        Ok(())
    }

    pub fn has_outbound(&self) -> bool {
        !lock_unpoisoned(&self.outbound_queue).is_empty()
            || *lock_unpoisoned(&self.close_requested)
    }

    pub fn drain_outbound(&self) -> (Vec<Vec<u8>>, bool) {
        let packets = lock_unpoisoned(&self.outbound_queue).drain(..).collect();
        let mut close_req = lock_unpoisoned(&self.close_requested);
        let should_close = *close_req;
        *close_req = false;
        (packets, should_close)
    }

    pub fn notify_disconnected(&self) {
        // Drop inbound sender so openscq30-lib's packet reader terminates cleanly.
        *lock_unpoisoned(&self.inbound_tx) = None;
        lock_unpoisoned(&self.outbound_queue).clear();
        if let Some(tx) = lock_unpoisoned(&self.status_tx).as_ref() {
            tx.send_replace(ConnectionStatus::Disconnected);
        }
    }

    pub fn is_disconnected(&self) -> bool {
        lock_unpoisoned(&self.status_tx)
            .as_ref()
            .is_some_and(|tx| *tx.borrow() == ConnectionStatus::Disconnected)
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
        let generation = self.state.generation.load(Ordering::SeqCst);
        let (tx, rx) = oneshot::channel();
        {
            let mut pending = lock_unpoisoned(&self.state.pending_open);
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
        *lock_unpoisoned(&self.state.status_tx) = Some(status_tx);

        Ok(Arc::new(ForeignRfcommConnection {
            state: self.state.clone(),
            generation,
        }))
    }
}

struct ForeignRfcommConnection {
    state: Arc<ForeignRfcommState>,
    generation: u64,
}

impl Drop for ForeignRfcommConnection {
    fn drop(&mut self) {
        // Ignore stale drops from an older connection after a reconnect has started.
        if self.state.generation.load(Ordering::SeqCst) == self.generation {
            *lock_unpoisoned(&self.state.close_requested) = true;
            self.state.notify_disconnected();
        }
    }
}

#[async_trait]
impl RfcommConnection for ForeignRfcommConnection {
    async fn write(&self, data: &[u8]) -> connection::Result<()> {
        if self.state.generation.load(Ordering::SeqCst) != self.generation
            || self.state.is_disconnected()
        {
            return Err(connection::Error::Other {
                source: "RFCOMM connection disconnected".into(),
                location: Location::caller(),
            });
        }
        lock_unpoisoned(&self.state.outbound_queue).push_back(data.to_vec());
        Ok(())
    }

    fn read_channel(&self) -> mpsc::Receiver<Vec<u8>> {
        let (tx, rx) = mpsc::channel(100);
        // Lock inbound_tx before early_inbound to match push_inbound's lock order.
        let mut inbound_guard = lock_unpoisoned(&self.state.inbound_tx);
        let mut early = lock_unpoisoned(&self.state.early_inbound);
        while let Some(pkt) = early.pop_front() {
            let _ = tx.try_send(pkt);
        }
        *inbound_guard = Some(tx);
        rx
    }

    fn connection_status(&self) -> watch::Receiver<ConnectionStatus> {
        let guard = lock_unpoisoned(&self.state.status_tx);
        if let Some(tx) = guard.as_ref() {
            tx.subscribe()
        } else {
            let (_, rx) = watch::channel(ConnectionStatus::Disconnected);
            rx
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stale_connection_drop_does_not_poison_reconnect() {
        let state = Arc::new(ForeignRfcommState::default());
        state.reset_for_connect();
        let old_conn = ForeignRfcommConnection {
            state: state.clone(),
            generation: state.generation.load(Ordering::SeqCst),
        };

        // Start a newer connection before the old one finishes dropping on another task.
        state.reset_for_connect();
        let (status_tx, _) = watch::channel(ConnectionStatus::Connected);
        *lock_unpoisoned(&state.status_tx) = Some(status_tx);

        drop(old_conn);

        assert!(!state.is_disconnected());
        assert_eq!(state.drain_outbound().1, false);
    }

    #[test]
    fn early_inbound_buffers_until_read_channel_and_disconnect_clears() {
        let state = Arc::new(ForeignRfcommState::default());
        state.reset_for_connect();
        assert!(!state.has_outbound());

        // Packets arriving before read_channel() is attached are buffered.
        state.push_inbound(vec![1, 2, 3]).unwrap();
        let (status_tx, _) = watch::channel(ConnectionStatus::Connected);
        *lock_unpoisoned(&state.status_tx) = Some(status_tx);

        let conn = ForeignRfcommConnection {
            state: state.clone(),
            generation: state.generation.load(Ordering::SeqCst),
        };
        let mut rx = conn.read_channel();
        assert_eq!(rx.try_recv().unwrap(), vec![1, 2, 3]);

        // Live packets deliver directly and disconnect closes the channel.
        state.push_inbound(vec![4, 5]).unwrap();
        assert_eq!(rx.try_recv().unwrap(), vec![4, 5]);

        state.notify_disconnected();
        assert!(state.is_disconnected());
        assert!(matches!(
            rx.try_recv(),
            Err(mpsc::error::TryRecvError::Disconnected)
        ));
    }
}
