//! Kompresja `Batch`: raw DEFLATE, opcjonalnie ze wspólnym słownikiem (preset dictionary).
//!
//! S1 dostarcza tylko cienkie funkcje i test dowodzący, że wybrana cecha `flate2`
//! (`zlib-rs`) udostępnia `Compress::set_dictionary` / `Decompress::set_dictionary`.
//! Wybór progu, słownik `dict-v1.bin` i zgodność z Dartem to paczka R2.

use flate2::{Compress, Compression, Decompress, FlushCompress, FlushDecompress, Status};

/// Raw DEFLATE (bez nagłówka zlib), z opcjonalnym słownikiem.
pub fn deflate_raw(data: &[u8], dict: Option<&[u8]>) -> anyhow::Result<Vec<u8>> {
    let mut c = Compress::new(Compression::best(), false);
    if let Some(d) = dict {
        c.set_dictionary(d)?;
    }
    let mut out = Vec::with_capacity(data.len() / 2 + 64);
    loop {
        let before_in = c.total_in() as usize;
        out.reserve(256);
        let status = c.compress_vec(&data[before_in..], &mut out, FlushCompress::Finish)?;
        if status == Status::StreamEnd {
            return Ok(out);
        }
    }
}

/// Odwrotność `deflate_raw`; ten sam słownik po obu stronach.
pub fn inflate_raw(data: &[u8], dict: Option<&[u8]>) -> anyhow::Result<Vec<u8>> {
    let mut d = Decompress::new(false);
    if let Some(dict) = dict {
        d.set_dictionary(dict)?;
    }
    let mut out = Vec::with_capacity(data.len() * 3);
    loop {
        let before_in = d.total_in() as usize;
        out.reserve(1024);
        let status = d.decompress_vec(&data[before_in..], &mut out, FlushDecompress::Finish)?;
        if status == Status::StreamEnd {
            return Ok(out);
        }
    }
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
}
