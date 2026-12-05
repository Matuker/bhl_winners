//! Sesja uzgadniania telefon ↔ telefon (spec 03 §5).

use sz_core::pb::{self, frame::Kind, HopReport, Transport};
use sz_core::{Origin, Reject, Verified};

use crate::compress::{decode_batch_sized, pack_all, DICT_VERSION};
use crate::node::Node;
use crate::ranges::Have;
use crate::store::Via;

/// Ramka sesji telefon ↔ telefon (proto `Frame`).
pub type Frame = pb::Frame;

/// Wynik przetworzenia ramki: ramki do odesłania, nowe zdarzenia, raporty przeskoków.
#[derive(Debug, Default)]
pub struct SessionOut {
    pub frames: Vec<Frame>,
    pub accepted: Vec<Verified>,
    pub rejected: Vec<Reject>,
    pub hops: Vec<HopReport>,
    pub done: bool,
}

/// Sesja uzgadniania (spec 03 §5). Jedna sesja = jeden kontakt; po zerwaniu zaczynamy nową
/// (`Session::default()` + `Session::start`). Stan między kontaktami (pamięć rozmówców,
/// raporty przeskoków) leży w magazynie węzła.
#[derive(Debug, Default)]
pub struct Session {
    peer_hello: Option<pb::Hello>,
    peer_device: [u8; 8],
    /// Co (według mojej wiedzy) ma rozmówca; rośnie o to, co od niego dostałem i do niego wysłałem.
    peer_have: Option<Have>,
    payload_sent: bool,
    sent_done: bool,
    got_done: bool,
}

fn arr8(b: &[u8]) -> [u8; 8] {
    <[u8; 8]>::try_from(b).unwrap_or([0; 8])
}

fn transport_of(via: Via) -> Transport {
    match via {
        Via::Http | Via::Server => Transport::Http,
        Via::Nearby => Transport::Nearby,
        Via::Lan => Transport::Lan,
        Via::Sim => Transport::Sim,
        Via::Local => Transport::Unspecified,
    }
}

impl Session {
    /// Pierwsza ramka (`Hello`). Rozmówca nie jest jeszcze znany, więc `known_peer_hash`
    /// dotyczy ostatniego rozmówcy z pamięci; przy pomyłce rozmówca po prostu wyśle `Have`.
    pub fn start(node: &Node) -> Frame {
        let known = node.store.last_peer().map(|(_, h)| h.hash());
        Self::hello(node, known, 0)
    }

    /// `Hello` dla znanego z góry rozmówcy (np. z odkrycia urządzeń) i z limitem `max_bytes`
    /// (0 = bez limitu) na to, co rozmówca może mi wysłać.
    pub fn start_for(node: &Node, peer_device: Option<[u8; 8]>, max_bytes: u32) -> Frame {
        let known = match peer_device {
            Some(d) => node.store.recall_peer(d),
            None => node.store.last_peer().map(|(_, h)| h),
        }
        .map(|h| h.hash());
        Self::hello(node, known, max_bytes)
    }

    fn hello(node: &Node, known: Option<[u8; 8]>, max_bytes: u32) -> Frame {
        Frame {
            kind: Some(Kind::Hello(pb::Hello {
                proto: 1,
                device: node.device.to_vec(),
                label: node.label.clone(),
                max_bytes,
                have_hash: node.store.mesh_have().hash().to_vec(),
                known_peer_hash: known.map(|h| h.to_vec()).unwrap_or_default(),
                dict: DICT_VERSION,
            })),
        }
    }

    pub fn is_done(&self) -> bool {
        self.sent_done && self.got_done
    }

    pub fn on_frame(&mut self, node: &mut Node, frame: Frame, via: Via, now_ms: u64) -> SessionOut {
        let mut out = SessionOut::default();
        match frame.kind {
            Some(Kind::Hello(h)) => self.on_hello(node, h, &mut out, now_ms),
            Some(Kind::Have(h)) => {
                let have = Have::from_proto(&h);
                if self.peer_have.is_none() {
                    self.peer_have = Some(have);
                    self.remember(node);
                    self.try_send(node, &mut out, now_ms);
                }
            }
            Some(Kind::Batch(b)) => self.on_batch(node, b, via, &mut out, now_ms),
            Some(Kind::Done(d)) => {
                self.got_done = true;
                node.store.push_hops(d.hops.clone(), Some(self.peer_device));
                out.hops.extend(d.hops);
            }
            None => {}
        }
        out.done = self.is_done();
        out
    }

    fn remember(&self, node: &mut Node) {
        if let (Some(_), Some(h)) = (&self.peer_hello, &self.peer_have) {
            node.store.remember_peer(self.peer_device, h.clone());
        }
    }

    fn on_hello(&mut self, node: &mut Node, h: pb::Hello, out: &mut SessionOut, now_ms: u64) {
        if self.peer_hello.is_some() {
            return;
        }
        self.peer_device = arr8(&h.device);
        let my_have = node.store.mesh_have();
        let my_hash = my_have.hash();
        let equal = h.have_hash == my_hash;
        let peer_knows_me = h.known_peer_hash == my_hash;
        let peer_hash = h.have_hash.clone();
        self.peer_hello = Some(h);

        if equal {
            // Stany identyczne: sama wymiana `Done`.
            self.peer_have = Some(my_have);
            self.remember(node);
            self.payload_sent = true;
            self.finish(node, 0, out);
            return;
        }
        if !peer_knows_me {
            out.frames.push(Frame { kind: Some(Kind::Have(my_have.to_proto())) });
        }
        // Skrót stanu rozmówcy może być mi znany z poprzedniego kontaktu (wtedy nie przyśle `Have`).
        if let Ok(hash) = <[u8; 8]>::try_from(peer_hash.as_slice()) {
            if let Some(known) = node.store.recall_by_hash(hash) {
                self.peer_have = Some(known);
            }
        }
        self.try_send(node, out, now_ms);
    }

    /// Gdy znam stan rozmówcy i jego `Hello`: wysyła brakujące zdarzenia i `Done`.
    fn try_send(&mut self, node: &mut Node, out: &mut SessionOut, now_ms: u64) {
        if self.payload_sent {
            return;
        }
        let (Some(h), Some(peer_have)) = (&self.peer_hello, &self.peer_have) else { return };
        let limit = h.max_bytes as usize;
        let peer_dict = h.dict;
        let events = node.store.missing_for(peer_have, now_ms, limit);
        let mut have = peer_have.clone();
        for ev in &events {
            if let Some((a, s)) = crate::event_key(ev) {
                have.insert(a, s);
            }
        }
        for b in pack_all(&events, peer_dict) {
            out.frames.push(Frame { kind: Some(Kind::Batch(b)) });
        }
        self.peer_have = Some(have);
        self.payload_sent = true;
        self.remember(node);
        self.finish(node, events.len() as u32, out);
    }

    fn finish(&mut self, node: &mut Node, sent: u32, out: &mut SessionOut) {
        let hops = node.store.hops_for_peer(self.peer_device);
        out.frames.push(Frame { kind: Some(Kind::Done(pb::Done { sent, hops })) });
        self.sent_done = true;
    }

    fn on_batch(&mut self, node: &mut Node, b: pb::Batch, via: Via, out: &mut SessionOut, now_ms: u64) {
        let (events, raw_bytes) = match decode_batch_sized(&b) {
            Ok(x) => x,
            Err(_) => {
                out.rejected.push(Reject::Malformed);
                return;
            }
        };
        let mut sample: Vec<pb::EventKey> = Vec::new();
        let mut accepted = 0u32;
        let mut rejected = 0u32;
        for ev in events {
            let key = crate::event_key(&ev);
            if let (Some((a, s)), Some(h)) = (key, self.peer_have.as_mut()) {
                h.insert(a, s);
            }
            match node.ingest(ev, via, Origin::Mesh, now_ms) {
                Ok(Some(v)) => {
                    accepted += 1;
                    if sample.len() < 3 {
                        sample.push(pb::EventKey { author: v.author.to_vec(), seq: v.seq });
                    }
                    out.accepted.push(v);
                }
                Ok(None) => {}
                Err(r) => {
                    rejected += 1;
                    out.rejected.push(r);
                }
            }
        }
        self.remember(node);
        let hop = HopReport {
            from_device: self.peer_device.to_vec(),
            to_device: node.device.to_vec(),
            from_label: self.peer_hello.as_ref().map(|h| h.label.clone()).unwrap_or_default(),
            to_label: node.label.clone(),
            transport: transport_of(via) as i32,
            bytes: b.data.len() as u32,
            events: accepted,
            rejected,
            at_ms: now_ms,
            sample,
            raw_bytes: raw_bytes as u32,
        };
        node.store.push_hops(vec![hop.clone()], None);
        out.hops.push(hop);
    }
}
