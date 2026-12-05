//! Lekki klient HTTP/1.1 (tylko `http://`, bez TLS, bez zewnętrznych zależności).
//!
//! Jedno żądanie = jedno połączenie (`Connection: close`). Obsługuje `Content-Length`
//! i `Transfer-Encoding: chunked`. Nie prosi o kompresję odpowiedzi.

use std::io::{Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::time::Duration;

use anyhow::{anyhow, bail, Context, Result};

/// Odpowiedź HTTP.
#[derive(Debug, Clone)]
pub struct Response {
    pub status: u16,
    pub body: Vec<u8>,
}

/// Adres serwera `http://host:port`.
#[derive(Debug, Clone)]
pub struct Http {
    pub host: String,
    pub port: u16,
    pub timeout: Duration,
}

impl Http {
    /// Parsuje adres typu `http://127.0.0.1:8080` (ukośnik na końcu jest dozwolony).
    pub fn new(url: &str) -> Result<Http> {
        let rest = url
            .strip_prefix("http://")
            .ok_or_else(|| anyhow!("adres serwera musi zaczynać się od http:// (bez TLS): {url}"))?;
        let hostport = rest.split('/').next().unwrap_or(rest);
        let (host, port) = match hostport.rsplit_once(':') {
            Some((h, p)) => (h.to_string(), p.parse::<u16>().with_context(|| format!("zły port w adresie {url}"))?),
            None => (hostport.to_string(), 80),
        };
        if host.is_empty() {
            bail!("pusty host w adresie {url}");
        }
        Ok(Http { host, port, timeout: Duration::from_secs(15) })
    }

    pub fn authority(&self) -> String {
        format!("{}:{}", self.host, self.port)
    }

    pub(crate) fn connect(&self) -> Result<TcpStream> {
        let addrs = (self.host.as_str(), self.port)
            .to_socket_addrs()
            .with_context(|| format!("nie można rozwiązać adresu {}", self.authority()))?;
        let mut last = None;
        for a in addrs {
            match TcpStream::connect_timeout(&a, self.timeout) {
                Ok(s) => {
                    s.set_read_timeout(Some(self.timeout))?;
                    s.set_write_timeout(Some(self.timeout))?;
                    let _ = s.set_nodelay(true);
                    return Ok(s);
                }
                Err(e) => last = Some(e),
            }
        }
        Err(anyhow!(
            "nie można połączyć się z {}: {}",
            self.authority(),
            last.map(|e| e.to_string()).unwrap_or_else(|| "brak adresów".into())
        ))
    }

    /// Wysyła żądanie i czyta całą odpowiedź.
    pub fn request(&self, method: &str, path: &str, headers: &[(&str, &str)], body: &[u8]) -> Result<Response> {
        let mut s = self.connect()?;
        let mut head = format!("{method} {path} HTTP/1.1\r\nHost: {}\r\nConnection: close\r\n", self.authority());
        for (k, v) in headers {
            head.push_str(&format!("{k}: {v}\r\n"));
        }
        if !body.is_empty() || method == "POST" || method == "PUT" {
            head.push_str(&format!("Content-Length: {}\r\n", body.len()));
        }
        head.push_str("\r\n");
        s.write_all(head.as_bytes())?;
        s.write_all(body)?;
        s.flush()?;
        let mut raw = Vec::new();
        s.read_to_end(&mut raw).with_context(|| format!("odczyt odpowiedzi na {method} {path}"))?;
        parse_response(&raw)
    }

    pub fn get(&self, path: &str) -> Result<Response> {
        self.request("GET", path, &[], &[])
    }
}

fn find(hay: &[u8], needle: &[u8]) -> Option<usize> {
    hay.windows(needle.len()).position(|w| w == needle)
}

/// Rozbiera surową odpowiedź HTTP/1.1.
pub fn parse_response(raw: &[u8]) -> Result<Response> {
    let split = find(raw, b"\r\n\r\n").ok_or_else(|| anyhow!("niepełna odpowiedź HTTP ({} B)", raw.len()))?;
    let head = std::str::from_utf8(&raw[..split]).context("nagłówki HTTP nie są UTF-8")?;
    let mut lines = head.split("\r\n");
    let status_line = lines.next().unwrap_or_default();
    let status: u16 = status_line
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .ok_or_else(|| anyhow!("zła linia statusu: {status_line}"))?;
    let mut chunked = false;
    let mut length: Option<usize> = None;
    for l in lines {
        if let Some((k, v)) = l.split_once(':') {
            let (k, v) = (k.trim().to_ascii_lowercase(), v.trim());
            if k == "transfer-encoding" && v.to_ascii_lowercase().contains("chunked") {
                chunked = true;
            } else if k == "content-length" {
                length = v.parse().ok();
            }
        }
    }
    let rest = &raw[split + 4..];
    let body = if chunked {
        dechunk(rest)?
    } else if let Some(n) = length {
        if rest.len() < n {
            bail!("ucięte ciało odpowiedzi: {} z {} B", rest.len(), n);
        }
        rest[..n].to_vec()
    } else {
        rest.to_vec()
    };
    Ok(Response { status, body })
}

fn dechunk(mut data: &[u8]) -> Result<Vec<u8>> {
    let mut out = Vec::new();
    loop {
        let eol = find(data, b"\r\n").ok_or_else(|| anyhow!("zły chunk: brak końca linii rozmiaru"))?;
        let size_str = std::str::from_utf8(&data[..eol])?.split(';').next().unwrap_or("").trim();
        let size = usize::from_str_radix(size_str, 16).with_context(|| format!("zły rozmiar chunka: {size_str:?}"))?;
        data = &data[eol + 2..];
        if size == 0 {
            return Ok(out);
        }
        if data.len() < size + 2 {
            bail!("ucięty chunk");
        }
        out.extend_from_slice(&data[..size]);
        data = &data[size + 2..];
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn adres_z_portem_i_bez() {
        let h = Http::new("http://127.0.0.1:8080/").unwrap();
        assert_eq!((h.host.as_str(), h.port), ("127.0.0.1", 8080));
        assert_eq!(Http::new("http://serwer").unwrap().port, 80);
        assert!(Http::new("https://x").is_err());
    }

    #[test]
    fn odpowiedz_z_dlugoscia_i_chunkowana() {
        let r = parse_response(b"HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\nabcXX").unwrap();
        assert_eq!((r.status, r.body.as_slice()), (200, &b"abc"[..]));
        let r = parse_response(b"HTTP/1.1 403 Forbidden\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nab\r\n3\r\ncde\r\n0\r\n\r\n").unwrap();
        assert_eq!((r.status, r.body.as_slice()), (403, &b"abcde"[..]));
        assert!(parse_response(b"HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\nab").is_err());
    }
}
