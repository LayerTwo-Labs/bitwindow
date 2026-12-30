use bitcoin::{
    bip32::{ChildNumber, DerivationPath},
    hashes::{Hash as _, HashEngine as _, sha256},
    key::Keypair,
    secp256k1::{Message, Secp256k1},
};

use crate::{
    Error,
    keys::{Master, Seed},
};

/// BIP43 purpose of the CoinNews author key: the bytes "CN".
const PURPOSE: u32 = 0x434e;
const COMMENT_TAG: &[u8] = b"CoinNews/Comment";
const ITEM_ID_LEN: usize = 12;

/// m/17230'/0': one author key for each seed.
fn author_path() -> DerivationPath {
    DerivationPath::from(vec![
        ChildNumber::Hardened { index: PURPOSE },
        ChildNumber::Hardened { index: 0 },
    ])
}

/// The x-only author key and the BIP-340 signature of a comment.
pub struct CommentSig {
    pub author: [u8; 32],
    pub sig: [u8; 64],
}

/// `tagged_hash("CoinNews/Comment", parent ‖ tlvs)`.
pub fn comment_sig_hash(parent: &[u8; ITEM_ID_LEN], tlvs: &[u8]) -> [u8; 32] {
    let tag = sha256::Hash::hash(COMMENT_TAG);
    let mut engine = sha256::Hash::engine();
    engine.input(tag.as_byte_array());
    engine.input(tag.as_byte_array());
    engine.input(parent);
    engine.input(tlvs);
    sha256::Hash::from_engine(engine).to_byte_array()
}

/// Sign a comment on item `parent` whose TLV section is `tlvs`.
pub fn sign_comment(seed: &Seed, parent: &[u8], tlvs: &[u8]) -> Result<CommentSig, Error> {
    let parent: &[u8; ITEM_ID_LEN] = parent.try_into().map_err(|_| Error::HashLength {
        field: "parent",
        len: parent.len(),
    })?;
    let secp = Secp256k1::new();
    let key = Master::new(seed)?.derive(&secp, &author_path())?;
    let mut keypair = Keypair::from_secret_key(&secp, &key.0.private_key);
    let sig = secp.sign_schnorr_no_aux_rand(
        &Message::from_digest(comment_sig_hash(parent, tlvs)),
        &keypair,
    );
    let author = keypair.x_only_public_key().0.serialize();
    keypair.non_secure_erase();
    Ok(CommentSig {
        author,
        sig: *sig.as_ref(),
    })
}
