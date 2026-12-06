//! Symulowany telefon: `Node` z rdzenia na magazynie w pamięci + klucz demo roli (albo brak klucza).
//!
//! Cała logika protokołu (podpisy, zaufanie, sesja, synchronizacja z serwerem) pochodzi z `sz-core`
//! i `sz-sync`. Tu jest tylko „kleje”: wymiana ramek między dwoma węzłami w pamięci, HTTP do serwera
//! i odczyty pomocnicze do asercji.

use std::collections::VecDeque;

use anyhow::{anyhow, bail, Result};
use prost::Message;
use sha2::{Digest, Sha256};
use sz_core::pb::{self, HopReport, SyncRequest, SyncResponse};
use sz_core::{demo_seed, AuthorId, Keypair, Payload, Reject, Role, Trust, Verified};
use sz_domain::{Scenario, World};
use sz_sync::{
    handle_sync_detailed, Frame, MemStore, Node, Session, StoredEvent, SyncClient, Via,
};

use crate::http::Http;

/// Bieżący czas w ms (zegar ścienny).
pub fn now_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

/// Klucz publiczny sztabu wyprowadzony ze scenariusza (korzeń zaufania).
pub fn hq_pubkey(sc: &Scenario) -> [u8; 32] {
    Keypair::from_seed(demo_seed(&sc.demo_seed, Role::Hq, 0)).public()
}

/// Klucz demo roli: `(rola, subject_id)`.
pub fn demo_keypair(sc: &Scenario, role: Role, subject: u32) -> Keypair {
    Keypair::from_seed(demo_seed(&sc.demo_seed, role, subject))
}

/// Drugi koniec synchronizacji telefon ↔ serwer: HTTP albo serwer w pamięci.
pub trait SyncEndpoint {
    fn exchange(&mut self, req: &SyncRequest) -> Result<SyncResponse>;
}

/// `POST /v1/sync` przez HTTP.
pub struct HttpEndpoint {
    pub http: Http,
}

impl HttpEndpoint {
    pub fn new(url: &str) -> Result<HttpEndpoint> {
        Ok(HttpEndpoint { http: Http::new(url)? })
    }
}

impl SyncEndpoint for HttpEndpoint {
    fn exchange(&mut self, req: &SyncRequest) -> Result<SyncResponse> {
        let r = self.http.request("POST", "/v1/sync", &[("Content-Type", "application/x-protobuf")], &req.encode_to_vec())?;
        if r.status != 200 {
            bail!("POST /v1/sync: HTTP {} ({})", r.status, String::from_utf8_lossy(&r.body).chars().take(200).collect::<String>());
        }
        Ok(SyncResponse::decode(r.body.as_slice())?)
    }
}

/// Serwer w pamięci: ten sam `handle_sync`, który woła powłoka serwera. Do testów bez serwera
/// i do pomiaru transferu.
pub struct LocalServer {
    pub node: Node,
    pub hq: Keypair,
    pub rejects: Vec<Reject>,
    pub requests: usize,
}

impl LocalServer {
    /// Pusty serwer (zna tylko klucz sztabu).
    pub fn empty(sc: &Scenario) -> LocalServer {
        let hq = demo_keypair(sc, Role::Hq, 0);
        let mut node = Node::new(Trust::new(hq.public()), Box::new(MemStore::new()), [0xEE; 8], "serwer");
        node.set_demo(true);
        LocalServer { node, hq, rejects: Vec::new(), requests: 0 }
    }

    /// Serwer ze zdarzeniami startowymi scenariusza (`seed_events`), podpisanymi kluczem sztabu.
    pub fn seeded(sc: &Scenario) -> LocalServer {
        let mut s = LocalServer::empty(sc);
        for (_, _, payload) in sz_domain::seed_events(sc) {
            s.node.emit(&s.hq, payload, now_ms());
        }
        s
    }
}

impl SyncEndpoint for LocalServer {
    fn exchange(&mut self, req: &SyncRequest) -> Result<SyncResponse> {
        self.requests += 1;
        let o = handle_sync_detailed(&mut self.node, req.clone(), now_ms());
        self.rejects.extend(o.rejects);
        Ok(o.response)
    }
}

/// Wynik `server_sync`.
#[derive(Debug, Clone, Default)]
pub struct ServerSyncReport {
    pub rounds: usize,
    /// Rozmiary treści żądań i odpowiedzi (protobuf, bez nagłówków HTTP).
    pub request_bytes: usize,
    pub response_bytes: usize,
    /// Paczki zdarzeń na łączu (po kompresji): do serwera i z serwera.
    pub batch_up_bytes: usize,
    pub batch_down_bytes: usize,
    /// Suma `SyncResponse.rejected`.
    pub server_rejected: u32,
    /// O ile urządzenie urosło (liczba zdarzeń w magazynie).
    pub new_events: usize,
}

/// Wynik jednej sesji mesh.
#[derive(Debug, Default)]
pub struct MeshReport {
    pub rounds: usize,
    /// Suma rozmiarów ramek (bez 4-bajtowego prefiksu długości) w obu kierunkach, ze wszystkich rund.
    pub bytes: usize,
    /// To samo, tylko ostatnia runda.
    pub last_round_bytes: usize,
    /// Zdarzenia przyjęte przez `a` (od `b`) i przez `b` (od `a`).
    pub accepted_a: Vec<Verified>,
    pub accepted_b: Vec<Verified>,
    /// Odrzucenia po stronie `a` (zdarzenia od `b`) i `b` (zdarzenia od `a`).
    pub rejected_a: Vec<Reject>,
    pub rejected_b: Vec<Reject>,
    /// Raporty przeskoków w kolejności powstawania.
    pub hops: Vec<HopReport>,
}

/// Symulowany telefon.
pub struct SimDevice {
    pub label: String,
    pub device: [u8; 8],
    pub node: Node,
    key: Option<Keypair>,
    pub role: Option<(Role, u32)>,
    /// „Widzi serwer”: `false` = tryb samolotowy, brak HTTP.
    pub online: bool,
    client: SyncClient,
}

impl SimDevice {
    /// Telefon z rolą (`Some((rola, subject_id))`, klucz demo) albo mieszkaniec (`None`, bez klucza).
    pub fn new(sc: &Scenario, label: &str, role: Option<(Role, u32)>, online: bool) -> SimDevice {
        let device: [u8; 8] = Sha256::digest(format!("sztafeta-sim/{label}").as_bytes())[..8].try_into().expect("8 B");
        let mut node = Node::new(Trust::new(hq_pubkey(sc)), Box::new(MemStore::new()), device, label);
        node.set_demo(true);
        // Serwer po `demo/reset` ignoruje numery autorów demo, które już widział (granice numeracji),
        // a nowe urządzenie zaczyna od pustego magazynu; numeracja od czasu zegara ściennego (ms)
        // leży zawsze nad poprzednim przebiegiem. Dziury w numeracji nikomu nie przeszkadzają.
        node.seq_base = now_ms();
        SimDevice {
            label: label.to_string(),
            device,
            node,
            key: role.map(|(r, s)| demo_keypair(sc, r, s)),
            role,
            online,
            client: SyncClient::new(),
        }
    }

    pub fn author(&self) -> Option<AuthorId> {
        self.key.as_ref().map(|k| k.author_id())
    }

    pub fn keypair(&self) -> Option<&Keypair> {
        self.key.as_ref()
    }

    /// Zapisuje własne zdarzenie. Mieszkaniec (bez klucza) nie ma żadnej metody zapisu.
    pub fn emit(&mut self, payload: Payload) -> Result<Verified> {
        let kp = self.key.as_ref().ok_or_else(|| anyhow!("{}: mieszkaniec nie ma klucza i nie może nic zapisać", self.label))?;
        Ok(self.node.emit(kp, payload, now_ms()))
    }

    /// Wszystkie zdarzenia w magazynie (rosnąco wg `(hlc, author, seq)`).
    pub fn events(&self) -> Vec<StoredEvent> {
        let mut out = Vec::new();
        self.node.store.replay(&mut |e| out.push(e.clone()));
        out
    }

    pub fn has_event(&self, author: &AuthorId, seq: u64) -> bool {
        self.node.store.have().contains(author, seq)
    }

    /// Skrót stanu mesh (to, co telefony wymieniają między sobą).
    pub fn mesh_hash(&self) -> [u8; 8] {
        self.node.store.mesh_have().hash()
    }

    /// Liczba zdarzeń zakresu mesh w magazynie.
    pub fn mesh_event_count(&self) -> usize {
        self.events().iter().filter(|e| e.v.scope == sz_core::Scope::Mesh).count()
    }

    /// Liczba wszystkich zdarzeń w magazynie.
    pub fn event_count(&self) -> usize {
        self.events().len()
    }

    /// Prawdziwa projekcja domeny zbudowana ze zdarzeń tego telefonu (kolejka kierowcy,
    /// zlecenia, potrzeby widziane przez telefon).
    pub fn world(&self, sc: &Scenario) -> World {
        let mut w = World::new(sc);
        self.node.store.replay(&mut |e| w.apply(e));
        w
    }

    /// Wstrzykuje zdarzenie prosto do magazynu z pominięciem weryfikacji — tak zachowuje się
    /// złośliwy telefon (do testów fałszywek). Odbiorcy i tak je zweryfikują.
    pub fn inject_unverified(&mut self, v: &Verified) -> Result<()> {
        self.node.store.insert(v, Via::Local, now_ms())?;
        Ok(())
    }

    /// Synchronizacja z serwerem (`SyncClient` + `POST /v1/sync`) do zbieżności (najwyżej 8 rund).
    pub fn server_sync(&mut self, ep: &mut dyn SyncEndpoint) -> Result<ServerSyncReport> {
        if !self.online {
            bail!("{}: urządzenie nie widzi serwera (tryb samolotowy)", self.label);
        }
        let before = self.event_count();
        let mut rep = ServerSyncReport::default();
        for _ in 0..8 {
            let req = self.client.build_request(&mut self.node, now_ms());
            rep.rounds += 1;
            rep.request_bytes += req.encoded_len();
            rep.batch_up_bytes += req.batch.as_ref().map(|b| b.data.len()).unwrap_or(0);
            let resp = ep.exchange(&req)?;
            rep.response_bytes += resp.encoded_len();
            rep.batch_down_bytes += resp.batch.as_ref().map(|b| b.data.len()).unwrap_or(0);
            rep.server_rejected += resp.rejected;
            if !self.client.apply_response(&mut self.node, resp, now_ms()) {
                rep.new_events = self.event_count().saturating_sub(before);
                return Ok(rep);
            }
        }
        bail!("{}: synchronizacja z serwerem nie zbiegła po 8 rundach", self.label)
    }

    /// Synchronizacja z serwerem pod adresem HTTP.
    pub fn server_sync_url(&mut self, server_url: &str) -> Result<ServerSyncReport> {
        let mut ep = HttpEndpoint::new(server_url)?;
        self.server_sync(&mut ep)
    }
}

fn frame_len(f: &Frame) -> usize {
    f.encoded_len()
}

/// Ponowna wysyłka tej samej paczki zdarzeń do serwera przez bramę `gate` (krok 12 scenariusza):
/// surowe `SyncRequest` z `Hello` bramy i paczką zbudowaną przez `sz_sync::pack_all`.
/// Zwraca sumę `SyncResponse.rejected` i łączny rozmiar żądań.
pub fn replay_through_gate(ep: &mut dyn SyncEndpoint, gate: &SimDevice, events: &[pb::SignedEvent]) -> Result<(u32, usize)> {
    let (mut rejected, mut bytes) = (0u32, 0usize);
    for batch in sz_sync::pack_all(events, sz_sync::DICT_VERSION) {
        let req = SyncRequest {
            hello: Some(pb::Hello {
                proto: 1,
                device: gate.device.to_vec(),
                label: gate.label.clone(),
                max_bytes: 0,
                have_hash: vec![],
                known_peer_hash: vec![],
                dict: sz_sync::DICT_VERSION,
            }),
            have: None,
            batch: Some(batch),
            hops: vec![],
        };
        bytes += req.encoded_len();
        rejected += ep.exchange(&req)?.rejected;
    }
    Ok((rejected, bytes))
}

/// Jedna sesja mesh `a` ↔ `b`: ramka po ramce przez `Session`, transport `SIM`.
/// Zwraca raport tylko z tej sesji.
pub fn mesh_session(a: &mut SimDevice, b: &mut SimDevice) -> MeshReport {
    let mut rep = MeshReport { rounds: 1, ..Default::default() };
    let mut sa = Session::default();
    let mut sb = Session::default();
    let mut to_a: VecDeque<Frame> = VecDeque::new();
    let mut to_b: VecDeque<Frame> = VecDeque::new();
    let fa = Session::start(&a.node);
    let fb = Session::start(&b.node);
    rep.bytes += frame_len(&fa) + frame_len(&fb);
    to_b.push_back(fa);
    to_a.push_back(fb);
    // Zabezpieczenie przed pętlą nieskończoną: sesja ma kilka ramek, nie tysiące.
    for _ in 0..10_000 {
        let mut progressed = false;
        if let Some(f) = to_a.pop_front() {
            progressed = true;
            let out = sa.on_frame(&mut a.node, f, Via::Sim, now_ms());
            for fr in out.frames {
                rep.bytes += frame_len(&fr);
                to_b.push_back(fr);
            }
            rep.accepted_a.extend(out.accepted);
            rep.rejected_a.extend(out.rejected);
            rep.hops.extend(out.hops);
        }
        if let Some(f) = to_b.pop_front() {
            progressed = true;
            let out = sb.on_frame(&mut b.node, f, Via::Sim, now_ms());
            for fr in out.frames {
                rep.bytes += frame_len(&fr);
                to_a.push_back(fr);
            }
            rep.accepted_b.extend(out.accepted);
            rep.rejected_b.extend(out.rejected);
            rep.hops.extend(out.hops);
        }
        if !progressed {
            break;
        }
    }
    rep.last_round_bytes = rep.bytes;
    rep
}

/// Sesje mesh `a` ↔ `b` aż do zbieżności: jeśli w sesji pojawiły się nowe zdarzenia, zaczyna się
/// kolejna runda od `Hello` (spec 03 §5, pkt 7). Najwyżej 6 rund.
pub fn mesh_sync(a: &mut SimDevice, b: &mut SimDevice) -> MeshReport {
    let mut total = MeshReport::default();
    for _ in 0..6 {
        let r = mesh_session(a, b);
        let changed = !r.accepted_a.is_empty() || !r.accepted_b.is_empty();
        total.rounds += 1;
        total.bytes += r.bytes;
        total.last_round_bytes = r.bytes;
        total.accepted_a.extend(r.accepted_a);
        total.accepted_b.extend(r.accepted_b);
        total.rejected_a.extend(r.rejected_a);
        total.rejected_b.extend(r.rejected_b);
        total.hops.extend(r.hops);
        if !changed {
            break;
        }
    }
    total
}

/// Zlicza odrzucenia po kodach (`Reject::code`), posortowane.
pub fn reject_codes(r: &[Reject]) -> Vec<&'static str> {
    let mut v: Vec<&'static str> = r.iter().map(|x| x.code()).collect();
    v.sort_unstable();
    v
}

