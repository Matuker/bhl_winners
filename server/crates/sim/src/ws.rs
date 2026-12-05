//! Minimalny klient WebSocket (`GET /api/ws`) — tylko do zbierania raportów przeskoków
//! (`{"t":"hop", ...}`), które serwer rozsyła w kolejności `at_ms` (spec 05 §4).
//! Odbiera ramki tekstowe, nie wysyła niczego poza uściskiem dłoni.

use std::io::{Read, Write};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use anyhow::{anyhow, bail, Result};
use serde::Deserialize;
use serde_json::Value;

use crate::http::Http;

/// Raport przeskoku w kształcie `Hop` z `web/src/api/types.ts`.
#[derive(Debug, Clone, Deserialize)]
pub struct WsHop {
    pub from_label: String,
    pub to_label: String,
    pub transport: String,
    pub bytes: u32,
    #[serde(default)]
    pub raw_bytes: u32,
    pub events: u32,
    #[serde(default)]
    pub rejected: u32,
    pub at_ms: u64,
}

/// Nasłuch WebSocket w osobnym wątku.
pub struct HopListener {
    hops: Arc<Mutex<Vec<WsHop>>>,
    stop: Arc<AtomicBool>,
}

fn read_full(s: &mut std::net::TcpStream, buf: &mut [u8], stop: &AtomicBool) -> Result<()> {
    let mut got = 0;
    while got < buf.len() {
        if stop.load(Ordering::Relaxed) {
            bail!("zatrzymano");
        }
        match s.read(&mut buf[got..]) {
            Ok(0) => bail!("połączenie zamknięte"),
            Ok(n) => got += n,
            Err(e) if matches!(e.kind(), std::io::ErrorKind::WouldBlock | std::io::ErrorKind::TimedOut) => continue,
            Err(e) => return Err(e.into()),
        }
    }
    Ok(())
}

impl HopListener {
    /// Łączy się z `/api/ws`. Błąd = WebSocket niedostępny (wołający oznacza krok jako niesprawdzony).
    pub fn start(http: &Http) -> Result<HopListener> {
        let mut s = http.connect()?;
        let req = format!(
            "GET /api/ws HTTP/1.1\r\nHost: {}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: c3ptLXNpbS13cy1rZXktMTY=\r\nSec-WebSocket-Version: 13\r\n\r\n",
            http.authority()
        );
        s.write_all(req.as_bytes())?;
        // Odpowiedź uzgadniania: czytamy bajt po bajcie do pustej linii (dalej idą ramki).
        let mut head = Vec::new();
        let mut b = [0u8; 1];
        while !head.ends_with(b"\r\n\r\n") {
            let n = s.read(&mut b)?;
            if n == 0 || head.len() > 8192 {
                bail!("niepełna odpowiedź uzgadniania WebSocket");
            }
            head.push(b[0]);
        }
        let first = String::from_utf8_lossy(&head).lines().next().unwrap_or_default().to_string();
        if !first.contains(" 101") {
            return Err(anyhow!("WebSocket: serwer odpowiedział „{first}” zamiast 101"));
        }
        s.set_read_timeout(Some(Duration::from_millis(300)))?;
        let hops = Arc::new(Mutex::new(Vec::new()));
        let stop = Arc::new(AtomicBool::new(false));
        let (h2, st2) = (hops.clone(), stop.clone());
        std::thread::spawn(move || {
            let mut msg: Vec<u8> = Vec::new();
            loop {
                let mut h = [0u8; 2];
                if read_full(&mut s, &mut h, &st2).is_err() {
                    return;
                }
                let (fin, op) = (h[0] & 0x80 != 0, h[0] & 0x0F);
                let masked = h[1] & 0x80 != 0;
                let mut len = (h[1] & 0x7F) as u64;
                if len == 126 {
                    let mut e = [0u8; 2];
                    if read_full(&mut s, &mut e, &st2).is_err() {
                        return;
                    }
                    len = u16::from_be_bytes(e) as u64;
                } else if len == 127 {
                    let mut e = [0u8; 8];
                    if read_full(&mut s, &mut e, &st2).is_err() {
                        return;
                    }
                    len = u64::from_be_bytes(e);
                }
                let mut mask = [0u8; 4];
                if masked && read_full(&mut s, &mut mask, &st2).is_err() {
                    return;
                }
                let mut payload = vec![0u8; len as usize];
                if read_full(&mut s, &mut payload, &st2).is_err() {
                    return;
                }
                if masked {
                    for (i, p) in payload.iter_mut().enumerate() {
                        *p ^= mask[i % 4];
                    }
                }
                match op {
                    0x8 => return,
                    0x1 | 0x0 => {
                        msg.extend_from_slice(&payload);
                        if fin {
                            if let Ok(v) = serde_json::from_slice::<Value>(&msg) {
                                if v.get("t").and_then(Value::as_str) == Some("hop") {
                                    if let Some(hop) = v.get("hop").and_then(|h| serde_json::from_value::<WsHop>(h.clone()).ok()) {
                                        h2.lock().expect("blokada raportów").push(hop);
                                    }
                                }
                            }
                            msg.clear();
                        }
                    }
                    _ => {}
                }
            }
        });
        Ok(HopListener { hops, stop })
    }

    /// Migawka zebranych dotąd raportów przeskoków (w kolejności odbioru).
    pub fn hops(&self) -> Vec<WsHop> {
        self.hops.lock().expect("blokada raportów").clone()
    }
}

impl Drop for HopListener {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
    }
}
