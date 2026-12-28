use bitcoin::{
    Amount, ScriptBuf, TxOut,
    hashes::{Hash as _, sha256},
    script::PushBytesBuf,
};

use crate::{
    Error,
    keys::Account,
    l1::{self, Built, Utxo},
    network::Network,
};

const OP_PUSH_BYTES_1: u8 = 0x01;
const OP_TRUE: u8 = 0x51;
pub const MAX_DESTINATION_LEN: usize = 80;

fn invalid(reason: impl Into<String>) -> Error {
    Error::DepositDestination {
        reason: reason.into(),
    }
}

/// BIP300 treasury script: `OP_DRIVECHAIN <slot> OP_TRUE`.
pub fn treasury_script(network: Network, slot: u8) -> ScriptBuf {
    ScriptBuf::from_bytes(vec![
        network.op_drivechain(),
        OP_PUSH_BYTES_1,
        slot,
        OP_TRUE,
    ])
}

fn check_destination(destination: &str) -> Result<(), Error> {
    if destination.is_empty() {
        return Err(invalid("deposit address is empty"));
    }
    if destination.len() > MAX_DESTINATION_LEN {
        return Err(invalid(format!(
            "deposit address is {} bytes, the limit is {MAX_DESTINATION_LEN}",
            destination.len()
        )));
    }
    if let Some(position) = destination
        .bytes()
        .position(|b| !(b.is_ascii_alphanumeric() || b == b'_'))
    {
        return Err(invalid(format!(
            "deposit address holds a character at position {position} that is not a letter, digit or '_'"
        )));
    }
    Ok(())
}

/// The bare address of an address, `s<slot>_<address>` or `s<slot>_<address>_<checksum>`.
pub fn destination(slot: u8, destination: &str) -> Result<String, Error> {
    check_destination(destination)?;
    if !destination.contains('_') {
        return Ok(destination.to_owned());
    }
    let parts: Vec<&str> = destination.split('_').collect();
    if parts.len() > 3 || !parts[0].starts_with('s') {
        return Err(invalid(
            "destination must be an address, s<slot>_<address>, or s<slot>_<address>_<checksum>",
        ));
    }
    let prefix_slot: u8 = parts[0][1..]
        .parse()
        .map_err(|_| invalid("destination slot must be a number 0-255"))?;
    if prefix_slot != slot {
        return Err(invalid(format!(
            "destination is for slot {prefix_slot}, the request is for slot {slot}"
        )));
    }
    let address = parts[1];
    if address.is_empty() {
        return Err(invalid("destination holds no address"));
    }
    if let Some(checksum) = parts.get(2) {
        let sum = sha256::Hash::hash(format!("s{slot}_{address}_").as_bytes());
        let want: String = sum.as_byte_array()[..3]
            .iter()
            .map(|b| format!("{b:02x}"))
            .collect();
        if checksum.to_ascii_lowercase() != want {
            return Err(invalid(format!(
                "destination checksum mismatch: got {checksum}, want {want}"
            )));
        }
    }
    Ok(address.to_owned())
}

/// Treasury output, then the OP_RETURN with the bare address.
pub fn outputs(
    network: Network,
    slot: u8,
    destination_text: &str,
    amount_sats: u64,
) -> Result<Vec<TxOut>, Error> {
    if amount_sats == 0 {
        return Err(Error::DepositAmount);
    }
    let address = destination(slot, destination_text)?;
    let data = PushBytesBuf::try_from(address.into_bytes())?;
    Ok(vec![
        TxOut {
            value: Amount::from_sat(amount_sats),
            script_pubkey: treasury_script(network, slot),
        },
        TxOut {
            value: Amount::ZERO,
            script_pubkey: ScriptBuf::new_op_return(data),
        },
    ])
}

pub fn build(
    account: &Account,
    utxos: &[Utxo],
    slot: u8,
    destination_text: &str,
    amount_sats: u64,
    fee_rate_sat_vb: f64,
    change_index: u32,
) -> Result<Built, Error> {
    let outputs = outputs(account.network, slot, destination_text, amount_sats)?;
    l1::build(account, utxos, outputs, fee_rate_sat_vb, change_index)
}
