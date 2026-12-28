use std::{env, fs, path::PathBuf};

use serde_json::Value;

const CATALOG: &str = "../../sidechain-orchestrator/config/netcatalog/networks.json";

fn entry<'a>(networks: &'a [Value], id: &str) -> &'a Value {
    networks
        .iter()
        .find(|n| n["id"] == id)
        .unwrap_or_else(|| panic!("{CATALOG} has no {id} network"))
}

fn family(networks: &[Value], id: &str) -> &'static str {
    match entry(networks, id)["family"].as_str() {
        Some("ecash") => "Family::ECash",
        Some("bitcoin") => "Family::Bitcoin",
        other => panic!("{CATALOG}: network {id} has family {other:?}"),
    }
}

fn main() {
    println!("cargo:rerun-if-changed={CATALOG}");
    let text = fs::read_to_string(CATALOG).unwrap_or_else(|err| panic!("read {CATALOG}: {err}"));
    let catalog: Value =
        serde_json::from_str(&text).unwrap_or_else(|err| panic!("parse {CATALOG}: {err}"));
    let networks = catalog["networks"]
        .as_array()
        .unwrap_or_else(|| panic!("{CATALOG} has no networks list"));
    let ecash_lock_time = entry(networks, "ecash")["replay_lock_time"]
        .as_u64()
        .and_then(|v| u32::try_from(v).ok())
        .filter(|&v| v > 0 && v < 500_000_000)
        .unwrap_or_else(|| panic!("{CATALOG}: network ecash has no valid replay_lock_time"));
    let code = format!(
        "pub(crate) const SIGNET_FAMILY: Family = {};\n\
         pub(crate) const ECASH_FAMILY: Family = {};\n\
         pub(crate) const ECASH_REPLAY_LOCK_TIME: u32 = {ecash_lock_time};\n",
        family(networks, "signet"),
        family(networks, "ecash"),
    );
    let out = PathBuf::from(env::var("OUT_DIR").unwrap()).join("catalog.rs");
    fs::write(&out, code).unwrap_or_else(|err| panic!("write {}: {err}", out.display()));
}
