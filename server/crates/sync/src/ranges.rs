//! Zakresy „co mam”: `RangeSet`, `Have`, skrót stanu (spec 03 §5).

use std::collections::BTreeMap;

use prost::Message;
use sha2::{Digest, Sha256};
use sz_core::pb;
use sz_core::AuthorId;

/// Zbiór numerów `seq` jako zakresy domknięte, rosnąco, rozłączne i niesąsiadujące.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct RangeSet {
    ranges: Vec<(u64, u64)>,
}

impl RangeSet {
    pub fn insert(&mut self, seq: u64) {
        self.insert_range(seq, seq);
    }

    /// Wstawia `[lo, hi]` włącznie i skleja sąsiadów. `lo > hi` jest ignorowane.
    pub fn insert_range(&mut self, lo: u64, hi: u64) {
        if lo > hi {
            return;
        }
        // Pierwszy zakres, który może się stykać z [lo, hi]: jego `hi' + 1 >= lo`.
        let start = self.ranges.partition_point(|&(_, h)| h.saturating_add(1) < lo);
        let mut new_lo = lo;
        let mut new_hi = hi;
        let mut end = start;
        while end < self.ranges.len() && self.ranges[end].0 <= hi.saturating_add(1) {
            new_lo = new_lo.min(self.ranges[end].0);
            new_hi = new_hi.max(self.ranges[end].1);
            end += 1;
        }
        self.ranges.splice(start..end, std::iter::once((new_lo, new_hi)));
    }

    pub fn contains(&self, seq: u64) -> bool {
        let i = self.ranges.partition_point(|&(_, h)| h < seq);
        i < self.ranges.len() && self.ranges[i].0 <= seq
    }

    /// Pary `[od, do]` włącznie, rosnąco (kształt `AuthorRanges.ranges`).
    pub fn to_pairs(&self) -> Vec<(u64, u64)> {
        self.ranges.clone()
    }

    /// Normalizuje dowolne pary (kolejność, nakładanie, styk). Pary z `od > do` są pomijane.
    /// Złożoność O(n log n): jedno sortowanie i jedno scalenie (bez wstawiania z przesuwaniem).
    pub fn from_pairs(pairs: &[(u64, u64)]) -> RangeSet {
        let mut sorted: Vec<(u64, u64)> = pairs.iter().copied().filter(|&(lo, hi)| lo <= hi).collect();
        sorted.sort_unstable();
        let mut ranges: Vec<(u64, u64)> = Vec::new();
        for (lo, hi) in sorted {
            match ranges.last_mut() {
                // Nakłada się lub sąsiaduje z poprzednim (`lo <= last.hi + 1`).
                Some(last) if lo <= last.1.saturating_add(1) => last.1 = last.1.max(hi),
                _ => ranges.push((lo, hi)),
            }
        }
        RangeSet { ranges }
    }

    pub fn is_empty(&self) -> bool {
        self.ranges.is_empty()
    }

    /// Największy numer w zbiorze.
    pub fn max(&self) -> Option<u64> {
        self.ranges.last().map(|r| r.1)
    }

    /// Liczba numerów w zbiorze.
    pub fn len(&self) -> u64 {
        self.ranges.iter().map(|&(l, h)| h - l + 1).sum()
    }

    pub fn union(&mut self, other: &RangeSet) {
        if other.ranges.len() <= 4 {
            for &(l, h) in &other.ranges {
                self.insert_range(l, h);
            }
        } else {
            // Duży zbiór: jedno scalenie zamiast wielu wstawień z przesuwaniem.
            let mut all = std::mem::take(&mut self.ranges);
            all.extend_from_slice(&other.ranges);
            self.ranges = RangeSet::from_pairs(&all).ranges;
        }
    }

    /// Numery z `self`, których nie ma w `other`.
    pub fn difference(&self, other: &RangeSet) -> RangeSet {
        let mut out = RangeSet::default();
        for &(l, h) in &self.ranges {
            let mut cur = l;
            let mut done = false;
            let i = other.ranges.partition_point(|&(_, oh)| oh < l);
            for &(ol, oh) in &other.ranges[i..] {
                if ol > h {
                    break;
                }
                if ol > cur {
                    out.ranges.push((cur, ol - 1));
                }
                if oh >= h {
                    done = true;
                    break;
                }
                cur = oh + 1;
            }
            if !done {
                out.ranges.push((cur, h));
            }
        }
        out
    }
}

/// „Co mam”: zakresy `seq` na autora (autorzy rosnąco dzięki `BTreeMap`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Have(pub BTreeMap<AuthorId, RangeSet>);

impl Have {
    pub fn to_proto(&self) -> pb::Have {
        pb::Have {
            authors: self
                .0
                .iter()
                .filter(|(_, r)| !r.is_empty())
                .map(|(a, r)| pb::AuthorRanges {
                    author: a.to_vec(),
                    ranges: r.to_pairs().into_iter().flat_map(|(l, h)| [l, h]).collect(),
                })
                .collect(),
        }
    }

    /// Dane z sieci są niezaufane: autorzy o złej długości i nieparzyste końcówki są pomijane.
    pub fn from_proto(p: &pb::Have) -> Have {
        // Najpierw zbieramy pary per autor (ten sam autor może wystąpić wielokrotnie), potem
        // jednorazowo normalizujemy: koszt O(n log n) zamiast kwadratowego.
        let mut collected: BTreeMap<AuthorId, Vec<(u64, u64)>> = BTreeMap::new();
        for a in &p.authors {
            let Ok(id) = <AuthorId>::try_from(a.author.as_slice()) else { continue };
            collected.entry(id).or_default().extend(a.ranges.chunks_exact(2).map(|c| (c[0], c[1])));
        }
        let mut h = Have::default();
        for (id, pairs) in collected {
            let r = RangeSet::from_pairs(&pairs);
            if !r.is_empty() {
                h.0.insert(id, r);
            }
        }
        h
    }

    /// `SHA-256(zserializowany Have)[0..8]`.
    pub fn hash(&self) -> [u8; 8] {
        let bytes = self.to_proto().encode_to_vec();
        let d = Sha256::digest(&bytes);
        let mut out = [0u8; 8];
        out.copy_from_slice(&d[..8]);
        out
    }

    pub fn insert(&mut self, author: AuthorId, seq: u64) {
        self.0.entry(author).or_default().insert(seq);
    }

    pub fn contains(&self, author: &AuthorId, seq: u64) -> bool {
        self.0.get(author).is_some_and(|r| r.contains(seq))
    }

    pub fn union(&mut self, other: &Have) {
        for (a, r) in &other.0 {
            self.0.entry(*a).or_default().union(r);
        }
    }

    /// Numery, które ma `self`, a nie ma `other`.
    pub fn difference(&self, other: &Have) -> Have {
        let mut out = Have::default();
        for (a, r) in &self.0 {
            let d = match other.0.get(a) {
                Some(o) => r.difference(o),
                None => r.clone(),
            };
            if !d.is_empty() {
                out.0.insert(*a, d);
            }
        }
        out
    }

    pub fn is_empty(&self) -> bool {
        self.0.values().all(|r| r.is_empty())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wstawianie_skleja_i_zachowuje_dziury() {
        let mut r = RangeSet::default();
        for s in [5, 1, 3, 2, 9, 4, 10] {
            r.insert(s);
        }
        assert_eq!(r.to_pairs(), vec![(1, 5), (9, 10)]);
        assert!(r.contains(3) && !r.contains(6) && r.contains(10) && !r.contains(11));
    }

    #[test]
    fn roznica_zakresow() {
        let a = RangeSet::from_pairs(&[(1, 10), (20, 30)]);
        let b = RangeSet::from_pairs(&[(3, 4), (8, 22)]);
        assert_eq!(a.difference(&b).to_pairs(), vec![(1, 2), (5, 7), (23, 30)]);
        assert_eq!(b.difference(&a).to_pairs(), vec![(11, 19)]);
    }

    #[test]
    fn have_proto_round_trip_i_skrot() {
        let mut h = Have::default();
        h.insert([2; 8], 1);
        h.insert([1; 8], 1);
        h.insert([1; 8], 2);
        let p = h.to_proto();
        assert_eq!(p.authors[0].author, vec![1; 8]);
        assert_eq!(p.authors[0].ranges, vec![1, 2]);
        assert_eq!(Have::from_proto(&p), h);
        assert_ne!(h.hash(), Have::default().hash());
    }
}
