//! sz-sim — symulowane telefony SZTAFETA (spec 10 §4, spec 11 §2–3). Własność paczki R8.
//!
//! Symulator używa tego samego kodu rdzenia i protokołu co prawdziwe telefony (`sz-core`, `sz-sync`,
//! `sz-domain`, `sz-routing`); nie ma własnej kopii logiki protokołu.

pub mod checkstate;
pub mod device;
pub mod fakes;
pub mod http;
pub mod measure;
pub mod panel;
pub mod scenario;
pub mod seed;
pub mod ws;

pub use device::{
    hq_pubkey, mesh_session, mesh_sync, now_ms, HttpEndpoint, LocalServer, MeshReport, ServerSyncReport, SimDevice,
    SyncEndpoint,
};
