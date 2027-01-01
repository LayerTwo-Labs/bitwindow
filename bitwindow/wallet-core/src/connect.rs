use base64::{Engine as _, engine::general_purpose::STANDARD};
use bitcoin::{
    Amount, EcdsaSighashType, OutPoint, ScriptBuf, Sequence, Transaction, TxIn, TxOut, Txid,
    Witness,
    absolute::LockTime,
    bip32::{ChildNumber, DerivationPath},
    consensus::serialize,
    ecdsa,
    hashes::{Hash as _, HashEngine as _, sha256},
    key::Keypair,
    opcodes::all::OP_RETURN,
    script::Builder,
    secp256k1::{Message, PublicKey, Secp256k1, SecretKey},
    sighash::SighashCache,
    transaction::Version,
};
use zeroize::Zeroizing;

use crate::{
    Error, bitnames,
    keys::{Account, Master, Seed, account_path},
    thunder, truthcoin,
};

/// SLIP-13 purpose.
const SLIP13_PURPOSE: u32 = 13;
/// SLIP-13 index of each site key. A sidechain uses its slot, 0 to 255.
const IDENTITY_INDEX: u32 = 0;
/// SLIP-13 index of each L1 payment account.
const L1_INDEX: u32 = 256;
const SIGN_IN_TAG: &[u8] = b"BitWindow/connect/sign-in";
const BIP322_TAG: &[u8] = b"BIP0322-signed-message";
/// Prefix of a BIP322 "simple" signature.
const BIP322_SIMPLE_PREFIX: &str = "smp";

/// `SHA-256(SHA-256(tag) ‖ SHA-256(tag) ‖ data)`, the BIP340 tagged hash.
fn tagged_hash(tag: &[u8], data: &[u8]) -> [u8; 32] {
    let tag = sha256::Hash::hash(tag);
    let mut engine = sha256::Hash::engine();
    engine.input(tag.as_byte_array());
    engine.input(tag.as_byte_array());
    engine.input(data);
    sha256::Hash::from_engine(engine).to_byte_array()
}

/// The SLIP-13 path `m/13'/a'/b'/c'/d'` of identity `uri` and `index`.
pub fn site_key_path(uri: &str, index: u32) -> DerivationPath {
    let mut engine = sha256::Hash::engine();
    engine.input(&index.to_le_bytes());
    engine.input(uri.as_bytes());
    let hash = sha256::Hash::from_engine(engine).to_byte_array();
    let mut path = vec![ChildNumber::Hardened {
        index: SLIP13_PURPOSE,
    }];
    for part in hash[..16].chunks_exact(4) {
        let number = u32::from_le_bytes([part[0], part[1], part[2], part[3]]);
        path.push(ChildNumber::Hardened {
            index: number & 0x7fff_ffff,
        });
    }
    DerivationPath::from(path)
}

/// The secp256k1 key pair of the site at `origin`, at SLIP-13 index 0.
fn site_keypair(seed: &Seed, origin: &str) -> Result<Keypair, Error> {
    let secp = Secp256k1::new();
    let key = Master::new(seed)?.derive(&secp, &site_key_path(origin, IDENTITY_INDEX))?;
    Ok(Keypair::from_secret_key(&secp, &key.0.private_key))
}

/// The x-only public site key of `origin`.
pub fn site_identity_key(seed: &Seed, origin: &str) -> Result<[u8; 32], Error> {
    let mut keypair = site_keypair(seed, origin)?;
    let key = keypair.x_only_public_key().0.serialize();
    keypair.non_secure_erase();
    Ok(key)
}

/// The path of the L1 account of the site at `origin`.
pub fn site_l1_path(origin: &str) -> DerivationPath {
    site_key_path(origin, L1_INDEX)
}

/// The path of L1 payment address `index` of the site at `origin`.
pub fn site_l1_address_path(origin: &str, index: u32) -> Result<DerivationPath, Error> {
    Ok(site_l1_path(origin).extend([
        ChildNumber::Normal { index: 0 },
        ChildNumber::from_normal_idx(index)?,
    ]))
}

/// The L1 account of the site at `origin`. `seed` must be the seed of `wallet`.
pub fn site_account_from_seed(
    wallet: &Account,
    seed: &Seed,
    origin: &str,
) -> Result<Account, Error> {
    let secp = Secp256k1::new();
    let master = Master::new(seed)?;
    if !wallet.matches_master(&secp, &master)? {
        return Err(Error::SeedMismatch);
    }
    Account::from_master_path(&secp, &master, wallet.network, site_l1_path(origin))
}

/// The L1 account of the site at `origin`, from its `[fingerprint/path]xpub`.
pub fn site_account(wallet: &Account, origin: &str, site_xpub: &str) -> Result<Account, Error> {
    wallet.site(site_xpub, &site_l1_path(origin))
}

/// The sidechain slot `slot`, from 0 to 255.
pub fn sidechain_slot(slot: u32) -> Result<u8, Error> {
    u8::try_from(slot).map_err(|_| Error::SidechainSlot(slot))
}

/// The secret root of the keys of the site at `origin` on the sidechain at `slot`.
pub fn site_sidechain_root(
    seed: &Seed,
    origin: &str,
    slot: u8,
) -> Result<Zeroizing<[u8; 32]>, Error> {
    let secp = Secp256k1::new();
    let key = Master::new(seed)?.derive(&secp, &site_key_path(origin, slot.into()))?;
    Ok(Zeroizing::new(key.0.private_key.secret_bytes()))
}

/// The secret root that signs for coin `input` of the site at `origin`. The coin must have a slot.
pub fn site_coin_root(
    seed: &Seed,
    origin: &str,
    slot: Option<u32>,
    input: usize,
) -> Result<Zeroizing<[u8; 32]>, Error> {
    let slot = slot.ok_or(Error::SiteSlotMissing { input })?;
    site_sidechain_root(seed, origin, sidechain_slot(slot)?)
}

/// Addresses `start..start + count` of the site at `origin` on `chain`, a sidechain at `slot`.
pub fn sidechain_addresses(
    seed: &Seed,
    origin: &str,
    start: u32,
    count: u32,
    slot: u32,
    chain: &str,
) -> Result<Vec<[u8; 20]>, Error> {
    let address: fn(&[u8], u32) -> Result<[u8; 20], Error> = match chain {
        "thunder" => |root, index| Ok(thunder::root_address(root, index)?.0),
        "bitnames" => |root, index| Ok(bitnames::root_address(root, index)?.0),
        "truthcoin" => |root, index| Ok(truthcoin::root_address(root, index)?.0),
        _ => return Err(Error::SiteChain(chain.to_owned())),
    };
    let end = start.checked_add(count).ok_or(Error::AddressRange)?;
    let root = site_sidechain_root(seed, origin, sidechain_slot(slot)?)?;
    (start..end)
        .map(|index| address(root.as_slice(), index))
        .collect()
}

/// `tagged_hash("BitWindow/connect/sign-in", text)`.
pub fn sign_in_hash(text: &str) -> [u8; 32] {
    tagged_hash(SIGN_IN_TAG, text.as_bytes())
}

/// The BIP340 signature of sign-in `text` by the site key of `origin`.
pub fn sign_in(seed: &Seed, origin: &str, text: &str) -> Result<[u8; 64], Error> {
    let secp = Secp256k1::new();
    let mut keypair = site_keypair(seed, origin)?;
    let sig = secp.sign_schnorr_no_aux_rand(&Message::from_digest(sign_in_hash(text)), &keypair);
    keypair.non_secure_erase();
    Ok(*sig.as_ref())
}

/// The BIP322 message hash of `message`.
pub fn bip322_message_hash(message: &[u8]) -> [u8; 32] {
    tagged_hash(BIP322_TAG, message)
}

/// The BIP322 `to_spend` transaction of `message` and `script_pubkey`.
pub fn bip322_to_spend(script_pubkey: &ScriptBuf, message: &[u8]) -> Transaction {
    let script_sig = Builder::new()
        .push_int(0)
        .push_slice(bip322_message_hash(message))
        .into_script();
    Transaction {
        version: Version(0),
        lock_time: LockTime::ZERO,
        input: vec![TxIn {
            previous_output: OutPoint {
                txid: Txid::all_zeros(),
                vout: 0xffff_ffff,
            },
            script_sig,
            sequence: Sequence(0),
            witness: Witness::new(),
        }],
        output: vec![TxOut {
            value: Amount::ZERO,
            script_pubkey: script_pubkey.clone(),
        }],
    }
}

/// The BIP322 `to_sign` transaction that spends `to_spend`, with `witness`.
pub fn bip322_to_sign(to_spend: &Transaction, witness: Witness) -> Transaction {
    Transaction {
        version: Version(0),
        lock_time: LockTime::ZERO,
        input: vec![TxIn {
            previous_output: OutPoint {
                txid: to_spend.compute_txid(),
                vout: 0,
            },
            script_sig: ScriptBuf::new(),
            sequence: Sequence(0),
            witness,
        }],
        output: vec![TxOut {
            value: Amount::ZERO,
            script_pubkey: Builder::new().push_opcode(OP_RETURN).into_script(),
        }],
    }
}

/// The BIP143 sighash of the P2WPKH `to_sign` input of `message` for `public_key`.
pub fn bip322_p2wpkh_sighash(public_key: &PublicKey, message: &[u8]) -> Result<Message, Error> {
    let compressed = bitcoin::CompressedPublicKey(*public_key);
    let script_pubkey = ScriptBuf::new_p2wpkh(&compressed.wpubkey_hash());
    let to_spend = bip322_to_spend(&script_pubkey, message);
    let to_sign = bip322_to_sign(&to_spend, Witness::new());
    let sighash = SighashCache::new(&to_sign)
        .p2wpkh_signature_hash(0, &script_pubkey, Amount::ZERO, EcdsaSighashType::All)
        .map_err(|_| Error::Bip322Sighash)?;
    Ok(Message::from_digest(sighash.to_byte_array()))
}

/// The BIP322 "simple" signature of `message` by the P2WPKH key `secret`.
pub fn bip322_sign_p2wpkh(secret: &SecretKey, message: &[u8]) -> Result<String, Error> {
    let secp = Secp256k1::new();
    let public_key = secret.public_key(&secp);
    let sighash = bip322_p2wpkh_sighash(&public_key, message)?;
    let signature = ecdsa::Signature {
        signature: secp.sign_ecdsa(&sighash, secret),
        sighash_type: EcdsaSighashType::All,
    };
    let witness = Witness::p2wpkh(&signature, &public_key);
    Ok(format!(
        "{BIP322_SIMPLE_PREFIX}{}",
        STANDARD.encode(serialize(&witness))
    ))
}

/// The BIP322 "simple" signature of `message` by the L1 address at `change`/`index`.
pub fn bip322_sign(
    account: &Account,
    seed: &Seed,
    change: bool,
    index: u32,
    message: &str,
) -> Result<String, Error> {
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
    bip322_sign_address(seed, &path, &account.address(change, index)?, message)
}

/// The BIP322 "simple" signature of `message` by L1 payment address `index` of the site at `origin`.
pub fn bip322_sign_site(
    wallet: &Account,
    seed: &Seed,
    origin: &str,
    index: u32,
    message: &str,
) -> Result<String, Error> {
    let account = site_account_from_seed(wallet, seed, origin)?;
    bip322_sign_address(
        seed,
        &site_l1_address_path(origin, index)?,
        &account.address(false, index)?,
        message,
    )
}

fn bip322_sign_address(
    seed: &Seed,
    path: &DerivationPath,
    address: &bitcoin::Address,
    message: &str,
) -> Result<String, Error> {
    let secp = Secp256k1::new();
    let key = Master::new(seed)?.derive(&secp, path)?;
    let public_key = bitcoin::CompressedPublicKey(key.0.private_key.public_key(&secp));
    if address.script_pubkey() != ScriptBuf::new_p2wpkh(&public_key.wpubkey_hash()) {
        return Err(Error::SeedMismatch);
    }
    bip322_sign_p2wpkh(&key.0.private_key, message.as_bytes())
}
