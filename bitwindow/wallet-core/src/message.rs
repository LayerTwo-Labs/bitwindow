use base64::{Engine as _, engine::general_purpose::STANDARD};
use bitcoin::{
    bip32::{ChildNumber, DerivationPath},
    hashes::Hash as _,
    secp256k1::{Message, Secp256k1},
    sign_message::signed_msg_hash,
};

use crate::{
    Error,
    keys::{Account, Master, Seed, account_path},
};

/// BIP137 header base of a P2WPKH signature.
const HEADER_NATIVE_SEGWIT: u8 = 39;

/// BIP137 signature, in base64, of `message` by the L1 address at `change`/`index`.
pub fn sign(
    account: &Account,
    seed: &Seed,
    change: bool,
    index: u32,
    message: &str,
) -> Result<String, Error> {
    let secp = Secp256k1::new();
    let master = Master::new(seed)?;
    let path: DerivationPath = account_path(account.network)
        .into_iter()
        .copied()
        .chain([
            ChildNumber::Normal {
                index: u32::from(change),
            },
            ChildNumber::from_normal_idx(index)?,
        ])
        .collect::<Vec<_>>()
        .into();
    let key = master.derive(&secp, &path)?;
    let public_key = bitcoin::CompressedPublicKey(key.0.private_key.public_key(&secp));
    let address = bitcoin::Address::p2wpkh(&public_key, account.network.bitcoin());
    if address != account.address(change, index)? {
        return Err(Error::SeedMismatch);
    }
    let hash = signed_msg_hash(message);
    let signature = secp.sign_ecdsa_recoverable(
        &Message::from_digest(hash.to_byte_array()),
        &key.0.private_key,
    );
    let (recovery_id, compact) = signature.serialize_compact();
    let mut encoded = [0u8; 65];
    encoded[0] = HEADER_NATIVE_SEGWIT + recovery_id.to_i32() as u8;
    encoded[1..].copy_from_slice(&compact);
    Ok(STANDARD.encode(encoded))
}
