use bitcoin::hashes::{Hash as _, HashEngine as _, Hmac, HmacEngine, sha512};
use curve25519_dalek::{EdwardsPoint, Scalar, scalar::clamp_integer};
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

/// Ed25519 signature of RFC 8032 by a 32-byte private key.
fn sign_with(private: &[u8; 32], message: &[u8]) -> [u8; 64] {
    let hash = Zeroizing::new(sha512::Hash::hash(private).to_byte_array());
    let mut low = Zeroizing::new([0u8; 32]);
    low.copy_from_slice(&hash[..32]);
    let secret = Scalar::from_bytes_mod_order(clamp_integer(*low));
    let public = EdwardsPoint::mul_base(&secret).compress().to_bytes();

    let mut engine = sha512::Hash::engine();
    engine.input(&hash[32..]);
    engine.input(message);
    let nonce =
        Scalar::from_bytes_mod_order_wide(&sha512::Hash::from_engine(engine).to_byte_array());
    let commitment = EdwardsPoint::mul_base(&nonce).compress().to_bytes();

    let mut engine = sha512::Hash::engine();
    engine.input(&commitment);
    engine.input(&public);
    engine.input(message);
    let challenge =
        Scalar::from_bytes_mod_order_wide(&sha512::Hash::from_engine(engine).to_byte_array());

    let mut signature = [0u8; 64];
    signature[..32].copy_from_slice(&commitment);
    signature[32..].copy_from_slice((nonce + challenge * secret).as_bytes());
    signature
}

fn key_at(seed: &[u8], account: u32) -> Zeroizing<[u8; 32]> {
    slip10_ed25519(seed, &[44, 501, account, 0])
}

fn address_at(seed: &[u8], account: u32) -> [u8; 32] {
    public_key(&key_at(seed, account))
}

/// Ed25519 signature of `message` by the Solana key of `seed`.
pub fn sign(seed: &Seed, message: &[u8]) -> [u8; 64] {
    sign_with(&key_at(seed.as_slice(), ACCOUNT), message)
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

    fn unhex(text: &str) -> Vec<u8> {
        (0..text.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&text[i..i + 2], 16).unwrap())
            .collect()
    }

    /// RFC 8032 section 7.1, tests 1 and 2.
    #[test]
    fn sign_matches_the_rfc_8032_vectors() {
        for (private, public, message, signature) in [
            (
                "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",
                "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
                "",
                "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
            ),
            (
                "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb",
                "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
                "72",
                "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00",
            ),
        ] {
            let key: [u8; 32] = unhex(private).try_into().unwrap();
            assert_eq!(hex(&public_key(&key)), public);
            assert_eq!(hex(&sign_with(&key, &unhex(message))), signature);
        }
    }

    #[test]
    fn sign_uses_the_key_of_the_address() {
        let seed = crate::keys::seed_from_mnemonic(
            "abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about",
            "",
        )
        .unwrap();
        assert_eq!(
            sign(&seed, b"hi"),
            sign_with(&key_at(seed.as_slice(), ACCOUNT), b"hi")
        );
        assert_eq!(
            public_key(&key_at(seed.as_slice(), ACCOUNT)),
            address(&seed)
        );
    }

    #[test]
    fn address_text_refuses_a_short_address() {
        assert!(address_text(&[0; 31]).is_err());
    }
}
