// Generuje typy Rust z proto/sztafeta.proto. Używa wbudowanego `protoc`
// (protoc-bin-vendored), więc systemowy protoc nie jest potrzebny.
use std::path::PathBuf;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let proto_dir = PathBuf::from("../../../proto");
    let proto = proto_dir.join("sztafeta.proto");
    println!("cargo:rerun-if-changed={}", proto.display());
    println!("cargo:rerun-if-changed=build.rs");

    let protoc = protoc_bin_vendored::protoc_bin_path()?;
    let mut config = prost_build::Config::new();
    config.protoc_executable(protoc);
    config.compile_protos(&[proto], &[proto_dir])?;
    Ok(())
}
