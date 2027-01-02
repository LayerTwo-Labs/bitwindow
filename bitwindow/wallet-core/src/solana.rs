use bitcoin::hashes::{Hash as _, HashEngine as _, Hmac, HmacEngine, sha512};
use curve25519_dalek::EdwardsPoint;
use zeroize::Zeroizing;

use crate::{Error, keys::Seed};

/// Account N of m/44'/501'/N'/0'. A wallet gets its sidechain keys from its own seed.
const ACCOUNT: u32 = 0;

const HARDENED: u32 = 1 << 31;

/// SLIP-10 ed25519 private key at the hardened `path` of `seed`.
fn slip10_ed25519(seed: &[u8], path: &[u32]) -> Zeroizing<[u8; 32]> {
    let mut engine = HmacEngine::<sha512::Hash>::new(b"ed25519 seed");
    engine.input(seed);
    let mut sum = Zeroizing::new(Hmac::<sha512::Hash>::from_engine(engine).to_byte_array());
    for index in path {
        let mut engine = HmacEngine::<sha512::Hash>::new(&sum[32..]);
        engine.input(&[0]);
        engine.input(&sum[..32]);
        engine.input(&(index | HARDENED).to_be_bytes());
        *sum = Hmac::<sha512::Hash>::from_engine(engine).to_byte_array();
    }
    let mut key = Zeroizing::new([0u8; 32]);
    key.copy_from_slice(&sum[..32]);
    key
}

/// Ed25519 public key of a 32-byte private key.
fn public_key(private: &[u8; 32]) -> [u8; 32] {
    let hash = Zeroizing::new(sha512::Hash::hash(private).to_byte_array());
    let mut scalar = Zeroizing::new([0u8; 32]);
    scalar.copy_from_slice(&hash[..32]);
    EdwardsPoint::mul_base_clamped(*scalar)
        .compress()
        .to_bytes()
}

fn address_at(seed: &[u8], account: u32) -> [u8; 32] {
    public_key(&slip10_ed25519(seed, &[44, 501, account, 0]))
}

/// 32-byte Solana address of `seed` at m/44'/501'/0'/0'.
pub fn address(seed: &Seed) -> [u8; 32] {
    address_at(seed.as_slice(), ACCOUNT)
}

/// Base58 text of a 32-byte Solana address.
pub fn address_text(address: &[u8]) -> Result<String, Error> {
    if address.len() != 32 {
        return Err(Error::SolanaAddressLength(address.len()));
    }
    Ok(bitcoin::base58::encode(address))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{b:02x}")).collect()
    }

    /// SLIP-10 test vector 1 for ed25519.
    #[test]
    fn slip10_matches_the_test_vector() {
        let seed: Vec<u8> = (0u8..16).collect();
        for (path, private, public) in [
            (
                &[][..],
                "2b4be7f19ee27bbf30c667b642d5f4aa69fd169872f8fc3059c08ebae2eb19e7",
                "a4b2856bfec510abab89753fac1ac0e1112364e7d250545963f135f2a33188ed",
            ),
            (
                &[0][..],
                "68e0fe46dfb67e368c75379acec591dad19df3cde26e63b93a8e704f1dade7a3",
                "8c8a13df77a28f3445213a0f432fde644acaa215fc72dcdf300d5efaa85d350c",
            ),
            (
                &[0, 1, 2, 2, 1_000_000_000][..],
                "8f94d394a8e8fd6b1bc2f3f49f5c47e385281d5c17e65324b0f62483e37e8793",
                "3c24da049451555d51a7014a37337aa4e12d41e485abccfa46b47dfb2af54b7a",
            ),
        ] {
            let key = slip10_ed25519(&seed, path);
            assert_eq!(hex(&*key), private);
            assert_eq!(hex(&public_key(&key)), public);
        }
    }

    /// The addresses that solana-keygen and Phantom give for this mnemonic.
    #[test]
    fn address_of_the_abandon_mnemonic() {
        let seed = crate::keys::seed_from_mnemonic(
            "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about",
            "",
        ).unwrap();
        assert_eq!(
            address_text(&address(&seed)).unwrap(),
            "HAgk14JpMQLgt6rVgv7cBQFJWFto5Dqxi472uT3DKpqk"
        );
        assert_eq!(
            address_text(&address_at(seed.as_slice(), 1)).unwrap(),
            "Hh8QwFUA6MtVu1qAoq12ucvFHNwCcVTV7hpWjeY1Hztb"
        );
    }

    #[test]
    fn address_text_refuses_a_short_address() {
        assert!(address_text(&[0; 31]).is_err());
    }
}
