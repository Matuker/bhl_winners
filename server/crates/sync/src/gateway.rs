//! Synchronizacja telefon ↔ serwer (`POST /v1/sync`): strona serwera i strona klienta (spec 03 §5).

use sz_core::pb::{self, EventKey, HopReport, SignedEvent, SyncRequest, SyncResponse, Transport};
use sz_core::{AuthorId, Origin, Reject, Verified};

use crate::compress::{decode_batch_sized, pack_first, DICT_VERSION};
use crate::node::Node;
use crate::ranges::Have;
use crate::store::{wire_cost, Via};

/// Klucz kursora raportów przeskoków dla „rozmówcy” = serwer (klient nie zna jego `device`).
const SERVER_PEER: [u8; 8] = [0; 8];

fn arr8(b: &[u8]) -> [u8; 8] {
    <[u8; 8]>::try_from(b).unwrap_or([0; 8])
}

fn hash8(b: &[u8]) -> Option<[u8; 8]> {
    <[u8; 8]>::try_from(b).ok()
}

/// Najdłuższy prefiks listy mieszczący się w `max_bytes` (0 = cała lista).
///
/// Gdy lista nie jest pusta, zwraca co najmniej 1: pojedyncze zdarzenie większe niż `max_bytes`
/// i tak jest wysyłane, żeby każda runda robiła postęp (inaczej `more = true` bez paczki
/// zapętlałoby klienta w nieskończoność).
fn take_by_bytes(events: &[SignedEvent], max_bytes: usize) -> usize {
    if max_bytes == 0 {
        return events.len();
    }
    let mut used = 0;
    for (i, e) in events.iter().enumerate() {
        used += wire_cost(e);
        if used > max_bytes {
            return i.max(1);
        }
    }
    events.len()
}

fn keys_of(events: &[SignedEvent]) -> Vec<(AuthorId, u64)> {
    events.iter().filter_map(crate::event_key).collect()
}

/// Obsługa `POST /v1/sync` po stronie serwera (`Origin::Gateway`). Zwraca odpowiedź, nowe
/// zdarzenia i raporty przeskoków (przysłane przez klienta + raporty tego żądania i odpowiedzi).
///
/// * Zdarzenia z `batch` są weryfikowane i zapisywane (powtórzenie żądania niczego nie zmienia).
/// * Stan klienta: z `have`, albo z pamięci rozmówców po `hello.have_hash`, albo gdy równy
///   stanowi serwera. Gdy nieznany: `need_have = true` i brak paczki w odpowiedzi.
/// * Odpowiedź zawiera wyłącznie zakres mesh, do `hello.max_bytes` i ≤ 16 KB po kompresji;
///   `more` mówi, że zostało coś do wysłania.
/// * `have` serwera jest dołączane tylko gdy `hello.known_peer_hash` jest nieaktualny.
pub fn handle_sync(
    node: &mut Node,
    req: SyncRequest,
    now_ms: u64,
) -> (SyncResponse, Vec<Verified>, Vec<HopReport>) {
    let o = handle_sync_detailed(node, req, now_ms);
    (o.response, o.accepted, o.hops)
}

/// Wynik `handle_sync_detailed`.
#[derive(Debug)]
pub struct SyncOutcome {
    pub response: SyncResponse,
    pub accepted: Vec<Verified>,
    pub hops: Vec<HopReport>,
    /// Przyczyny odrzuceń zdarzeń z paczki (nieczytelna paczka = jedno `Malformed`).
    pub rejects: Vec<Reject>,
    /// Rozmiar paczki od klienta na łączu (po kompresji) i po rozpakowaniu.
    pub wire_bytes_in: usize,
    pub raw_bytes_in: usize,
}

/// Jak `handle_sync`, ale z przyczynami odrzuceń i rozmiarami przychodzącej paczki.
pub fn handle_sync_detailed(node: &mut Node, req: SyncRequest, now_ms: u64) -> SyncOutcome {
    let hello = req.hello.unwrap_or_default();
    let device = arr8(&hello.device);
    let mut accepted: Vec<Verified> = Vec::new();
    let mut rejects: Vec<Reject> = Vec::new();
    let (mut wire_bytes_in, mut raw_bytes_in) = (0usize, 0usize);
    let mut rejected = 0u32;
    let mut hops = req.hops;

    if let Some(b) = req.batch.as_ref().filter(|b| !b.data.is_empty()) {
        match decode_batch_sized(b) {
            Ok((events, raw)) => {
                wire_bytes_in = b.data.len();
                raw_bytes_in = raw;
                let mut sample = Vec::new();
                let mut rej_here = 0u32;
                for ev in events {
                    match node.ingest(ev, Via::Http, Origin::Gateway, now_ms) {
                        Ok(Some(v)) => {
                            if sample.len() < 3 {
                                sample.push(EventKey { author: v.author.to_vec(), seq: v.seq });
                            }
                            accepted.push(v);
                        }
                        Ok(None) => {}
                        Err(r) => {
                            rej_here += 1;
                            rejects.push(r);
                        }
                    }
                }
                rejected += rej_here;
                hops.push(HopReport {
                    from_device: device.to_vec(),
                    to_device: node.device.to_vec(),
                    from_label: hello.label.clone(),
                    to_label: node.label.clone(),
                    transport: Transport::Http as i32,
                    bytes: b.data.len() as u32,
                    events: accepted.len() as u32,
                    rejected: rej_here,
                    at_ms: now_ms,
                    sample,
                    raw_bytes: raw as u32,
                });
            }
            // Nieczytelna paczka: nie wiemy, ile w niej było zdarzeń; liczymy ją jako jedno odrzucenie.
            Err(_) => {
                rejected += 1;
                rejects.push(Reject::Malformed);
            }
        }
    }

    let server_have = node.store.have();
    let server_hash = server_have.hash();

    let client_have: Option<Have> = if let Some(h) = &req.have {
        Some(Have::from_proto(h))
    } else if hello.have_hash == server_hash {
        Some(server_have.clone())
    } else {
        hash8(&hello.have_hash).and_then(|h| node.store.recall_by_hash(h))
    };

    let mut resp = SyncResponse {
        have_hash: server_hash.to_vec(),
        have: None,
        batch: None,
        more: false,
        need_have: client_have.is_none(),
        rejected,
        server_ms: now_ms,
    };
    if hello.known_peer_hash != server_hash {
        resp.have = Some(server_have.to_proto());
    }

    if let Some(mut ch) = client_have {
        let all = node.store.missing_for(&ch, now_ms, 0);
        let n_limit = take_by_bytes(&all, hello.max_bytes as usize);
        let (batch, n) = pack_first(&all[..n_limit], hello.dict);
        resp.more = n < all.len();
        if n > 0 {
            for (a, s) in keys_of(&all[..n]) {
                ch.insert(a, s);
            }
            hops.push(HopReport {
                from_device: node.device.to_vec(),
                to_device: device.to_vec(),
                from_label: node.label.clone(),
                to_label: hello.label.clone(),
                transport: Transport::Http as i32,
                bytes: batch.data.len() as u32,
                events: n as u32,
                rejected: 0,
                at_ms: now_ms,
                sample: keys_of(&all[..n.min(3)])
                    .into_iter()
                    .map(|(a, s)| EventKey { author: a.to_vec(), seq: s })
                    .collect(),
                raw_bytes: crate::compress::event_list_bytes(&all[..n]).len() as u32,
            });
            resp.batch = Some(batch);
        }
        node.store.remember_peer(device, ch);
    }
    SyncOutcome { response: resp, accepted, hops, rejects, wire_bytes_in, raw_bytes_in }
}

/// Strona klienta (telefon-brama, symulator) synchronizacji z serwerem.
///
/// Pętla: `build_request` → wyślij → `apply_response`; powtarzaj, dopóki `apply_response`
/// zwraca `true` (najwyżej dwie rundy w typowym przypadku).
#[derive(Debug, Default)]
pub struct SyncClient {
    /// Limit bajtów odpowiedzi serwera (`Hello.max_bytes`, 0 = bez limitu).
    pub max_bytes: u32,
    /// Co (według mnie) ma serwer; `None` = nie wiem (pierwszy kontakt, restart serwera).
    server_have: Option<Have>,
    /// Zdarzenia wysłane i nieodrzucone w odpowiedzi; serwer ich nie potwierdził jeszcze pełnym `Have`.
    unconfirmed: Vec<(AuthorId, u64)>,
    /// Zdarzenia, które serwer przyjął w `Have`, a nie ma ich w odpowiedzi: nie ponawiamy.
    suspects: Have,
    /// Zdarzenia w ostatnio zbudowanym żądaniu.
    inflight: Vec<(AuthorId, u64)>,
    /// Skrót mojego stanu po ostatniej udanej synchronizacji.
    synced_hash: Option<[u8; 8]>,
    /// Serwer poprosił o `have` (`need_have`).
    force_have: bool,
}

impl SyncClient {
    pub fn new() -> SyncClient {
        SyncClient::default()
    }

    /// Buduje żądanie. Nie zmienia wiedzy o serwerze: gdy żądanie nie dojdzie, wystarczy
    /// zbudować następne. Raporty przeskoków przekazane w żądaniu uznajemy za dostarczone.
    pub fn build_request(&mut self, node: &mut Node, now_ms: u64) -> SyncRequest {
        let have = node.store.have();
        let my_hash = have.hash();
        let include_have = self.force_have || self.synced_hash != Some(my_hash);

        let mut batch = None;
        self.inflight.clear();
        if let Some(sh) = &self.server_have {
            let mut known = sh.clone();
            known.union(&self.suspects);
            let events = node.store.missing_for_server(&known, now_ms, 0);
            if !events.is_empty() {
                // Serwer jest zawsze w najnowszej wersji słownika (ta sama baza kodu).
                let (b, n) = pack_first(&events, DICT_VERSION);
                self.inflight = keys_of(&events[..n]);
                batch = Some(b);
            }
        }
        let known_peer_hash = self
            .server_have
            .as_ref()
            .map(|sh| {
                let mut est = sh.clone();
                for (a, s) in &self.inflight {
                    est.insert(*a, *s);
                }
                est.hash().to_vec()
            })
            .unwrap_or_default();

        let mut hops = node.store.hops_for_peer(SERVER_PEER);
        if hops.len() > crate::store::HOP_RING {
            hops.drain(..hops.len() - crate::store::HOP_RING);
        }
        SyncRequest {
            hello: Some(pb::Hello {
                proto: 1,
                device: node.device.to_vec(),
                label: node.label.clone(),
                max_bytes: self.max_bytes,
                have_hash: my_hash.to_vec(),
                known_peer_hash,
                dict: DICT_VERSION,
            }),
            have: include_have.then(|| have.to_proto()),
            batch,
            hops,
        }
    }

    /// Przetwarza odpowiedź: zapisuje zdarzenia z serwera (`Via::Server`, `Origin::Mesh`)
    /// i uaktualnia wiedzę o serwerze. Zwraca `true`, gdy potrzebna jest kolejna runda
    /// (serwer ma jeszcze coś dla mnie, poprosił o `have`, albo jemu czegoś brakuje).
    pub fn apply_response(&mut self, node: &mut Node, resp: SyncResponse, now_ms: u64) -> bool {
        self.force_have = resp.need_have;
        let mut again = resp.more || resp.need_have;

        let inflight = std::mem::take(&mut self.inflight);
        if let Some(h) = &resp.have {
            let sh = Have::from_proto(h);
            // Co wysłaliśmy, a serwer tego nie ma, choć miał szansę: nie ponawiamy.
            for (a, s) in self.unconfirmed.drain(..).chain(inflight) {
                if !sh.contains(&a, s) {
                    self.suspects.insert(a, s);
                }
            }
            self.server_have = Some(sh);
        } else if let Some(sh) = self.server_have.as_mut() {
            for (a, s) in &inflight {
                sh.insert(*a, *s);
            }
            self.unconfirmed.extend(inflight);
            if hash8(&resp.have_hash) != Some(sh.hash()) {
                // Serwer ma inny stan, niż zakładaliśmy: poprosimy o pełny `Have` w następnej rundzie.
                self.server_have = None;
                again = true;
            }
        }

        if let Some(b) = &resp.batch {
            if let Ok((events, _)) = decode_batch_sized(b) {
                for ev in events {
                    // Odrzucone zdarzenia są liczone przez `Node`/UI; tu nic z nimi nie robimy.
                    let _ = node.ingest(ev, Via::Server, Origin::Mesh, now_ms);
                }
            }
        }
        self.synced_hash = Some(node.store.have().hash());

        if !again {
            if let Some(sh) = &self.server_have {
                let mut known = sh.clone();
                known.union(&self.suspects);
                again = !node.store.missing_for_server(&known, now_ms, 0).is_empty();
            }
        }
        again
    }
}
