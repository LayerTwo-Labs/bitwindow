use std::collections::HashSet;

use bitcoin::{
    Amount, ScriptBuf, Transaction, TxOut,
    consensus::deserialize,
    hashes::{Hash as _, sha256},
    opcodes::all::OP_RETURN,
    script::{Instruction, PushBytesBuf},
};
use serde::{Deserialize, Serialize};

use crate::{
    Error,
    keys::Account,
    l1::{self, Built, Utxo},
};

const OP_NOP5: u8 = 0xb4;
const OP_NOP8: u8 = 0xb7;
const OP_PUSH_BYTES_1: u8 = 0x01;
const OP_TRUE: u8 = 0x51;
pub const MAX_DESTINATION_LEN: usize = 80;

fn invalid(reason: impl Into<String>) -> Error {
    Error::DepositDestination {
        reason: reason.into(),
    }
}

/// The opcode that the node reads as OP_DRIVECHAIN: OP_NOP5 on a Bitcoin build, OP_NOP8 on an eCash build.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TreasuryOpcode {
    Nop5,
    Nop8,
}

impl TreasuryOpcode {
    fn from_byte(byte: u8) -> Option<Self> {
        match byte {
            OP_NOP5 => Some(Self::Nop5),
            OP_NOP8 => Some(Self::Nop8),
            _ => None,
        }
    }

    pub fn byte(self) -> u8 {
        match self {
            Self::Nop5 => OP_NOP5,
            Self::Nop8 => OP_NOP8,
        }
    }
}

/// A BIP300 treasury script: `OP_DRIVECHAIN <slot> OP_TRUE`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Treasury {
    pub opcode: TreasuryOpcode,
    pub slot: u8,
}

/// The current treasury output (CTIP) of a sidechain.
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Ctip {
    /// Internal byte order.
    #[serde(with = "serde_bytes")]
    pub txid: Vec<u8>,
    pub vout: u32,
    /// The raw transaction `txid`.
    #[serde(with = "serde_bytes")]
    pub raw: Vec<u8>,
}

impl Treasury {
    /// None for a script that is not a treasury script.
    pub fn parse(script: &[u8]) -> Option<Self> {
        match *script {
            [code, OP_PUSH_BYTES_1, slot, OP_TRUE] => Some(Self {
                opcode: TreasuryOpcode::from_byte(code)?,
                slot,
            }),
            _ => None,
        }
    }

    /// The treasury of sidechain `slot`, read off its CTIP. A new deposit must use the same opcode.
    pub fn from_ctip(slot: u8, ctip: &Ctip) -> Result<Self, Error> {
        let tx: Transaction = deserialize(&ctip.raw)?;
        if tx.compute_txid().as_byte_array()[..] != ctip.txid[..] {
            return Err(Error::CtipTxid);
        }
        let output = tx.output.get(ctip.vout as usize).ok_or(Error::CtipVout {
            vout: ctip.vout,
            outputs: tx.output.len(),
        })?;
        let treasury = Self::parse(output.script_pubkey.as_bytes()).ok_or(Error::CtipScript)?;
        if treasury.slot != slot {
            return Err(Error::CtipSlot {
                want: slot,
                got: treasury.slot,
            });
        }
        Ok(treasury)
    }

    pub fn script(self) -> ScriptBuf {
        ScriptBuf::from_bytes(vec![
            self.opcode.byte(),
            OP_PUSH_BYTES_1,
            self.slot,
            OP_TRUE,
        ])
    }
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
    treasury: Treasury,
    destination_text: &str,
    amount_sats: u64,
) -> Result<Vec<TxOut>, Error> {
    if amount_sats == 0 {
        return Err(Error::DepositAmount);
    }
    let address = destination(treasury.slot, destination_text)?;
    let data = PushBytesBuf::try_from(address.into_bytes())?;
    Ok(vec![
        TxOut {
            value: Amount::from_sat(amount_sats),
            script_pubkey: treasury.script(),
        },
        TxOut {
            value: Amount::ZERO,
            script_pubkey: ScriptBuf::new_op_return(data),
        },
    ])
}

/// A deposit that a send pays.
#[derive(Clone, Copy, Debug)]
pub struct Deposit<'a> {
    pub treasury: Treasury,
    pub destination: &'a str,
    pub amount_sats: u64,
}

/// Pay each deposit, then `recipients`, then an OP_RETURN with `op_return` data if it is set. Change comes last.
pub fn build_send(
    account: &Account,
    utxos: &[Utxo],
    deposits: &[Deposit],
    recipients: &[l1::Recipient],
    fee_rate_sat_vb: f64,
    change_index: u32,
    op_return: Option<&[u8]>,
) -> Result<Built, Error> {
    if deposits.is_empty() && recipients.is_empty() {
        return Err(Error::NoRecipients);
    }
    let mut slots = HashSet::new();
    let mut tx_outputs = Vec::new();
    for deposit in deposits {
        if !slots.insert(deposit.treasury.slot) {
            return Err(Error::DepositSlotTwice {
                slot: deposit.treasury.slot,
            });
        }
        tx_outputs.extend(outputs(
            deposit.treasury,
            deposit.destination,
            deposit.amount_sats,
        )?);
    }
    tx_outputs.extend(l1::recipient_outputs(account.network, recipients)?);
    if let Some(data) = op_return {
        tx_outputs.push(l1::op_return_output(data)?);
    }
    l1::build(
        account,
        utxos,
        tx_outputs,
        l1::Fee::RateSatVb(fee_rate_sat_vb),
        change_index,
    )
}

/// A BIP300 deposit read off a raw transaction.
#[derive(Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Parsed {
    pub slot: u8,
    pub destination: String,
    pub amount_sats: u64,
}

/// The deposit of a raw transaction: its treasury output and the OP_RETURN address. None for any other transaction.
pub fn parse(raw: &[u8]) -> Result<Option<Parsed>, Error> {
    let tx: Transaction = deserialize(raw)?;
    let Some((treasury, value)) = tx
        .output
        .iter()
        .find_map(|o| Some((Treasury::parse(o.script_pubkey.as_bytes())?, o.value)))
    else {
        return Ok(None);
    };
    let destination = tx.output.iter().find_map(|o| {
        let mut ins = o.script_pubkey.instructions();
        match (ins.next(), ins.next(), ins.next()) {
            (
                Some(Ok(Instruction::Op(OP_RETURN))),
                Some(Ok(Instruction::PushBytes(data))),
                None,
            ) => String::from_utf8(data.as_bytes().to_vec()).ok(),
            _ => None,
        }
    });
    Ok(destination.map(|destination| Parsed {
        slot: treasury.slot,
        destination,
        amount_sats: value.to_sat(),
    }))
}
