// Konwersje enumów proto (liczby) <-> enumy kontraktu (contracts/models.dart).
import '../contracts/models.dart';
import '../core/store.dart' as st;
import '../gen/sztafeta.pb.dart' as pb;

Product? productFromPb(int v) => switch (v) {
      1 => Product.water,
      2 => Product.food,
      3 => Product.meds,
      4 => Product.fuel,
      5 => Product.blankets,
      6 => Product.generator,
      _ => null,
    };

pb.Product productToPb(Product p) => pb.Product.valueOf(switch (p) {
      Product.water => 1,
      Product.food => 2,
      Product.meds => 3,
      Product.fuel => 4,
      Product.blankets => 5,
      Product.generator => 6,
    })!;

SiteKind? siteKindFromPb(int v) => switch (v) {
      1 => SiteKind.hospital,
      2 => SiteKind.aidPoint,
      3 => SiteKind.shelter,
      4 => SiteKind.waterPoint,
      5 => SiteKind.warehouse,
      _ => null,
    };

Availability? availFromPb(int v) => switch (v) {
      1 => Availability.open,
      2 => Availability.limited,
      3 => Availability.full,
      4 => Availability.closed,
      _ => null,
    };

pb.Availability availToPb(Availability a) => pb.Availability.valueOf(switch (a) {
      Availability.open => 1,
      Availability.limited => 2,
      Availability.full => 3,
      Availability.closed => 4,
    })!;

ObstructionKind obstructionKindFromPb(int v) => switch (v) {
      2 => ObstructionKind.flooded,
      3 => ObstructionKind.bridgeOut,
      4 => ObstructionKind.accident,
      5 => ObstructionKind.debris,
      _ => ObstructionKind.blocked,
    };

pb.ObstructionKind obstructionKindToPb(ObstructionKind k) => pb.ObstructionKind.valueOf(switch (k) {
      ObstructionKind.blocked => 1,
      ObstructionKind.flooded => 2,
      ObstructionKind.bridgeOut => 3,
      ObstructionKind.accident => 4,
      ObstructionKind.debris => 5,
    })!;

pb.Stage stageToPb(Stage s) => pb.Stage.valueOf(switch (s) {
      Stage.pickedUp => 1,
      Stage.delivered => 2,
      Stage.failed => 3,
    })!;

/// Droga zdarzenia w magazynie -> droga w kontrakcie (`http` to brama serwera).
Via viaFromStore(st.Via v) => switch (v) {
      st.Via.local => Via.local,
      st.Via.server => Via.server,
      st.Via.nearby => Via.nearby,
      st.Via.lan => Via.lan,
      st.Via.sim => Via.sim,
      st.Via.http => Via.server,
    };

/// Współrzędna z `sint32` w jednostkach 1e-5 stopnia.
double fromE5(int v) => v / 1e5;

int toE5(double v) => (v * 1e5).round();
