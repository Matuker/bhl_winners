// Własność: powłoka serwera (paczka R6). Tabela próśb o rolę (spec 05 §9): w SQLite, obok dziennika,
// ale poza nim — prośba nie jest zdarzeniem i nie podróżuje meshem.

// Część publicznego API jest przeznaczona dla paczki R7 i nie jest jeszcze używana.

use std::path::Path;

use rusqlite::{params, Connection, OptionalExtension};
use sha2::{Digest, Sha256};
use sz_domain::dto;

/// Prośba urządzenia o nadanie roli.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EnrollmentRow {
    pub code: String,
    pub pubkey: [u8; 32],
    pub label: String,
    pub requested_at_ms: u64,
}

impl EnrollmentRow {
    /// Autor, jakim będzie urządzenie po nadaniu: SHA-256(klucz publiczny)[0..8] jako hex.
    pub fn author_hex(&self) -> String {
        hex::encode(author_of(&self.pubkey))
    }

    pub fn to_dto(&self) -> dto::Enrollment {
        dto::Enrollment {
            code: self.code.clone(),
            label: self.label.clone(),
            author: self.author_hex(),
            requested_at_ms: self.requested_at_ms,
        }
    }
}

pub fn author_of(pubkey: &[u8; 32]) -> [u8; 8] {
    let h = Sha256::digest(pubkey);
    let mut a = [0u8; 8];
    a.copy_from_slice(&h[..8]);
    a
}

/// Kod do przepisania z ekranu urządzenia, np. `7F3A-91C2` (4 bajty skrótu klucza publicznego).
pub fn code_of(pubkey: &[u8; 32]) -> String {
    let h = Sha256::digest(pubkey);
    let s = hex::encode_upper(&h[..4]);
    format!("{}-{}", &s[..4], &s[4..])
}

pub struct EnrollStore {
    conn: Connection,
}

pub enum AddOutcome {
    /// Nowa prośba albo ponowna prośba tego samego klucza (idempotentnie).
    Ok(EnrollmentRow),
    /// Ten sam kod, ale inny klucz.
    CodeTaken,
}

impl EnrollStore {
    pub fn open(db_path: &Path) -> anyhow::Result<EnrollStore> {
        let conn = Connection::open(db_path)?;
        conn.busy_timeout(std::time::Duration::from_secs(5))?;
        conn.execute_batch(
            "CREATE TABLE IF NOT EXISTS enrollments (
                code TEXT PRIMARY KEY,
                pubkey BLOB NOT NULL,
                label TEXT NOT NULL,
                requested_at_ms INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS id_floors (kind TEXT PRIMARY KEY, floor INTEGER NOT NULL);",
        )?;
        Ok(EnrollStore { conn })
    }

    /// Najwyższe numery zleceń, ofert i propozycji wydane przed ostatnim `demo/reset`.
    /// Reset czyści dziennik, ale numery nie mogą wrócić do 1: telefony i przywrócone zdarzenia
    /// urządzeń prawdziwych nadal odwołują się do starych numerów.
    pub fn id_floors(&self) -> anyhow::Result<(u32, u32, u32)> {
        let get = |kind: &str| -> anyhow::Result<u32> {
            let v: Option<i64> = self
                .conn
                .query_row("SELECT floor FROM id_floors WHERE kind = ?1", params![kind], |r| r.get(0))
                .optional()?;
            Ok(v.unwrap_or(0) as u32)
        };
        Ok((get("order")?, get("offer")?, get("proposal")?))
    }

    pub fn set_id_floors(&mut self, order: u32, offer: u32, proposal: u32) -> anyhow::Result<()> {
        for (kind, floor) in [("order", order), ("offer", offer), ("proposal", proposal)] {
            self.conn.execute(
                "INSERT OR REPLACE INTO id_floors (kind, floor) VALUES (?1, ?2)",
                params![kind, i64::from(floor)],
            )?;
        }
        Ok(())
    }

    /// Tymczasowy zbiór w pamięci (na czas podmiany pliku dziennika).
    pub fn open_in_memory() -> anyhow::Result<EnrollStore> {
        let conn = Connection::open_in_memory()?;
        conn.execute_batch(
            "CREATE TABLE IF NOT EXISTS enrollments (
                code TEXT PRIMARY KEY, pubkey BLOB NOT NULL, label TEXT NOT NULL, requested_at_ms INTEGER NOT NULL
            );
            CREATE TABLE IF NOT EXISTS id_floors (kind TEXT PRIMARY KEY, floor INTEGER NOT NULL);",
        )?;
        Ok(EnrollStore { conn })
    }

    pub fn add(&mut self, pubkey: [u8; 32], label: &str, now_ms: u64) -> anyhow::Result<AddOutcome> {
        let code = code_of(&pubkey);
        if let Some(existing) = self.get(&code)? {
            return Ok(if existing.pubkey == pubkey { AddOutcome::Ok(existing) } else { AddOutcome::CodeTaken });
        }
        self.conn.execute(
            "INSERT INTO enrollments (code, pubkey, label, requested_at_ms) VALUES (?1, ?2, ?3, ?4)",
            params![code, pubkey.as_slice(), label, now_ms as i64],
        )?;
        Ok(AddOutcome::Ok(EnrollmentRow { code, pubkey, label: label.to_string(), requested_at_ms: now_ms }))
    }

    /// Wstawia prośbę w niezmienionej postaci (przywrócenie po `demo/reset`).
    pub fn restore(&mut self, row: &EnrollmentRow) -> anyhow::Result<()> {
        self.conn.execute(
            "INSERT OR REPLACE INTO enrollments (code, pubkey, label, requested_at_ms) VALUES (?1, ?2, ?3, ?4)",
            params![row.code, row.pubkey.as_slice(), row.label, row.requested_at_ms as i64],
        )?;
        Ok(())
    }

    pub fn get(&self, code: &str) -> anyhow::Result<Option<EnrollmentRow>> {
        let row = self
            .conn
            .query_row(
                "SELECT code, pubkey, label, requested_at_ms FROM enrollments WHERE code = ?1",
                params![code],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, Vec<u8>>(1)?, r.get::<_, String>(2)?, r.get::<_, i64>(3)?)),
            )
            .optional()?;
        Ok(row.and_then(|(code, pk, label, at)| {
            let pubkey: [u8; 32] = pk.try_into().ok()?;
            Some(EnrollmentRow { code, pubkey, label, requested_at_ms: at as u64 })
        }))
    }

    /// Prośby w kolejności zgłoszenia.
    pub fn list(&self) -> anyhow::Result<Vec<EnrollmentRow>> {
        let mut st = self
            .conn
            .prepare("SELECT code FROM enrollments ORDER BY requested_at_ms, code")?;
        let codes: Vec<String> = st.query_map([], |r| r.get(0))?.collect::<Result<_, _>>()?;
        let mut out = Vec::new();
        for c in codes {
            if let Some(r) = self.get(&c)? {
                out.push(r);
            }
        }
        Ok(out)
    }

    /// Usuwa prośbę i zwraca ją (nadanie albo odrzucenie).
    pub fn take(&mut self, code: &str) -> anyhow::Result<Option<EnrollmentRow>> {
        let row = self.get(code)?;
        if row.is_some() {
            self.conn.execute("DELETE FROM enrollments WHERE code = ?1", params![code])?;
        }
        Ok(row)
    }

    pub fn clear(&mut self) -> anyhow::Result<()> {
        self.conn.execute("DELETE FROM enrollments", [])?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kod_ma_ksztalt_xxxx_xxxx() {
        let c = code_of(&[7u8; 32]);
        assert_eq!(c.len(), 9);
        assert_eq!(&c[4..5], "-");
    }

    #[test]
    fn prosba_jest_idempotentna_i_usuwalna() {
        let dir = std::env::temp_dir().join(format!("sz-enroll-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let mut s = EnrollStore::open(&dir.join("e.db")).unwrap();
        let AddOutcome::Ok(a) = s.add([1u8; 32], "Telefon", 10).unwrap() else { panic!() };
        let AddOutcome::Ok(b) = s.add([1u8; 32], "Telefon", 99).unwrap() else { panic!() };
        assert_eq!(a, b);
        assert_eq!(s.list().unwrap().len(), 1);
        assert_eq!(s.take(&a.code).unwrap(), Some(a));
        assert!(s.list().unwrap().is_empty());
        drop(s);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
