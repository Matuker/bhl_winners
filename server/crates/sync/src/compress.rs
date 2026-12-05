//! Kompresja `Batch`: raw DEFLATE (poziom 9), opcjonalnie ze wspólnym słownikiem
//! (preset dictionary), wybór najmniejszego wariantu (spec 03 §9).

use flate2::{Compress, Compression, Decompress, FlushCompress, FlushDecompress, Status};
use prost::Message;
use sz_core::pb::{Batch, Codec, EventList, SignedEvent};

/// Słownik kompresji w wersji 1 (`proto/dict-v1.bin`, do 8 KB), wbudowany w crate.
pub const DICT_V1: &[u8] = include_bytes!("../../../../proto/dict-v1.bin");
/// Najwyższa wersja słownika, którą ten kod zna (`Hello.dict`).
pub const DICT_VERSION: u32 = 1;
/// Limit rozmiaru `Batch.data` po kompresji (spec 03 §5).
pub const MAX_BATCH_BYTES: usize = 16 * 1024;
/// Zabezpieczenie przed bombą kompresyjną: tyle najwyżej wolno rozpakować.
pub const MAX_INFLATED_BYTES: usize = 4 * 1024 * 1024;

/// Słownik o danej wersji (`None` = nieznana).
pub fn dict_for(version: u32) -> Option<&'static [u8]> {
    match version {
        1 => Some(DICT_V1),
        _ => None,
    }
}

/// Raw DEFLATE (bez nagłówka zlib), poziom 9, z opcjonalnym słownikiem.
pub fn deflate_raw(data: &[u8], dict: Option<&[u8]>) -> anyhow::Result<Vec<u8>> {
    let mut c = Compress::new(Compression::best(), false);
    if let Some(d) = dict {
        c.set_dictionary(d)?;
    }
    let mut out = Vec::with_capacity(data.len() / 2 + 64);
    loop {
        let before_in = c.total_in() as usize;
        let before_out = out.len();
        out.reserve(256);
        let status = c.compress_vec(&data[before_in..], &mut out, FlushCompress::Finish)?;
        if status == Status::StreamEnd {
            return Ok(out);
        }
        if c.total_in() as usize == before_in && out.len() == before_out {
            anyhow::bail!("kompresja nie postępuje");
        }
    }
}

/// Odwrotność `deflate_raw`; ten sam słownik po obu stronach. Wynik ograniczony do
/// `MAX_INFLATED_BYTES`; uszkodzone lub obcięte dane dają błąd, nie pętlę.
pub fn inflate_raw(data: &[u8], dict: Option<&[u8]>) -> anyhow::Result<Vec<u8>> {
    let mut d = Decompress::new(false);
    if let Some(dict) = dict {
        d.set_dictionary(dict)?;
    }
    let mut out = Vec::with_capacity(data.len() * 3);
    loop {
        let before_in = d.total_in() as usize;
        let before_out = out.len();
        out.reserve(1024);
        let status = d.decompress_vec(&data[before_in..], &mut out, FlushDecompress::Finish)?;
        if status == Status::StreamEnd {
            return Ok(out);
        }
        if out.len() > MAX_INFLATED_BYTES {
            anyhow::bail!("rozpakowane dane przekraczają limit");
        }
        if d.total_in() as usize == before_in && out.len() == before_out {
            anyhow::bail!("dane DEFLATE uszkodzone lub obcięte");
        }
    }
}

/// Format zlib (RFC 1950) ze słownikiem wstępnym, poziom 9: nagłówek `78 xx` z bitem FDICT,
/// DICTID (Adler-32 słownika), dane DEFLATE, Adler-32 danych. Tak działa `DEFLATE_DICT`.
pub fn deflate_zlib_dict(data: &[u8], dict: &[u8]) -> anyhow::Result<Vec<u8>> {
    let mut c = Compress::new(Compression::best(), true);
    c.set_dictionary(dict)?;
    let mut out = Vec::with_capacity(data.len() / 2 + 64);
    loop {
        let before_in = c.total_in() as usize;
        let before_out = out.len();
        out.reserve(256);
        let status = c.compress_vec(&data[before_in..], &mut out, FlushCompress::Finish)?;
        if status == Status::StreamEnd {
            return Ok(out);
        }
        if c.total_in() as usize == before_in && out.len() == before_out {
            anyhow::bail!("kompresja nie postępuje");
        }
    }
}

/// Odwrotność `deflate_zlib_dict`. Strumień prosi o słownik (FDICT): podajemy `dict` po sygnale
/// „need dict”; DICTID niezgodny ze słownikiem kończy się błędem. Z limitem rozmiaru wyniku.
pub fn inflate_zlib_dict(data: &[u8], dict: &[u8]) -> anyhow::Result<Vec<u8>> {
    let mut d = Decompress::new(true);
    let mut out = Vec::with_capacity(data.len() * 3);
    let mut dict_set = false;
    loop {
        let before_in = d.total_in() as usize;
        let before_out = out.len();
        out.reserve(1024);
        match d.decompress_vec(&data[before_in..], &mut out, FlushDecompress::Finish) {
            Ok(Status::StreamEnd) => return Ok(out),
            Ok(_) => {}
            Err(e) if e.needs_dictionary().is_some() && !dict_set => {
                d.set_dictionary(dict)?;
                dict_set = true;
                continue;
            }
            Err(e) => return Err(e.into()),
        }
        if out.len() > MAX_INFLATED_BYTES {
            anyhow::bail!("rozpakowane dane przekraczają limit");
        }
        if d.total_in() as usize == before_in && out.len() == before_out {
            anyhow::bail!("dane zlib uszkodzone lub obcięte");
        }
    }
}

/// Zserializowany `EventList` (bajty przed kompresją).
pub fn event_list_bytes(events: &[SignedEvent]) -> Vec<u8> {
    EventList { events: events.to_vec() }.encode_to_vec()
}

/// Buduje `Batch` z gotowego `EventList`: wybiera NAJMNIEJSZY z wariantów RAW / DEFLATE /
/// DEFLATE_DICT (ten ostatni tylko gdy rozmówca zna słownik: `peer_dict >= DICT_VERSION`).
/// Przy remisie wygrywa prostszy wariant (RAW, potem DEFLATE).
pub fn encode_list(list: Vec<u8>, peer_dict: u32) -> Batch {
    let mut best_len = list.len();
    let mut best: Option<Batch> = None;
    if let Ok(z) = deflate_raw(&list, None) {
        if z.len() < best_len {
            best_len = z.len();
            best = Some(Batch { data: z, codec: Codec::Deflate as i32, dict: 0 });
        }
    }
    if peer_dict >= DICT_VERSION {
        if let Ok(z) = deflate_zlib_dict(&list, DICT_V1) {
            if z.len() < best_len {
                best = Some(Batch { data: z, codec: Codec::DeflateDict as i32, dict: DICT_VERSION });
            }
        }
    }
    best.unwrap_or(Batch { data: list, codec: Codec::Raw as i32, dict: 0 })
}

/// Paczka ze zdarzeń; `peer_dict` = `Hello.dict` rozmówcy (0 = nie zna słownika).
/// Nie dzieli na części: wynik może przekroczyć `MAX_BATCH_BYTES` (zob. `pack_first`).
pub fn encode_batch(events: &[SignedEvent], peer_dict: u32) -> Batch {
    encode_list(event_list_bytes(events), peer_dict)
}

/// Wariant wymuszony (wektory zgodności, pomiary): zawsze podany kodek.
pub fn encode_batch_with(events: &[SignedEvent], codec: Codec, dict: u32) -> anyhow::Result<Batch> {
    let list = event_list_bytes(events);
    Ok(match codec {
        Codec::Raw => Batch { data: list, codec: Codec::Raw as i32, dict: 0 },
        Codec::Deflate => Batch { data: deflate_raw(&list, None)?, codec: Codec::Deflate as i32, dict: 0 },
        Codec::DeflateDict => {
            let d = dict_for(dict).ok_or_else(|| anyhow::anyhow!("nieznana wersja słownika {dict}"))?;
            Batch { data: deflate_zlib_dict(&list, d)?, codec: Codec::DeflateDict as i32, dict }
        }
    })
}

/// Bajty `EventList` po rozpakowaniu paczki.
pub fn batch_list_bytes(b: &Batch) -> anyhow::Result<Vec<u8>> {
    let codec = Codec::try_from(b.codec).map_err(|_| anyhow::anyhow!("nieznany kodek {}", b.codec))?;
    match codec {
        Codec::Raw => Ok(b.data.clone()),
        Codec::Deflate => inflate_raw(&b.data, None),
        Codec::DeflateDict => {
            let d = dict_for(b.dict).ok_or_else(|| anyhow::anyhow!("nieznana wersja słownika {}", b.dict))?;
            inflate_zlib_dict(&b.data, d)
        }
    }
}

/// Rozpakowuje paczkę do zdarzeń.
pub fn decode_batch(b: &Batch) -> anyhow::Result<Vec<SignedEvent>> {
    Ok(decode_batch_sized(b)?.0)
}

/// Jak `decode_batch`, dodatkowo zwraca rozmiar `EventList` przed kompresją (`raw_bytes`).
pub fn decode_batch_sized(b: &Batch) -> anyhow::Result<(Vec<SignedEvent>, usize)> {
    let bytes = batch_list_bytes(b)?;
    let n = bytes.len();
    Ok((EventList::decode(bytes.as_slice())?.events, n))
}

/// Pakuje początek listy w jedną paczkę ≤ `MAX_BATCH_BYTES` po kompresji.
/// Zwraca paczkę i liczbę zużytych zdarzeń (co najmniej 1, gdy lista niepusta).
pub fn pack_first(events: &[SignedEvent], peer_dict: u32) -> (Batch, usize) {
    // Zaczynamy od porcji mieszczącej się surowo w ~64 KB i zmniejszamy do skutku.
    let mut n = 0usize;
    let mut raw = 0usize;
    for e in events {
        let cost = crate::store::wire_cost(e);
        if n > 0 && raw + cost > 64 * 1024 {
            break;
        }
        raw += cost;
        n += 1;
    }
    loop {
        let b = encode_batch(&events[..n], peer_dict);
        if b.data.len() <= MAX_BATCH_BYTES || n <= 1 {
            return (b, n);
        }
        n = (n * (MAX_BATCH_BYTES * 9 / 10) / b.data.len()).clamp(1, n - 1);
    }
}

/// Dzieli listę na paczki ≤ `MAX_BATCH_BYTES` po kompresji.
pub fn pack_all(events: &[SignedEvent], peer_dict: u32) -> Vec<Batch> {
    let mut out = Vec::new();
    let mut rest = events;
    while !rest.is_empty() {
        let (b, n) = pack_first(rest, peer_dict);
        out.push(b);
        rest = &rest[n..];
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const DICT: &[u8] = b"sztafeta.v1 KeyGrant SiteStatusSet NeedReported OrderSet Proposal \
        ProposalAnswer OrderProgress DeliveryConfirmed ObstructionObs Announcement PositionBeacon";

    fn sample() -> Vec<u8> {
        let mut v = Vec::new();
        for i in 0..8u8 {
            v.extend_from_slice(b"NeedReported OrderSet Proposal ProposalAnswer DeliveryConfirmed ");
            v.push(i);
        }
        v
    }

    #[test]
    fn raw_deflate_ze_slownikiem_round_trip() {
        let data = sample();
        let z = deflate_raw(&data, Some(DICT)).unwrap();
        assert_eq!(inflate_raw(&z, Some(DICT)).unwrap(), data);
        // Słownik realnie pomaga: bez niego wynik jest większy.
        let bez = deflate_raw(&data, None).unwrap();
        assert!(z.len() < bez.len(), "ze słownikiem {} B, bez {} B", z.len(), bez.len());
        assert_eq!(inflate_raw(&bez, None).unwrap(), data);
    }

    #[test]
    fn zly_slownik_nie_daje_poprawnych_danych() {
        let data = sample();
        let z = deflate_raw(&data, Some(DICT)).unwrap();
        let wynik = inflate_raw(&z, Some(b"inny slownik zupelnie"));
        assert!(wynik.map(|o| o != data).unwrap_or(true));
    }

    #[test]
    fn deflate_dict_to_zlib_z_fdict_i_dictid() {
        let data = sample();
        let z = deflate_zlib_dict(&data, DICT_V1).unwrap();
        // Dart polega na tym: CMF = 0x78 (deflate, okno 32 KB), FLG ma bit FDICT (0x20),
        // (CMF*256 + FLG) % 31 == 0, a DICTID = Adler-32 słownika (big endian).
        assert_eq!(z[0], 0x78);
        assert_eq!(z[1] & 0x20, 0x20);
        assert_eq!((u16::from(z[0]) * 256 + u16::from(z[1])) % 31, 0);
        let (mut a, mut b) = (1u32, 0u32);
        for &x in DICT_V1 {
            a = (a + u32::from(x)) % 65521;
            b = (b + a) % 65521;
        }
        assert_eq!(&z[2..6], &((b << 16) | a).to_be_bytes());
        assert_eq!(inflate_zlib_dict(&z, DICT_V1).unwrap(), data);
        assert!(inflate_zlib_dict(&z, b"inny slownik").is_err());
        assert!(inflate_zlib_dict(&z[..z.len() / 2], DICT_V1).is_err());
    }

    #[test]
    fn obciete_dane_daja_blad_a_nie_petle() {
        let z = deflate_raw(&sample(), None).unwrap();
        assert!(inflate_raw(&z[..z.len() / 2], None).is_err());
    }
}
