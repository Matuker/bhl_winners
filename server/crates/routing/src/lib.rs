//! sz-routing — graf drogowy, najkrótsza trasa, macierz czasów (spec 05 §7, spec 06).
//! Bez zależności od innych crate'ów workspace.
//!
//! Szkielet S1: same sygnatury (`todo!()`). Logikę wypełnia paczka R5.
#![allow(unused_variables, dead_code)] // stuby

use std::collections::HashSet;

/// Wczytany graf drogowy (format `.szg`).
#[derive(Debug, Clone)]
pub struct Graph;

/// Wynik wyznaczania trasy.
#[derive(Debug, Clone)]
pub struct Route {
    pub secs: u32,
    pub meters: u32,
    /// Identyfikatory odcinków w kolejności jazdy.
    pub edges: Vec<u32>,
    /// Linia trasy jako pary (lat, lon).
    pub line: Vec<(f64, f64)>,
}

impl Graph {
    pub fn load(bytes: &[u8]) -> anyhow::Result<Graph> {
        todo!()
    }
    /// Indeks najbliższego węzła.
    pub fn nearest_node(&self, lat: f64, lon: f64) -> u32 {
        todo!()
    }
    /// Identyfikator najbliższego odcinka.
    pub fn nearest_edge(&self, lat: f64, lon: f64) -> u32 {
        todo!()
    }
    /// Trasa z `from` do `to` (indeksy węzłów) z pominięciem odcinków z `blocked`.
    pub fn route(&self, from: u32, to: u32, blocked: &HashSet<u32>) -> Option<Route> {
        todo!()
    }
    /// Macierz czasów przejazdu w sekundach; `u32::MAX` = brak przejazdu.
    pub fn matrix(&self, nodes: &[u32], blocked: &HashSet<u32>) -> Vec<Vec<u32>> {
        todo!()
    }
}
