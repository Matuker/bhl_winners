//! Silna spójność grafu z uwzględnieniem jednokierunkowości.

use crate::szg::Graph;

impl Graph {
    /// Łuki skierowane (z, do): odcinek dwukierunkowy daje dwa łuki.
    fn arcs(&self) -> impl Iterator<Item = (u32, u32)> + '_ {
        self.edges.iter().flat_map(|e| {
            let back = if e.oneway() { None } else { Some((e.b, e.a)) };
            std::iter::once((e.a, e.b)).chain(back)
        })
    }

    /// Silnie spójne składowe (Kosaraju, iteracyjnie). Numer składowej dla każdego węzła.
    pub fn scc_ids(&self) -> Vec<usize> {
        let n = self.nodes.len();
        let csr = |rev: bool| {
            let mut start = vec![0usize; n + 1];
            let arcs: Vec<(u32, u32)> =
                self.arcs().map(|(a, b)| if rev { (b, a) } else { (a, b) }).collect();
            for &(a, _) in &arcs {
                start[a as usize + 1] += 1;
            }
            for i in 0..n {
                start[i + 1] += start[i];
            }
            let mut fill = start.clone();
            let mut to = vec![0u32; arcs.len()];
            for &(a, b) in &arcs {
                to[fill[a as usize]] = b;
                fill[a as usize] += 1;
            }
            (start, to)
        };
        let (fs, ft) = csr(false);
        let (rs, rt) = csr(true);
        // przebieg 1: kolejność zakończenia w grafie prostym
        let mut seen = vec![false; n];
        let mut order = Vec::with_capacity(n);
        for root in 0..n {
            if seen[root] {
                continue;
            }
            seen[root] = true;
            let mut stack = vec![(root, fs[root])];
            while let Some(top) = stack.last_mut() {
                let (u, i) = (top.0, top.1);
                if i < fs[u + 1] {
                    top.1 += 1;
                    let v = ft[i] as usize;
                    if !seen[v] {
                        seen[v] = true;
                        stack.push((v, fs[v]));
                    }
                } else {
                    order.push(u);
                    stack.pop();
                }
            }
        }
        // przebieg 2: graf odwrócony, w odwrotnej kolejności zakończenia
        let mut comp = vec![usize::MAX; n];
        let mut next = 0;
        for &root in order.iter().rev() {
            if comp[root] != usize::MAX {
                continue;
            }
            comp[root] = next;
            let mut stack = vec![root];
            while let Some(u) = stack.pop() {
                for &v in &rt[rs[u]..rs[u + 1]] {
                    if comp[v as usize] == usize::MAX {
                        comp[v as usize] = next;
                        stack.push(v as usize);
                    }
                }
            }
            next += 1;
        }
        comp
    }

    pub fn scc_count(&self) -> usize {
        self.scc_ids().iter().copied().max().map(|m| m + 1).unwrap_or(0)
    }

    /// (węzły bez wyjścia, węzły bez wejścia) w grafie skierowanym.
    pub fn dead_ends(&self) -> (usize, usize) {
        let mut out = vec![false; self.nodes.len()];
        let mut inn = vec![false; self.nodes.len()];
        for (a, b) in self.arcs() {
            out[a as usize] = true;
            inn[b as usize] = true;
        }
        (out.iter().filter(|x| !**x).count(), inn.iter().filter(|x| !**x).count())
    }
}

#[cfg(test)]
mod tests {
    use crate::szg::{Edge, Graph, Node, FLAG_ONEWAY};

    #[test]
    fn pulapka_jednokierunkowa() {
        // 0 <-> 1 <-> 2 dwukierunkowo, 2 -> 3 jednokierunkowo (3 to pułapka bez wyjścia)
        let n = |lat| Node { lat_e6: lat, lon_e6: 0 };
        let g = Graph {
            bbox: [0; 4],
            nodes: vec![n(0), n(1), n(2), n(3)],
            edges: vec![
                Edge { a: 0, b: 1, len_m: 1, speed_kmh: 50, flags: 0 },
                Edge { a: 1, b: 2, len_m: 1, speed_kmh: 50, flags: 0 },
                Edge { a: 2, b: 3, len_m: 1, speed_kmh: 50, flags: FLAG_ONEWAY },
            ],
        };
        assert_eq!(g.components(), 1); // słabo spójny
        assert_eq!(g.scc_count(), 2); // ale nie silnie
        assert_eq!(g.dead_ends(), (1, 0));
        let ids = g.scc_ids();
        assert_eq!(ids[0], ids[2]);
        assert_ne!(ids[2], ids[3]);
    }
}
